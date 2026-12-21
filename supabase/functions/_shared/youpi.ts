export interface TestPayment {
  id: string; user_id: string; vehicle_id: string; station_id: string;
  amount_paise: number; status: string; provider_reference: string | null;
  checkout_url: string | null; utr: string | null;
}
export interface PaymentStore {
  reserve(uid: string, input: Record<string, unknown>): Promise<TestPayment>;
  find(id: string): Promise<TestPayment | null>;
  latest(uid: string): Promise<TestPayment | null>;
  attach(id: string, reference: string, url: string): Promise<TestPayment>;
  apply(event: Record<string, unknown>): Promise<void>;
}
export interface YoupiConfig {
  apiUrl: string; checkoutUrl: string; merchantId: string; webhookSecret: string;
  upiId: string; payeeName: string; testerEmails: string[];
}
export class PaymentError extends Error {
  status: number;
  constructor(status: number, message: string) { super(message); this.status = status; }
}
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const cors = { 'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS' };
function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status,
    headers: { ...cors, 'Content-Type': 'application/json' } });
}
function validBase(value: string, allowLocalHttp = false) {
  const url = new URL(value);
  const local = allowLocalHttp && url.protocol === 'http:' && ['localhost', '127.0.0.1'].includes(url.hostname);
  if ((!local && url.protocol !== 'https:') || url.username || url.password ||
    url.pathname !== '/' || url.search || url.hash) throw new Error('Invalid gateway URL');
  return url.origin;
}
export function validateConfig(config: YoupiConfig, allowLocalHttp = false) {
  validBase(config.apiUrl, allowLocalHttp); validBase(config.checkoutUrl, allowLocalHttp);
  if (!uuid.test(config.merchantId) || config.webhookSecret.length < 32 ||
    !/^[a-z0-9.\-_]+@[a-z0-9.\-_]+$/i.test(config.upiId) ||
    !config.payeeName || !config.testerEmails.length) throw new Error('Incomplete gateway config');
}
function view(row: TestPayment, config: YoupiConfig) {
  return { paymentId: row.id, providerReference: row.provider_reference,
    status: row.status, checkoutUrl: row.checkout_url, testOnly: true,
    amountPaise: Number(row.amount_paise), vehicleId: row.vehicle_id, stationId: row.station_id,
    payeeName: config.payeeName, upiId: config.upiId, utr: row.utr };
}
async function body(req: Request) {
  const raw = await req.text();
  if (raw.length > 16384) throw new PaymentError(413, 'Request too large');
  try {
    const value = JSON.parse(raw);
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error();
    return value as Record<string, unknown>;
  } catch { throw new PaymentError(400, 'Invalid request'); }
}
function safeError(error: unknown) {
  return error instanceof PaymentError ? json({ error: error.message }, error.status)
    : json({ error: 'Payment setup or service is unavailable. Check the existing payment before retrying.' }, 503);
}
export function paymentHandler(deps: { store: PaymentStore; config: YoupiConfig;
  authenticate(req: Request): Promise<{ id: string; email: string } | null>;
  fetcher?: typeof fetch; allowLocalHttp?: boolean }) {
  const base = (url: string) => validBase(url, deps.allowLocalHttp === true);
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
    if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
    try {
      const user = await deps.authenticate(req);
      if (!user) throw new PaymentError(401, 'Sign in before paying');
      validateConfig(deps.config, deps.allowLocalHttp === true);
      if (!deps.config.testerEmails.includes(user.email.toLowerCase())) {
        throw new PaymentError(403, 'Test payments are enabled only for invited testers');
      }
      const input = await body(req);
      let row: TestPayment | null;
      if (input.action === 'create') {
        const validContext = ['vehicleId', 'stationId'].every(k =>
          typeof input[k] === 'string' && (uuid.test(input[k] as string) ||
            (deps.allowLocalHttp === true && input[k] === '')));
        if (typeof input.id !== 'string' || !uuid.test(input.id) || !validContext ||
          !Number.isSafeInteger(input.amountPaise) || Number(input.amountPaise) < 100 ||
          Number(input.amountPaise) > 10000 || input.method !== 'upi') {
          throw new PaymentError(400, 'Select UPI, a vehicle, partner station and a valid amount');
        }
        row = await deps.store.reserve(user.id, input);
      } else if (input.action === 'restore') {
        row = await deps.store.latest(user.id);
      } else if (input.action === 'status' && typeof input.paymentId === 'string' && uuid.test(input.paymentId)) {
        row = await deps.store.find(input.paymentId);
      } else throw new PaymentError(400, 'Invalid payment action');
      if (!row && input.action === 'status') throw new PaymentError(404, 'Payment not found');
      if (!row) return json({ payment: null });
      if (row.user_id !== user.id) throw new PaymentError(404, 'Payment not found');
      // An interrupted create is retried with the stored order ID and amount.
      if (!row.provider_reference && row.status === 'created') {
        const result = await (deps.fetcher ?? fetch)(`${base(deps.config.apiUrl)}/api/v1/payments`, {
          method: 'POST', redirect: 'error', signal: AbortSignal.timeout(15000), headers: {
            'Content-Type': 'application/json', 'X-Merchant-Id': deps.config.merchantId,
            'X-Merchant-Key': deps.config.webhookSecret, 'Idempotency-Key': row.id,
          }, body: JSON.stringify({ orderId: row.id, amount: (Number(row.amount_paise) / 100).toFixed(2),
            currency: 'INR', method: 'UPI', description: 'Fuel Stat personal-account test payment',
            metadata: { testOnly: true } }),
        });
        if (!result.ok) throw new Error('Gateway create failed');
        const session = await result.json();
        if (!uuid.test(session.paymentId) || session.orderId !== row.id ||
          Number(session.amountPaise) !== Number(row.amount_paise) || session.currency !== 'INR') {
          throw new Error('Gateway response mismatch');
        }
        // Validate the receiving account snapshot before exposing any checkout.
        const detailsResponse = await (deps.fetcher ?? fetch)(`${base(deps.config.apiUrl)}/api/v1/payments/${session.paymentId}`, {
          redirect: 'error', signal: AbortSignal.timeout(15000), headers: { 'X-Merchant-Key': deps.config.webhookSecret },
        });
        if (!detailsResponse.ok) throw new Error('Gateway verification failed');
        const details = await detailsResponse.json();
        if (details.metadata?.receivingAccountSnapshot?.upiId?.toLowerCase() !== deps.config.upiId.toLowerCase()) {
          throw new Error('Receiving UPI mismatch');
        }
        const checkout = `${base(deps.config.checkoutUrl)}/checkout/${session.paymentId}`;
        if (session.checkoutUrl !== checkout) throw new Error('Checkout URL mismatch');
        row = await deps.store.attach(row.id, session.paymentId, checkout);
      }
      if (row.provider_reference && ['created', 'processing'].includes(row.status)) {
        const response = await (deps.fetcher ?? fetch)(`${base(deps.config.apiUrl)}/api/v1/payments/${row.provider_reference}`, {
          redirect: 'error', signal: AbortSignal.timeout(15000), headers: { 'X-Merchant-Key': deps.config.webhookSecret },
        });
        if (!response.ok) throw new Error('Gateway status failed');
        const state = await response.json();
        if (state.orderId !== row.id || state.paymentId !== row.provider_reference ||
          Number(state.amountPaise) !== Number(row.amount_paise) || state.currency !== 'INR' || state.method !== 'UPI') {
          throw new Error('Gateway status mismatch');
        }
        // Reconcile terminal failures if a webhook was missed. A successful GET
        // is never sufficient to mark a payment successful.
        if (['FAILED', 'EXPIRED', 'CANCELLED'].includes(state.status)) {
          await deps.store.apply({ event: state.status, orderId: row.id,
            paymentId: row.provider_reference, amountPaise: Number(row.amount_paise) });
        }
        row = (await deps.store.find(row.id))!;
      }
      // SUCCESS comes exclusively from the signed webhook, never from a browser
      // callback or the gateway's anonymous status API.
      return json({ payment: view(row, deps.config) });
    } catch (error) { return safeError(error); }
  };
}

export function webhookHandler(deps: { store: PaymentStore; secret: string }) {
  return async (req: Request): Promise<Response> => {
    if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
    try {
      if (deps.secret.length < 32) throw new Error('Missing webhook secret');
      const raw = new Uint8Array(await req.arrayBuffer());
      if (raw.length > 16384) throw new PaymentError(413, 'Request too large');
      const signature = req.headers.get('x-gateway-signature') ?? '';
      if (!/^sha256=[a-f0-9]{64}$/.test(signature)) throw new PaymentError(401, 'Invalid signature');
      const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(deps.secret),
        { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']);
      const signatureBytes = Uint8Array.from(signature.slice(7).match(/../g)!, h => parseInt(h, 16));
      if (!await crypto.subtle.verify('HMAC', key, signatureBytes, raw)) throw new PaymentError(401, 'Invalid signature');
      let event;
      try { event = JSON.parse(new TextDecoder().decode(raw)); }
      catch { throw new PaymentError(400, 'Invalid event'); }
      if (!event || !uuid.test(event.orderId) || !uuid.test(event.paymentId) ||
        !Number.isSafeInteger(event.amountPaise) || event.currency !== 'INR' || event.method !== 'UPI' ||
        !['SUCCESS', 'FAILED', 'EXPIRED', 'CANCELLED'].includes(event.event) ||
        (event.event === 'SUCCESS' && !/^[0-9]{12}$/.test(event.utr))) {
        throw new PaymentError(400, 'Invalid event');
      }
      await deps.store.apply(event);
      return json({ received: true });
    } catch (error) { return safeError(error); }
  };
}
