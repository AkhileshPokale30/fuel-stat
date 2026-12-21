import http from 'node:http';
import { readFileSync } from 'node:fs';
import { parseEnv } from 'node:util';
import { fileURLToPath } from 'node:url';
import { paymentHandler, webhookHandler } from '../../supabase/functions/_shared/youpi.ts';
import { localStore } from './local-store.mjs';

const runtime = new URL('./runtime/', import.meta.url);
Object.assign(process.env, parseEnv(readFileSync(new URL('.env', runtime), 'utf8')));
const input = parseEnv(readFileSync(new URL('../../supabase/functions/.env.youpi.local', import.meta.url), 'utf8'));
const clientConfig = JSON.parse(readFileSync(new URL('../../config/supabase.local.json', import.meta.url), 'utf8'));
const authUrl = new URL(clientConfig.SUPABASE_URL);
if (authUrl.protocol !== 'https:' || !authUrl.hostname.endsWith('.supabase.co') || authUrl.username || authUrl.password) {
  throw new Error('A valid hosted Supabase Auth URL is required');
}
const store = localStore(fileURLToPath(new URL('data/fuel-stat-bridge.sqlite', runtime)));
const config = { apiUrl: 'http://127.0.0.1:6100', checkoutUrl: 'http://localhost:7000',
  merchantId: input.YOUPI_MERCHANT_ID, webhookSecret: input.YOUPI_WEBHOOK_SECRET,
  upiId: input.YOUPI_EXPECTED_UPI_ID, payeeName: input.YOUPI_PAYEE_NAME,
  testerEmails: input.YOUPI_TESTER_EMAILS.split(',').map(e => e.trim().toLowerCase()) };
const payments = paymentHandler({ store, config, allowLocalHttp: true, authenticate: async req => {
  const authorization = req.headers.get('authorization');
  if (!authorization?.startsWith('Bearer ')) return null;
  // Validate the current user's token against hosted Auth. No hosted payment,
  // fuel or reward table is read or mutated by this local bridge.
  const response = await fetch(`${authUrl.origin}/auth/v1/user`, { redirect: 'error',
    signal: AbortSignal.timeout(10000), headers: { authorization, apikey: clientConfig.SUPABASE_PUBLISHABLE_KEY } });
  if (!response.ok) return null;
  const user = await response.json();
  if (!user.id || user.is_anonymous || !user.email_confirmed_at) return null;
  return { id: user.id, email: user.email ?? '' };
} });
const webhook = webhookHandler({ store, secret: config.webhookSecret });
const bridge = http.createServer(async (incoming, outgoing) => {
  try {
    const chunks = []; let size = 0;
    for await (const chunk of incoming) {
      size += chunk.length;
      if (size > 16384) { outgoing.writeHead(413).end(); return; }
      chunks.push(chunk);
    }
    const url = new URL(incoming.url, 'http://127.0.0.1:7100');
    if (!['/youpi-payments','/youpi-webhook'].includes(url.pathname)) { outgoing.writeHead(404).end(); return; }
    const request = new Request(url, { method: incoming.method, headers: incoming.headers,
      ...(['GET','HEAD'].includes(incoming.method) ? {} : { body: Buffer.concat(chunks) }) });
    const response = await (url.pathname === '/youpi-webhook' ? webhook : payments)(request);
    outgoing.writeHead(response.status, Object.fromEntries(response.headers));
    outgoing.end(Buffer.from(await response.arrayBuffer()));
  } catch { outgoing.writeHead(503, { 'Content-Type': 'application/json' }).end('{"error":"Local payment service unavailable"}'); }
});
await new Promise(resolve => bridge.listen(7100, '127.0.0.1', resolve));
const { startServer } = await import(new URL('apps/payment-api/src/index.js', runtime));
const { startCheckoutServer } = await import(new URL('apps/checkout-portal/src/index.js', runtime));
const { startAdminServer } = await import(new URL('apps/merchant-admin/src/index.js', runtime));
const api = await startServer(6100);
const checkout = await startCheckoutServer(7000);
const admin = await startAdminServer(6001);
console.log('Local YouPI: admin http://localhost:6001, checkout http://localhost:7000, bridge http://localhost:7100');
console.log('Bank observer and WhatsApp pairing are still required before real-money checkout.');
let closing = false;
async function close() {
  if (closing) return; closing = true;
  await Promise.all([api.close(),checkout.close(),admin.close(),new Promise(resolve => bridge.close(resolve))]);
  store.close(); process.exit(0);
}
process.on('SIGINT', close); process.on('SIGTERM', close);
