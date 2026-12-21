import { createClient } from 'npm:@supabase/supabase-js@2.99.1';
import type { PaymentStore, TestPayment, YoupiConfig } from './youpi.ts';

export const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  { auth: { persistSession: false, autoRefreshToken: false } });
function checked<T>(result: { data: T; error: unknown }): T {
  if (result.error) throw new Error('Payment database operation failed');
  return result.data;
}
export const store: PaymentStore = {
  async reserve(uid, input) {
    return checked(await admin.rpc('reserve_youpi_test_payment', { p_user_id: uid,
      p_id: input.id, p_vehicle_id: input.vehicleId, p_station_id: input.stationId,
      p_amount_paise: input.amountPaise })) as TestPayment;
  },
  async find(id) {
    return checked(await admin.from('youpi_test_payments').select('*').eq('id', id).maybeSingle());
  },
  async latest(uid) {
    // Include the last completed payment so app restarts do not hide a late success.
    return checked(await admin.from('youpi_test_payments').select('*').eq('user_id', uid)
      .order('created_at', { ascending: false }).limit(1).maybeSingle());
  },
  async attach(id, reference, url) {
    // The webhook may have completed while attach was in flight. Never downgrade it.
    return checked(await admin.from('youpi_test_payments').update({
      provider_reference: reference, checkout_url: url,
    }).eq('id', id).select('*').single()) as TestPayment;
  },
  async apply(event) {
    checked(await admin.rpc('apply_youpi_test_event', { p_id: event.orderId,
      p_reference: event.paymentId, p_amount_paise: event.amountPaise,
      p_event: event.event, p_utr: event.utr ?? null }));
  },
};
export function config(): YoupiConfig {
  return { apiUrl: Deno.env.get('YOUPI_API_URL') ?? '', checkoutUrl: Deno.env.get('YOUPI_CHECKOUT_URL') ?? '',
    merchantId: Deno.env.get('YOUPI_MERCHANT_ID') ?? '', webhookSecret: Deno.env.get('YOUPI_WEBHOOK_SECRET') ?? '',
    upiId: Deno.env.get('YOUPI_EXPECTED_UPI_ID') ?? '', payeeName: Deno.env.get('YOUPI_PAYEE_NAME') ?? '',
    testerEmails: (Deno.env.get('YOUPI_TESTER_EMAILS') ?? '').split(',').map(e => e.trim().toLowerCase()).filter(Boolean) };
}
