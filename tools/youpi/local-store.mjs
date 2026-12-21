import { DatabaseSync } from 'node:sqlite';
import { PaymentError } from '../../supabase/functions/_shared/youpi.ts';

export function localStore(path) {
  const db = new DatabaseSync(path);
  db.exec(`PRAGMA journal_mode=WAL; CREATE TABLE IF NOT EXISTS payments (
    id TEXT PRIMARY KEY,user_id TEXT NOT NULL,vehicle_id TEXT NOT NULL,station_id TEXT NOT NULL,
    amount_paise INTEGER NOT NULL CHECK(amount_paise BETWEEN 100 AND 10000),
    status TEXT NOT NULL DEFAULT 'created',provider_reference TEXT UNIQUE,checkout_url TEXT,utr TEXT UNIQUE,
    created_at INTEGER NOT NULL,completed_at INTEGER);
    CREATE UNIQUE INDEX IF NOT EXISTS one_pending ON payments(user_id) WHERE status IN ('created','processing');`);
  const get = id => db.prepare('SELECT * FROM payments WHERE id=?').get(id) ?? null;
  const transaction = run => {
    db.exec('BEGIN IMMEDIATE');
    try { const result = run(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  };
  return {
    close: () => db.close(),
    async reserve(uid, input) {
      return transaction(() => {
        const existing = get(input.id);
        if (existing) {
          if (existing.user_id !== uid || existing.vehicle_id !== input.vehicleId ||
            existing.station_id !== input.stationId || existing.amount_paise !== input.amountPaise) {
            throw new PaymentError(409, 'Payment request conflict');
          }
          return existing;
        }
        const pending = db.prepare("SELECT * FROM payments WHERE user_id=? AND status IN ('created','processing')").get(uid);
        if (pending) return pending;
        db.prepare(`INSERT INTO payments(id,user_id,vehicle_id,station_id,amount_paise,created_at)
          VALUES(?,?,?,?,?,?)`).run(input.id,uid,input.vehicleId,input.stationId,input.amountPaise,Date.now());
        return get(input.id);
      });
    },
    async find(id) { return get(id); },
    async latest(uid) {
      return db.prepare('SELECT * FROM payments WHERE user_id=? ORDER BY created_at DESC LIMIT 1').get(uid) ?? null;
    },
    async attach(id, reference, url) {
      return transaction(() => {
        const row = get(id);
        if (!row || (row.provider_reference && row.provider_reference !== reference)) throw new Error('Session conflict');
        db.prepare('UPDATE payments SET provider_reference=?,checkout_url=? WHERE id=?').run(reference,url,id);
        return get(id);
      });
    },
    async apply(event) {
      transaction(() => {
        const row = get(event.orderId);
        if (!row || row.provider_reference !== event.paymentId || row.amount_paise !== event.amountPaise) {
          throw new Error('Event mismatch');
        }
        if (!['SUCCESS','FAILED','EXPIRED','CANCELLED'].includes(event.event)) throw new Error('Invalid event');
        if (event.event === 'SUCCESS' && !/^[0-9]{12}$/.test(event.utr ?? '')) throw new Error('Invalid UTR');
        if (row.status === 'succeeded') {
          if (event.event === 'SUCCESS' && event.utr !== row.utr) throw new Error('UTR conflict');
          return;
        }
        db.prepare('UPDATE payments SET status=?,utr=?,completed_at=? WHERE id=?').run(
          event.event === 'SUCCESS' ? 'succeeded' : 'failed',event.event === 'SUCCESS' ? event.utr : null,
          Date.now(),row.id);
      });
    },
  };
}
