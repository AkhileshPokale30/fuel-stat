import { razorpayWebhookHandler } from "../_shared/razorpay.ts";
import { razorpayConfig, razorpayStore } from "../_shared/razorpay_store.ts";
Deno.serve(
  razorpayWebhookHandler({ store: razorpayStore, config: razorpayConfig() }),
);
