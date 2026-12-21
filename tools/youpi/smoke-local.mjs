// Exercise the upstream HTTP contract in a disposable in-memory database.
// No bank observations, OTP delivery, real payment or remote webhook is used.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { parseEnv } from 'node:util';
import { randomUUID } from 'node:crypto';
const runtime = new URL('./runtime/', import.meta.url);
const env = parseEnv(readFileSync(new URL('.env', runtime), 'utf8'));
Object.assign(process.env, env);
const input = parseEnv(readFileSync(new URL('../../supabase/functions/.env.youpi.local', import.meta.url), 'utf8'));
const { Database } = await import(new URL('packages/db/src/database.js', runtime));
const { runMigrations } = await import(new URL('packages/db/src/migrate.js', runtime));
const { MerchantRepository } = await import(new URL('packages/db/src/repositories/merchant.repository.js', runtime));
const { ReceivingAccountRepository } = await import(new URL('packages/db/src/repositories/receiving-account.repository.js', runtime));
const { createPaymentApp } = await import(new URL('apps/payment-api/src/index.js', runtime));
const db = new Database({ inMemory: true });
const { defaultMerchant } = runMigrations(db);
new MerchantRepository(db).update(defaultMerchant.id, { webhookUrl: null, webhookSecret: input.YOUPI_WEBHOOK_SECRET });
new ReceivingAccountRepository(db).upsertActiveForMerchant(defaultMerchant.id,
  input.YOUPI_EXPECTED_UPI_ID, input.YOUPI_PAYEE_NAME, false);
const app = createPaymentApp(db);
await new Promise(resolve => app.rawServer.listen(0, '127.0.0.1', resolve));
try {
  const base = `http://127.0.0.1:${app.rawServer.address().port}`;
  const orderId = randomUUID();
  const init = { method: 'POST', headers: { 'Content-Type': 'application/json',
    'X-Merchant-Id': defaultMerchant.id, 'X-Merchant-Key': input.YOUPI_WEBHOOK_SECRET,
    'Idempotency-Key': orderId }, body: JSON.stringify({ orderId, amount: '1.00', currency: 'INR', method: 'UPI' }) };
  const response = await fetch(`${base}/api/v1/payments`, init);
  assert.equal(response.status, 201);
  const created = await response.json();
  assert.equal(created.amountPaise, '100');
  assert.equal(created.status, 'INITIATED');
  assert.equal(created.checkoutUrl, `http://localhost:7000/checkout/${created.paymentId}`);
  const duplicate = await (await fetch(`${base}/api/v1/payments`, init)).json();
  assert.equal(duplicate.paymentId, created.paymentId);
  const state = await (await fetch(`${base}/api/v1/payments/${created.paymentId}`, {
    headers: { 'X-Merchant-Key': input.YOUPI_WEBHOOK_SECRET },
  })).json();
  assert.equal(state.metadata.receivingAccountSnapshot.upiId, input.YOUPI_EXPECTED_UPI_ID);
  assert.equal(state.metadata.receivingAccountSnapshot.payeeName, input.YOUPI_PAYEE_NAME);
  console.log('Upstream smoke check passed: ₹1 session, receiving UPI, checkout URL and duplicate recovery. No money moved.');
} finally {
  app.destroy();
  await new Promise(resolve => app.rawServer.close(resolve));
  db.close();
}
