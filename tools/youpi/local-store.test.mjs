import { test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { localStore } from './local-store.mjs';

test('local store recovers pending payment, isolates users and confirms idempotently', async () => {
  const store = localStore(':memory:');
  try {
    const input = { id: randomUUID(), vehicleId: randomUUID(), stationId: randomUUID(), amountPaise: 100 };
    const payment = await store.reserve('alice', input);
    assert.equal((await store.reserve('alice', { ...input,id: randomUUID() })).id, payment.id);
    assert.equal(await store.latest('bob'), null);
    await assert.rejects(() => store.reserve('bob', input));
    const reference = randomUUID();
    await store.attach(payment.id, reference, `http://localhost:7000/checkout/${reference}`);
    const event = { orderId: payment.id, paymentId: reference, amountPaise: 100, event: 'SUCCESS', utr: '123456789012' };
    await assert.rejects(() => store.apply({ ...event, amountPaise: 101 }));
    await store.apply(event); await store.apply(event);
    await store.apply({ ...event, event: 'FAILED' });
    assert.equal((await store.find(payment.id)).status, 'succeeded');
    await assert.rejects(() => store.apply({ ...event, utr: '999999999999' }));
    const next = await store.reserve('alice', { ...input, id: randomUUID() });
    const nextReference = randomUUID();
    await store.attach(next.id, nextReference, `http://localhost:7000/checkout/${nextReference}`);
    await assert.rejects(() => store.apply({ ...event, orderId: next.id, paymentId: nextReference }));
    assert.equal((await store.find(next.id)).status, 'created');
  } finally { store.close(); }
});
