import { razorpayPaymentHandler } from "../_shared/razorpay.ts";
import {
  admin,
  razorpayConfig,
  razorpayStore,
} from "../_shared/razorpay_store.ts";
Deno.serve(
  razorpayPaymentHandler({
    store: razorpayStore,
    config: razorpayConfig(),
    authenticate: async (req) => {
      const token = req.headers.get("authorization")?.match(/^Bearer (.+)$/i)
        ?.[1];
      if (!token) return null;
      const { data, error } = await admin.auth.getUser(token);
      if (
        error || !data.user || data.user.is_anonymous ||
        !data.user.email_confirmed_at
      ) return null;
      return { id: data.user.id };
    },
  }),
);
