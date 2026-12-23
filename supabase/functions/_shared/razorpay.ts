export interface RazorpayReceipt {
  id: string;
  user_id: string;
  amount_paise: number;
  method: string;
  status: string;
  order_id: string | null;
  payment_id: string | null;
  created_at: string;
  updated_at: string;
}
export interface RazorpayStore {
  reserve(
    uid: string,
    id: string,
    amount: number,
    method: string,
  ): Promise<{ payment: RazorpayReceipt; create: boolean }>;
  find(id: string): Promise<RazorpayReceipt | null>;
  byOrder(id: string): Promise<RazorpayReceipt | null>;
  latest(uid: string): Promise<RazorpayReceipt | null>;
  history(uid: string): Promise<RazorpayReceipt[]>;
  attach(id: string, order: string): Promise<RazorpayReceipt>;
  apply(
    row: RazorpayReceipt,
    paymentId: string | null,
    status: string,
  ): Promise<RazorpayReceipt>;
}
export interface RazorpayConfig {
  keyId: string;
  keySecret: string;
  webhookSecret: string;
}
export class RazorpayError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const orderPattern = /^order_[A-Za-z0-9]+$/,
  paymentPattern = /^pay_[A-Za-z0-9]+$/;
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization,apikey,content-type,x-client-info",
  "Access-Control-Allow-Methods": "POST,OPTIONS",
};
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
const safeError = (e: unknown) =>
  e instanceof RazorpayError ? json({ error: e.message }, e.status) : json({
    error:
      "Razorpay could not be reached. Your checkout is saved; check status before retrying.",
  }, 503);
const configured = (c: RazorpayConfig) =>
  /^rzp_test_[A-Za-z0-9]+$/.test(c.keyId) && c.keySecret.length >= 12;
async function input(req: Request) {
  const raw = await req.text();
  if (raw.length > 16384) throw new RazorpayError(413, "Request too large");
  try {
    const value = JSON.parse(raw);
    if (value && typeof value === "object" && !Array.isArray(value)) {
      return value;
    }
  } catch { /* Safe validation below. */ }
  throw new RazorpayError(400, "Invalid payment request");
}
export async function verifyRazorpaySignature(
  secret: string,
  message: Uint8Array,
  signature: string,
) {
  if (!/^[a-fA-F0-9]{64}$/.test(signature)) return false;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["verify"],
  );
  const bytes = Uint8Array.from(
    signature.match(/../g)!,
    (b) => parseInt(b, 16),
  );
  return crypto.subtle.verify("HMAC", key, bytes, new Uint8Array(message));
}
function view(r: RazorpayReceipt, c: RazorpayConfig) {
  return {
    paymentId: r.id,
    orderId: r.order_id,
    providerPaymentId: r.payment_id,
    status: r.status,
    amountPaise: Number(r.amount_paise),
    currency: "INR",
    method: r.method,
    createdAt: r.created_at,
    testOnly: true,
    keyId: c.keyId,
    vehicleId: "",
    stationId: "",
  };
}
export class RazorpayApi {
  config: RazorpayConfig;
  fetcher: typeof fetch;
  constructor(config: RazorpayConfig, fetcher: typeof fetch = fetch) {
    this.config = config;
    this.fetcher = fetcher;
  }
  async call(path: string, body?: unknown) {
    const response = await this.fetcher("https://api.razorpay.com/v1/" + path, {
      method: body === undefined ? "GET" : "POST",
      redirect: "error",
      signal: AbortSignal.timeout(15000),
      headers: {
        Authorization: "Basic " +
          btoa(this.config.keyId + ":" + this.config.keySecret),
        "Content-Type": "application/json",
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (!response.ok) throw new Error("Razorpay request failed");
    return response.json();
  }
  async create(r: RazorpayReceipt) {
    const order = await this.call("orders", {
      amount: Number(r.amount_paise),
      currency: "INR",
      receipt: r.id,
      partial_payment: false,
      notes: { purpose: "fuel_stat_sandbox", test_only: "true" },
    });
    this.checkOrder(order, r);
    return order;
  }
  checkOrder(order: Record<string, unknown>, r: RazorpayReceipt) {
    if (
      typeof order.id !== "string" || !orderPattern.test(order.id) ||
      order.amount !== Number(r.amount_paise) ||
      order.currency !== "INR" || order.receipt !== r.id ||
      (r.order_id && order.id !== r.order_id)
    ) throw new Error("Order mismatch");
  }
  async recover(r: RazorpayReceipt) {
    const result = await this.call(
      "orders?receipt=" + encodeURIComponent(r.id) + "&count=100",
    );
    const matching = (result.items ?? []).filter((o: Record<string, unknown>) =>
      o.receipt === r.id
    );
    if (matching.length > 1) throw new Error("Ambiguous order");
    if (matching.length === 0) return null;
    this.checkOrder(matching[0], r);
    return matching[0].id as string;
  }
  async reconcile(r: RazorpayReceipt, store: RazorpayStore) {
    if (!r.order_id) {
      const order = await this.recover(r);
      if (!order) return r;
      r = await store.attach(r.id, order);
    }
    const result = await this.call(
      "orders/" + encodeURIComponent(r.order_id!) + "/payments",
    );
    if (!Array.isArray(result.items)) throw new Error("Invalid payments");
    const payments = result.items.filter((p: Record<string, unknown>) =>
      p.status === "captured" || p.status === "refunded" ||
      p.status === "authorized"
    );
    // A fully captured attempt takes precedence over other failed/authorized attempts.
    const rank = (p: Record<string, unknown>) =>
      p.status === "captured" ? 3 : p.status === "refunded" ? 2 : 1;
    payments.sort((a: Record<string, unknown>, b: Record<string, unknown>) =>
      rank(b) - rank(a)
    );
    if (!payments.length) return r;
    return this.confirm(r, payments[0], store);
  }
  async confirm(
    r: RazorpayReceipt,
    p: Record<string, unknown>,
    store: RazorpayStore,
  ) {
    if (
      typeof p.id !== "string" || !paymentPattern.test(p.id) ||
      p.order_id !== r.order_id ||
      p.amount !== Number(r.amount_paise) || p.currency !== "INR"
    ) throw new Error("Payment mismatch");
    if (
      p.status === "refunded" ||
      (Number(p.amount_refunded) > 0 && p.status === "captured")
    ) return store.apply(r, p.id, "refunded");
    if (p.status === "captured" && p.captured === true) {
      return store.apply(r, p.id, "captured");
    }
    if (p.status === "authorized") return store.apply(r, p.id, "authorized");
    return r;
  }
}
export function razorpayPaymentHandler(
  deps: {
    store: RazorpayStore;
    config: RazorpayConfig;
    authenticate: (r: Request) => Promise<{ id: string } | null>;
    fetcher?: typeof fetch;
  },
) {
  const api = new RazorpayApi(deps.config, deps.fetcher);
  return async (req: Request) => {
    if (req.method === "OPTIONS") return json({});
    if (req.method !== "POST") {
      return json({ error: "Method not allowed" }, 405);
    }
    try {
      const user = await deps.authenticate(req);
      if (!user) throw new RazorpayError(401, "Sign in before checkout.");
      if (!configured(deps.config)) {
        throw new RazorpayError(503, "Razorpay Test Mode is not configured.");
      }
      const data = await input(req);
      if (data.action === "history") {
        return json({
          payments: (await deps.store.history(user.id)).map((r) =>
            view(r, deps.config)
          ),
        });
      }
      let row: RazorpayReceipt | null;
      if (data.action === "create") {
        if (
          !uuid.test(data.id ?? "") ||
          !Number.isSafeInteger(data.amountPaise) || data.amountPaise < 100 ||
          data.amountPaise > 10000 ||
          !["upi", "card", "other"].includes(data.method) ||
          (data.purpose !== undefined && data.purpose !== "fuel_test")
        ) throw new RazorpayError(400, "Enter a test amount from ₹1 to ₹100.");
        const reserved = await deps.store.reserve(
          user.id,
          data.id,
          data.amountPaise,
          data.method,
        );
        row = reserved.payment;
        if (reserved.create) {
          row = await deps.store.attach(row.id, (await api.create(row)).id);
        }
      } else if (data.action === "restore") {
        row = await deps.store.latest(user.id);
      } else if (
        ["status", "verify", "cancel"].includes(data.action) &&
        uuid.test(data.paymentId ?? "")
      ) row = await deps.store.find(data.paymentId);
      else throw new RazorpayError(400, "Invalid payment action");
      if (!row) {
        if (data.action === "restore") return json({ payment: null });
        throw new RazorpayError(404, "Payment not found");
      }
      if (row.user_id !== user.id) {
        throw new RazorpayError(404, "Payment not found");
      }
      if (data.action === "verify") {
        if (
          data.orderId !== row.order_id ||
          !paymentPattern.test(data.providerPaymentId ?? "") ||
          !await verifyRazorpaySignature(
            deps.config.keySecret,
            new TextEncoder().encode(
              row.order_id + "|" + data.providerPaymentId,
            ),
            data.signature ?? "",
          )
        ) {
          throw new RazorpayError(
            400,
            "Payment confirmation could not be verified. Check status.",
          );
        }
        row = await api.confirm(
          row,
          await api.call(
            "payments/" + encodeURIComponent(data.providerPaymentId),
          ),
          deps.store,
        );
      } else row = await api.reconcile(row, deps.store);
      if (data.action === "cancel" && row.status === "created") {
        row = await deps.store.apply(row, null, "cancelled");
      }
      return json({ payment: view(row, deps.config) });
    } catch (e) {
      return safeError(e);
    }
  };
}
export function razorpayWebhookHandler(
  deps: {
    store: RazorpayStore;
    config: RazorpayConfig;
    fetcher?: typeof fetch;
  },
) {
  const api = new RazorpayApi(deps.config, deps.fetcher);
  return async (req: Request) => {
    if (req.method !== "POST") {
      return json({ error: "Method not allowed" }, 405);
    }
    try {
      if (!configured(deps.config) || deps.config.webhookSecret.length < 32) {
        throw new Error("Not configured");
      }
      const text = await req.text();
      if (text.length > 65536) {
        throw new RazorpayError(413, "Request too large");
      }
      if (
        !await verifyRazorpaySignature(
          deps.config.webhookSecret,
          new TextEncoder().encode(text),
          req.headers.get("x-razorpay-signature") ?? "",
        )
      ) {
        throw new RazorpayError(401, "Invalid webhook signature");
      }
      let event;
      try {
        event = JSON.parse(text);
      } catch {
        throw new RazorpayError(400, "Invalid webhook");
      }
      if (
        ![
          "payment.captured",
          "payment.authorized",
          "payment.failed",
          "order.paid",
          "refund.processed",
        ].includes(event.event)
      ) return json({ received: true });
      const payment = event.payload?.payment?.entity;
      let orderId = payment?.order_id ?? event.payload?.order?.entity?.id;
      if (
        !orderId &&
        paymentPattern.test(event.payload?.refund?.entity?.payment_id ?? "")
      ) {
        const refundedPayment = await api.call(
          "payments/" +
            encodeURIComponent(event.payload.refund.entity.payment_id),
        );
        orderId = refundedPayment.order_id;
      }
      let row = orderId ? await deps.store.byOrder(orderId) : null;
      // A callback can arrive before the order attach is committed.
      let receipt = event.payload?.order?.entity?.receipt;
      if (!row && orderPattern.test(orderId ?? "") && !receipt) {
        receipt =
          (await api.call("orders/" + encodeURIComponent(orderId))).receipt;
      }
      if (!row && typeof receipt === "string" && uuid.test(receipt)) {
        row = await deps.store.find(receipt);
        if (row) {
          const recovered = await api.recover(row);
          if (recovered === orderId) {
            row = await deps.store.attach(row.id, orderId);
          } else row = null;
        }
      }
      if (!row) return json({ received: true });
      await api.reconcile(row, deps.store); // Fetch canonical provider status; never trust event amount/status alone.
      return json({ received: true });
    } catch (e) {
      return safeError(e);
    }
  };
}
