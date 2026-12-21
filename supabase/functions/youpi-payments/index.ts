import { paymentHandler } from '../_shared/youpi.ts';
import { admin, config, store } from '../_shared/youpi_store.ts';

Deno.serve(paymentHandler({ store, config: config(), authenticate: async (req) => {
  const token = req.headers.get('authorization')?.match(/^Bearer (.+)$/i)?.[1];
  if (!token) return null;
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user || data.user.is_anonymous || !data.user.email_confirmed_at) return null;
  return { id: data.user.id, email: data.user.email ?? '' };
} }));
