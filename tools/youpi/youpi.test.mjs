import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { paymentHandler, webhookHandler } from '../../supabase/functions/_shared/youpi.ts';

const id = '10000000-0000-4000-8000-000000000001';
const reference = '20000000-0000-4000-8000-000000000002';
const config = { apiUrl: 'https://api.example.com', checkoutUrl: 'https://pay.example.com',
  merchantId: id, webhookSecret: 'a'.repeat(64), upiId: 'tester@bank',
  payeeName: 'Test Payee', testerEmails: ['tester@example.com'] };
const request = body => new Request('https://functions.example.com/youpi-payments', {
  method: 'POST', body: JSON.stringify(body), headers: { 'Content-Type': 'application/json' } });
const create = { action: 'create', id, vehicleId: id, stationId: id, amountPaise: 1001, method: 'upi' };
function setup({ user = { id: 'alice', email: 'tester@example.com' }, upi = config.upiId,
  gatewayStatus = 'SUCCESS', rowOwner = 'alice' } = {}) {
  let row = { id, user_id: rowOwner, vehicle_id: id, station_id: id, amount_paise: 1001,
    status: 'created', provider_reference: null, checkout_url: null, utr: null };
  const calls = [], events = [];
  const store = {
    reserve: async () => row, find: async () => row, latest: async () => row,
    attach: async (_, ref, url) => (row = { ...row, provider_reference: ref, checkout_url: url }),
    apply: async event => { events.push(event); row.status = event.event === 'SUCCESS' ? 'succeeded' : 'failed'; },
  };
  const fetcher = async (url, init) => {
    calls.push({ url, init });
    const data = { paymentId: reference, orderId: id, amountPaise: '1001', currency: 'INR',
      method: 'UPI', status: gatewayStatus, checkoutUrl: `${config.checkoutUrl}/checkout/${reference}`,
      metadata: { receivingAccountSnapshot: { upiId: upi } } };
    return new Response(JSON.stringify(data));
  };
  return { handler: paymentHandler({ store, config, authenticate: async () => user, fetcher }),
    store, calls, events, row: () => row };
}
test('create uses exact paise, stable idempotency and server-only merchant secret', async () => {
  const s = setup(); const response = await s.handler(request(create));
  assert.equal(response.status, 200);
  const { payment } = await response.json();
  assert.equal(payment.testOnly, true);
  assert.equal(payment.status, 'created'); // Anonymous SUCCESS cannot confirm funds.
  assert.equal(JSON.stringify(payment).includes(config.webhookSecret), false);
  assert.equal(s.calls[0].init.headers['Idempotency-Key'], id);
  assert.equal(JSON.parse(s.calls[0].init.body).amount, '10.01');
  assert.equal(JSON.parse(s.calls[0].init.body).autoActivate, undefined);
  assert.equal(s.events.length, 0);
  await s.handler(request(create));
  assert.equal(s.calls.filter(c => c.init.method === 'POST').length, 1);
});
test('restore recovers the same pending checkout', async () => {
  const s = setup(); await s.handler(request(create));
  const { payment } = await (await s.handler(request({ action: 'restore' }))).json();
  assert.equal(payment.paymentId, id);
  assert.equal(payment.checkoutUrl, `${config.checkoutUrl}/checkout/${reference}`);
});
test('only explicit local mode permits a personal-account test without station context', async () => {
  const s = setup();
  assert.equal((await s.handler(request({ ...create, vehicleId: '', stationId: '' }))).status, 400);
  const local = paymentHandler({ store: s.store, config,
    allowLocalHttp: true, authenticate: async () => ({ id: 'alice', email: 'tester@example.com' }),
    fetcher: async () => { throw new Error('Unused'); } });
  // A completed saved row avoids contacting a gateway in this validation test.
  s.row().status = 'succeeded';
  const response = await local(request({ ...create, vehicleId: '', stationId: '' }));
  assert.equal(response.status, 200);
});
test('receiver mismatch fails before returning a checkout', async () => {
  const s = setup({ upi: 'wrong@bank' });
  assert.equal((await s.handler(request(create))).status, 503);
  assert.equal(s.row().checkout_url, null);
});
test('unauthenticated, uninvited and other-account access are rejected', async () => {
  assert.equal((await setup({ user: null }).handler(request(create))).status, 401);
  assert.equal((await setup({ user: { id: 'bob', email: 'other@example.com' } }).handler(request(create))).status, 403);
  assert.equal((await setup({ rowOwner: 'bob' }).handler(request({ action: 'status', paymentId: id }))).status, 404);
});
test('invalid amounts, identifiers and non-UPI methods never call gateway', async () => {
  for (const patch of [{ amountPaise: 99 }, { amountPaise: 10001 }, { amountPaise: 10000.1 },
    { method: 'card' }, { id: '../other' }, { amountPaise: '10000' }]) {
    const s = setup();
    assert.equal((await s.handler(request({ ...create, ...patch }))).status, 400);
    assert.equal(s.calls.length, 0);
  }
});
test('terminal failure can release a missed-webhook checkout without asserting success', async () => {
  const s = setup({ gatewayStatus: 'EXPIRED' });
  const { payment } = await (await s.handler(request(create))).json();
  assert.equal(payment.status, 'failed');
  assert.equal(s.events[0].event, 'EXPIRED');
});
const event = { event: 'SUCCESS', orderId: id, paymentId: reference,
  amountPaise: 1001, amount: '10.01', currency: 'INR', method: 'UPI', utr: '123456789012' };
function signed(raw, secret = config.webhookSecret) {
  return new Request('https://functions.example.com/youpi-webhook', { method: 'POST', body: raw,
    headers: { 'X-Gateway-Signature': `sha256=${createHmac('sha256', secret).update(raw).digest('hex')}` } });
}
test('webhook verifies raw bytes and delivers only a validated event', async () => {
  const s = setup(); const handler = webhookHandler({ store: s.store, secret: config.webhookSecret });
  assert.equal((await handler(signed(JSON.stringify(event)))).status, 200);
  assert.equal(s.events.length, 1);
  const forged = signed(JSON.stringify(event), 'wrong');
  assert.equal((await handler(forged)).status, 401);
  assert.equal(s.events.length, 1);
  const changed = signed(JSON.stringify(event));
  const changedBody = new Request(changed.url, { method: 'POST', headers: changed.headers,
    body: JSON.stringify({ ...event, amountPaise: 10002 }) });
  assert.equal((await handler(changedBody)).status, 401);
});
test('signed malformed, wrong-currency, wrong-method and missing-UTR events are rejected', async () => {
  const s = setup(); const handler = webhookHandler({ store: s.store, secret: config.webhookSecret });
  for (const patch of [{ currency: 'USD' }, { method: 'CARD_COUNTER' }, { utr: '' },
    { amountPaise: '1001' }, { event: 'REFUNDED' }, { orderId: 'bad' }]) {
    assert.equal((await handler(signed(JSON.stringify({ ...event, ...patch })))).status, 400);
  }
  assert.equal((await handler(signed('null'))).status, 400);
  assert.equal((await handler(signed('{broken'))).status, 400);
  assert.equal(s.events.length, 0);
});
test('webhook database failure returns retryable status', async () => {
  const s = setup(); s.store.apply = async () => { throw new Error('offline'); };
  const handler = webhookHandler({ store: s.store, secret: config.webhookSecret });
  assert.equal((await handler(signed(JSON.stringify(event)))).status, 503);
});
