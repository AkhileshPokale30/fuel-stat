import { admin } from "./youpi_store.ts";
import type {
  RazorpayConfig,
  RazorpayReceipt,
  RazorpayStore,
} from "./razorpay.ts";
const checked = <T>(r: { data: T; error: unknown }): T => {
  if (r.error) throw new Error("Payment database operation failed");
  return r.data;
};
export { admin };
export const razorpayStore: RazorpayStore = {
  async reserve(uid, id, amount, method) {
    return checked(
      await admin.rpc("reserve_razorpay_test_payment", {
        p_user_id: uid,
        p_id: id,
        p_amount_paise: amount,
        p_method: method,
      }),
    ) as { payment: RazorpayReceipt; create: boolean };
  },
  async find(id) {
    return checked(
      await admin.from("razorpay_test_payments").select("*").eq("id", id)
        .maybeSingle(),
    );
  },
  async byOrder(id) {
    return checked(
      await admin.from("razorpay_test_payments").select("*").eq("order_id", id)
        .maybeSingle(),
    );
  },
  async latest(uid) {
    return checked(
      await admin.from("razorpay_test_payments").select("*").eq("user_id", uid)
        .order("created_at", { ascending: false }).limit(1).maybeSingle(),
    );
  },
  async history(uid) {
    return (checked(
      await admin.from("razorpay_test_payments").select("*").eq("user_id", uid)
        .order("created_at", { ascending: false }).limit(20),
    ) ?? []) as RazorpayReceipt[];
  },
  async attach(id, order) {
    return checked(
      await admin.rpc("attach_razorpay_test_order", {
        p_id: id,
        p_order_id: order,
      }),
    ) as RazorpayReceipt;
  },
  async apply(row, payment, status) {
    return checked(
      await admin.rpc("apply_razorpay_test_payment", {
        p_id: row.id,
        p_order_id: row.order_id,
        p_payment_id: payment,
        p_amount_paise: row.amount_paise,
        p_status: status,
      }),
    ) as RazorpayReceipt;
  },
};
export function razorpayConfig(): RazorpayConfig {
  return {
    keyId: Deno.env.get("RAZORPAY_KEY_ID") ?? "",
    keySecret: Deno.env.get("RAZORPAY_KEY_SECRET") ?? "",
    webhookSecret: Deno.env.get("RAZORPAY_WEBHOOK_SECRET") ?? "",
  };
}
