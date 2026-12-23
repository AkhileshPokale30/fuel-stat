import { PGlite } from '@electric-sql/pglite';
import { readFile, readdir } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { before, beforeEach, after, test } from 'node:test';
import assert from 'node:assert/strict';

// Real PostgreSQL SQL/PLpgSQL/RLS in isolated WASM memory. No remote connection,
// credentials, Supabase gateway, Realtime server, or multi-connection race test.
const db = new PGlite();
let restoreV2Sql;
const alice = 'a0000000-0000-4000-8000-000000000001', bob = 'b0000000-0000-4000-8000-000000000002';
const vehicleA = '30000000-0000-4000-8000-000000000001';
const vehicleB = '30000000-0000-4000-8000-000000000002';
const station = '10000000-0000-4000-8000-000000000001';
const reward = '20000000-0000-4000-8000-000000000001';
const otherReward = '20000000-0000-4000-8000-000000000002';
const request = 'request_1234567890';
const claims = (uid, extra = {}) => ({ sub: uid, role: 'authenticated',
  iss: 'https://grapqkyuuphipnrzbrck.supabase.co/auth/v1', aud: 'authenticated', email: `${uid}@test.invalid`, ...extra });
const rows = async (sql, args = []) => (await db.query(sql, args)).rows;
const one = async (sql, args = []) => (await rows(sql, args))[0];
const asUser = async (uid, run, extra = {}, role = 'authenticated') => {
  // Model real native Auth users, not just arbitrary signed Firebase subjects.
  await db.query('insert into auth.users(id) values($1::uuid) on conflict do nothing', [uid]);
  return db.transaction(async tx => {
  await tx.exec(`set local role ${role}`); // role is a test-controlled constant.
  await tx.query("select set_config('request.jwt.claims', $1, true)", [JSON.stringify(claims(uid, extra))]);
  return run(tx);
});
};
const denied = (run) => assert.rejects(run, error => ['42501','28000'].includes(error.code));

before(async () => {
  await db.exec(`create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.jwt() returns jsonb language sql stable as $$
      select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
    $$;
    grant usage on schema auth to anon, authenticated, service_role;
    create publication supabase_realtime;`);
  const migrationDir = new URL('../../supabase/migrations/', import.meta.url);
  for (const file of (await readdir(migrationDir)).filter(f => f.endsWith('.sql')).sort()) {
    await db.exec(await readFile(new URL(file, migrationDir), 'utf8'));
  }
});
beforeEach(async () => {
  // Cutover regression tests deliberately replay an older migration. Restore
  // the latest functions/grants for each isolated v2 test fixture.
  if (!restoreV2Sql) {
    const migration = await readFile(new URL('../../supabase/migrations/20261006010000_fuel_stat_policy_v2.sql',import.meta.url),'utf8');
    const paymentPolicy = migration.slice(migration.indexOf('create policy valid_payment_claim'), migration.indexOf('alter table public.reward_ledger'));
    restoreV2Sql = 'drop policy if exists valid_payment_claim on fuel_transactions;\n' + paymentPolicy + migration.slice(migration.indexOf('create or replace function app_private.refresh_mission'), migration.indexOf('revoke all on all functions in schema app_private'));
  }
  await db.exec(restoreV2Sql);
  await db.exec('grant insert(make,model,model_year),update(make,model,model_year) on vehicles to authenticated; grant insert(payment_id) on fuel_transactions to authenticated;');
  await db.exec(`truncate public.profiles,public.stations,public.rewards cascade;
    update app_private.settings set development_verification_enabled=false,
      firebase_project_id='fuel-stat-ba651', auth_backend='supabase',
      supabase_auth_issuer='https://grapqkyuuphipnrzbrck.supabase.co/auth/v1';`);
  await db.exec(await readFile(new URL('../../supabase/seed.sql', import.meta.url), 'utf8'));
  await db.query('insert into public.profiles(user_id,email) values($1,$2),($3,$4)',
    [alice,`${alice}@test.invalid`,bob,`${bob}@test.invalid`]);
  await db.query(`insert into public.vehicles(id,user_id,nickname,registration_number,vehicle_type,fuel_type)
    values($1,$2,'Car A','TEST-A','car','petrol'),($3,$4,'Car B','TEST-B','car','petrol')`,
    [vehicleA,alice,vehicleB,bob]);
});
after(() => db.close());

async function enableDev() {
  await db.exec('update app_private.settings set development_verification_enabled=true');
}
async function fuel({ uid = alice, vehicle = uid === alice ? vehicleA : vehicleB,
  amount = 100000, quantity = 10000, price = 10000, stationId = station,
  fuelType = 'petrol', trusted = false, id = randomUUID() } = {}) {
  const query = `insert into public.fuel_transactions(id,user_id,vehicle_id,station_id,fuel_type,amount_paise,quantity_ml,price_per_litre_paise)
    values($1,$2,$3,$4,$5,$6,$7,$8)`;
  const args = [id,uid,vehicle,stationId,fuelType,amount,quantity,price];
  if (trusted) await db.query(query, args);
  else await asUser(uid, tx => tx.query(query, args));
  return id;
}
async function redeem(id = request, rewardId = reward, uid = alice) {
  return asUser(uid, async tx => (await tx.query('select public.redeem_reward($1,$2) as result', [rewardId,id])).rows[0].result);
}
async function reverse(id, privileged = true) {
  return asUser(bob, tx => tx.query('select public.reverse_fuel_transaction($1)', [id]), { app_metadata: { fuelVerifier: privileged } });
}
const account = (uid = alice) => one('select * from public.reward_accounts where user_id=$1', [uid]);
const progress = () => one('select * from public.monthly_progress where user_id=$1', [alice]);
const passport = () => one('select * from public.fuel_passports where user_id=$1', [alice]);

async function reserveYoupi({ id = randomUUID(), uid = alice, vehicle = vehicleA, amount = 10000 } = {}) {
  return (await one('select to_jsonb(public.reserve_youpi_test_payment($1,$2,$3,$4,$5)) as payment',
    [uid,id,vehicle,station,amount])).payment;
}
async function applyYoupi(payment, reference, event = 'SUCCESS', amount = payment.amount_paise, utr = '123456789012') {
  return db.query('select public.apply_youpi_test_event($1,$2,$3,$4,$5)',
    [payment.id,reference,amount,event,utr]);
}

test('YouPI reserve recovers a single pending order and validates ownership and idempotency', async () => {
  const payment = await reserveYoupi();
  assert.equal((await reserveYoupi()).id, payment.id);
  assert.equal((await reserveYoupi({ id: payment.id })).id, payment.id);
  await assert.rejects(() => reserveYoupi({ id: payment.id, amount: 10001 }));
  await assert.rejects(() => reserveYoupi({ uid: bob }));
  assert.equal((await rows('select * from youpi_test_payments')).length, 1);
});
test('YouPI clients can only read their own payments and cannot reserve or confirm', async () => {
  const payment = await reserveYoupi();
  assert.equal((await asUser(alice, tx => tx.query('select * from youpi_test_payments'))).rows.length, 1);
  assert.equal((await asUser(bob, tx => tx.query('select * from youpi_test_payments'))).rows.length, 0);
  await denied(() => asUser(alice, tx => tx.query("update youpi_test_payments set status='succeeded'")));
  await denied(() => asUser(alice, tx => tx.query('select reserve_youpi_test_payment($1,$2,$3,$4,$5)',
    [alice,randomUUID(),vehicleA,station,10000])));
  await denied(() => asUser(alice, tx => tx.query('select apply_youpi_test_event($1,$2,$3,$4,$5)',
    [payment.id,randomUUID(),10000,'SUCCESS','123456789012'])));
});
test('YouPI signed events must match the stored session and exact amount', async () => {
  const payment = await reserveYoupi(); const reference = randomUUID();
  await assert.rejects(() => applyYoupi(payment, reference));
  await db.query('update youpi_test_payments set provider_reference=$1 where id=$2', [reference,payment.id]);
  await assert.rejects(() => applyYoupi(payment, randomUUID()));
  await assert.rejects(() => applyYoupi(payment, reference, 'SUCCESS', 10001));
  await assert.rejects(() => applyYoupi(payment, reference, 'SUCCESS', 10000, null));
  await applyYoupi(payment, reference);
  await applyYoupi(payment, reference); // Delivery replay is idempotent.
  await applyYoupi(payment, reference, 'EXPIRED'); // No downgrade.
  await assert.rejects(() => applyYoupi(payment, reference, 'SUCCESS', 10000, '999999999999'));
  assert.equal((await one('select status from youpi_test_payments where id=$1', [payment.id])).status, 'succeeded');
  assert.equal((await account()).available_points, 0);
  assert.equal((await rows('select * from fuel_transactions')).length, 0);
  assert.equal((await rows('select * from reward_ledger')).length, 0);
});
test('YouPI failure releases the pending slot and late success remains bound to its original order', async () => {
  const first = await reserveYoupi(); const reference = randomUUID();
  await db.query('update youpi_test_payments set provider_reference=$1 where id=$2', [reference,first.id]);
  await applyYoupi(first, reference, 'FAILED');
  const second = await reserveYoupi(); assert.notEqual(second.id, first.id);
  await applyYoupi(first, reference);
  assert.equal((await one('select status from youpi_test_payments where id=$1', [second.id])).status, 'created');
});
test('YouPI test payment IDs cannot satisfy a fuel payment claim', async () => {
  const payment = await reserveYoupi(); const reference = randomUUID();
  await db.query('update youpi_test_payments set provider_reference=$1 where id=$2', [reference,payment.id]);
  await applyYoupi(payment, reference);
  await assert.rejects(() => db.query(`insert into fuel_transactions(id,user_id,vehicle_id,station_id,
    fuel_type,amount_paise,quantity_ml,price_per_litre_paise,payment_id)
    values($1,$2,$3,$4,'petrol',10000,1000,10000,$5)`, [randomUUID(),alice,vehicleA,station,payment.id]),
    error => error.code === '23503');
});

test('all thirteen tables have RLS and anonymous access is denied', async () => {
  const tables = await rows("select relname,relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and relkind='r'");
  assert.equal(tables.length, 13);
  assert.ok(tables.every(t => t.relrowsecurity));
  const publication = await one("select pubinsert,pubupdate,pubdelete,pubtruncate from pg_publication where pubname='supabase_realtime'");
  assert.deepEqual(publication,{pubinsert:true,pubupdate:true,pubdelete:false,pubtruncate:false});
  for (const table of tables) await denied(() => asUser(alice, tx => tx.query(`select * from public.${table.relname}`), {}, 'anon'));
  await denied(() => asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Unsafe']), {}, 'anon'));
});

test('captured Razorpay sandbox receipts cannot claim fuel or award points',async()=>{
  const id=randomUUID();
  await db.query("select reserve_razorpay_test_payment($1,$2,101,'card')",[alice,id]);
  await db.query("select attach_razorpay_test_order($1,'order_fixture')",[id]);
  await db.query("select apply_razorpay_test_payment($1,'order_fixture','pay_fixture',101,'captured')",[id]);
  assert.equal((await account()).available_points,0);
  assert.equal((await rows('select * from reward_ledger')).length,0);
  await assert.rejects(()=>db.query(`insert into fuel_transactions(id,user_id,vehicle_id,station_id,
    fuel_type,amount_paise,quantity_ml,price_per_litre_paise,payment_id)
    values($1,$2,$3,$4,'petrol',10000,1000,10000,$5)`,[randomUUID(),alice,vehicleA,station,id]),e=>e.code==='23503');
});
test('Supabase native UUID ownership and issuer/audience isolation apply to reads and RPCs', async () => {
  await fuel({uid: bob});
  for (const table of ['profiles','vehicles','reward_accounts','fuel_transactions','reward_ledger','monthly_progress','fuel_passports','redemptions']) {
    const result = await asUser(alice, tx => tx.query(`select * from public.${table} where user_id=$1`, [bob]));
    assert.equal(result.rows.length, 0);
  }
  for (const bad of [{iss:'https://securetoken.google.com/other'}, {aud:'other'}, {role:'anon'}, {sub:''}]) {
    const result = await asUser(alice, tx => tx.query('select * from public.profiles'), bad);
    assert.equal(result.rows.length, 0);
    await denied(() => asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Wrong project']), bad));
    await denied(() => asUser(alice, tx => tx.query('select public.redeem_reward($1,$2)', [reward,request]), bad));
  }
});
test('Firebase project migration switches only an empty database and rejects retired tokens', async () => {
  const migration = await readFile(new URL('../../supabase/migrations/20261005010000_firebase_project.sql', import.meta.url), 'utf8');
  await db.exec("truncate public.profiles cascade; update app_private.settings set firebase_project_id='fule-stat';");
  await db.exec(migration);
  assert.equal((await one('select firebase_project_id from app_private.settings')).firebase_project_id, 'fuel-stat-ba651');
  await denied(() => asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Retired']), {
    iss: 'https://securetoken.google.com/fule-stat', aud: 'fule-stat',
  }));
  await asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Selected project']));
  await db.exec(migration); // An already-selected project does not reset data.
  assert.equal((await rows('select * from profiles')).length, 1);
  assert.equal(Number((await account()).available_points), 0);
});

test('Firebase project migration refuses existing user data without rewriting it', async () => {
  const migration = await readFile(new URL('../../supabase/migrations/20261005010000_firebase_project.sql', import.meta.url), 'utf8');
  await db.exec("update app_private.settings set firebase_project_id='fule-stat';");
  await assert.rejects(() => db.exec(migration), /audited Firebase identity migration/);
  assert.equal((await one('select firebase_project_id from app_private.settings')).firebase_project_id, 'fule-stat');
  assert.equal((await rows('select * from profiles')).length, 2);
  assert.equal((await rows('select * from reward_accounts')).length, 2);
});

test('Firebase project migration refuses an unexpected prior project', async () => {
  const migration = await readFile(new URL('../../supabase/migrations/20261005010000_firebase_project.sql', import.meta.url), 'utf8');
  await db.exec("update app_private.settings set firebase_project_id='unreviewed-project';");
  await assert.rejects(() => db.exec(migration), /Unexpected Firebase project/);
  assert.equal((await one('select firebase_project_id from app_private.settings')).firebase_project_id, 'unreviewed-project');
});

test('profile bootstrap derives UID/email, is idempotent, and creates only a zero account', async () => {
  const uid = 'c0000000-0000-4000-8000-000000000003';
  for (let i=0;i<2;i++) await asUser(uid, tx => tx.query('select public.bootstrap_profile($1,$2,$3)', ['New','https://example.invalid/avatar',null]));
  const profile = await one('select * from profiles where user_id=$1', [uid]);
  assert.equal(profile.email,`${uid}@test.invalid`);
  assert.equal(Number((await account(uid)).available_points),0);
  await asUser(uid, tx => tx.query('update profiles set display_name=$1 where user_id=$2', ['Renamed',uid]));
  for (const field of ['user_id','email','created_at']) {
    await denied(() => asUser(uid, tx => tx.query(`update profiles set ${field}=${field} where user_id=$1`,[uid])));
  }
  await denied(() => asUser(uid, tx => tx.query('insert into profiles(user_id,email) values($1,$2)', [bob,'forged@test.invalid'])));
});
test('vehicle own CRUD works; cross-user CRUD and reassignment are prevented', async () => {
  const id = randomUUID();
  await asUser(alice, tx => tx.query('delete from vehicles where id=$1', [vehicleA]));
  await asUser(alice, tx => tx.query("insert into vehicles(id,user_id,nickname,registration_number,vehicle_type,fuel_type) values($1,$2,'Own','OWN','car','petrol')", [id,alice]));
  const update = await asUser(bob, tx => tx.query("update vehicles set nickname='Attacker' where id=$1 returning id", [id]));
  assert.equal(update.rows.length,0);
  await denied(() => asUser(alice, tx => tx.query('update vehicles set user_id=$1 where id=$2',[bob,id])));
  await denied(() => fuel({vehicle:vehicleB}));
  const removed = await asUser(alice, tx => tx.query('delete from vehicles where id=$1 returning id',[id]));
  assert.equal(removed.rows.length,1);
});
test('active stations/rewards are readable but cannot be changed by clients', async () => {
  await db.query('update stations set active=false where id=$1',[station]);
  await db.query('update rewards set active=false where id=$1',[reward]);
  for (const table of ['stations','rewards']) {
    const read = await asUser(alice, tx => tx.query(`select * from ${table}`));
    assert.ok(read.rows.every(r => r.active));
    await denied(() => asUser(alice, tx => tx.query(`update ${table} set active=true`)));
  }
});
test('financial tables and private helper/settings cannot be directly mutated', async () => {
  for (const table of ['reward_accounts','reward_ledger','monthly_progress','fuel_passports','redemptions']) {
    for (const sql of [`delete from ${table}`,`update ${table} set user_id=user_id`,`insert into ${table}(user_id) values($1)`]) {
      await denied(() => asUser(alice, tx => tx.query(sql,sql.includes('$1')?[alice]:[])));
    }
  }
  await denied(() => asUser(alice, tx => tx.query('select * from app_private.settings')));
  await denied(() => asUser(alice, tx => tx.query('select app_private.process_fuel($1)',[randomUUID()])));
  await denied(() => asUser(alice, tx => tx.query('select public.process_pending_fuel_transaction($1)',[randomUUID()])));
});
test('production default leaves valid refills pending with no award', async () => {
  const id = await fuel();
  const row = await one('select * from fuel_transactions where id=$1',[id]);
  assert.equal(row.status,'pending'); assert.equal(Number(row.points_earned),0);
  assert.equal(Number((await account()).available_points),0);
  assert.equal((await rows('select * from reward_ledger')).length,0);
  assert.equal((await rows('select * from monthly_progress')).length,0);
});
test('clients cannot forge status, points, timestamps, provenance, update or delete fuel', async () => {
  for (const [column,value] of [['status',"'verified'"],['points_earned','999'],['created_at','now()'],['verified_at','now()'],['verification_method',"'qr'"],['reward_contribution',"'{}'::jsonb"]]) {
    await denied(() => asUser(alice, tx => tx.query(`insert into fuel_transactions(user_id,vehicle_id,station_id,fuel_type,amount_paise,quantity_ml,price_per_litre_paise,${column}) values($1,$2,$3,'petrol',100000,10000,10000,${value})`, [alice,vehicleA,station])));
  }
  const id = await fuel();
  await denied(() => asUser(alice, tx => tx.query("update fuel_transactions set status='verified' where id=$1",[id])));
  await denied(() => asUser(alice, tx => tx.query('delete from fuel_transactions where id=$1',[id])));
});
test('₹1000 earns exactly 100 points and replay cannot duplicate earnings', async () => {
  await enableDev(); const id = await fuel();
  const f = await one('select * from fuel_transactions where id=$1',[id]);
  assert.equal(f.status,'verified'); assert.equal(Number(f.points_earned),100);
  assert.equal(f.verification_method,'development_structural');
  for (let i=0;i<3;i++) await db.query('select public.process_pending_fuel_transaction($1)',[id]);
  assert.equal(Number((await account()).available_points),100);
  assert.equal((await rows('select * from reward_ledger')).length,1);
  assert.equal((await progress()).verified_refills,1);
});
test('integer point rounding never awards fractional points', async () => {
  await enableDev(); await fuel({amount:100990,quantity:10099});
  assert.equal(Number((await account()).available_points),100);
});
test('29999 ml is below target; two partner refills and 30000 ml award one stamp', async () => {
  await enableDev(); const first=await fuel({amount:150000,quantity:15000});
  const second=await fuel({amount:149990,quantity:14999});
  assert.equal((await progress()).litres_target_completed,false);
  assert.equal((await passport()).total_stamps,0);
  await fuel({amount:10000,quantity:1000});
  assert.equal((await progress()).mission_completed,true);
  assert.equal((await progress()).stamp_awarded,true);
  for (const id of [first,second]) await db.query('select public.process_pending_fuel_transaction($1)',[id]);
  assert.equal((await passport()).total_stamps,1);
  assert.equal((await passport()).completed_months.length,1);
});
test('one 30000 ml refill reaches tank target but not the two-refill mission', async () => {
  await enableDev(); await fuel({amount:300000,quantity:30000});
  const p = await progress(); assert.equal(p.litres_target_completed,true);
  assert.equal(p.mission_completed,false); assert.equal((await passport()).total_stamps,0);
});
for (const [count,tier] of [[3,'silver'],[6,'gold'],[12,'platinum']]) {
  test(`${count} distinct monthly stamps derive ${tier} and annual eligibility correctly`, async () => {
    await enableDev();
    const {year,month} = await one("select extract(year from now() at time zone 'Asia/Kolkata')::int as year,extract(month from now() at time zone 'Asia/Kolkata')::int as month");
    const months = Array.from({length:12},(_,i)=>i+1).filter(m=>m!==month).slice(0,count-1);
    await db.query('insert into fuel_passports(user_id,year,completed_months,total_stamps) values($1,$2,$3,$4)',[alice,year,months,count-1]);
    await fuel({amount:150000,quantity:15000}); await fuel({amount:150000,quantity:15000});
    assert.equal(Number((await progress()).fuel_quantity_ml),30000);
    assert.equal((await progress()).mission_completed,true);
    assert.equal((await account()).current_tier,tier);
    assert.equal((await passport()).total_stamps,count);
    assert.equal((await passport()).annual_reward_unlocked,count===12);
  });
}
test('invalid ownership, station, fuel, price and quantity are rejected without credits', async () => {
  await enableDev();
  const cases = [{vehicle:vehicleB,trusted:true},{stationId:'10000000-0000-4000-8000-000000000004'},
    {fuelType:'diesel',price:9000,amount:90000},{price:9999},{quantity:9990}];
  for (const options of cases) {
    const id=await fuel(options); assert.equal((await one('select status from fuel_transactions where id=$1',[id])).status,'rejected');
  }
  await db.query('update stations set active=false where id=$1',[station]);
  const id=await fuel(); assert.equal((await one('select status from fuel_transactions where id=$1',[id])).status,'rejected');
  assert.equal(Number((await account()).available_points),0);
  assert.equal((await rows('select * from reward_ledger')).length,0);
});
test('a missing account aborts the entire refill transaction rather than partially awarding', async () => {
  await enableDev(); await db.query('delete from reward_accounts where user_id=$1',[alice]);
  await assert.rejects(()=>fuel(),/RECONCILIATION_REQUIRED/);
  assert.equal((await rows('select * from fuel_transactions')).length,0);
  assert.equal((await rows('select * from reward_ledger')).length,0);
});
test('profile bootstrap never recreates a zero balance over orphaned financial history', async () => {
  await enableDev(); await fuel();
  await asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['No balance reset']));
  assert.equal(Number((await account()).available_points),100);
  await db.query('delete from reward_accounts where user_id=$1',[alice]);
  await assert.rejects(()=>asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['No balance reset'])),/RECONCILIATION_REQUIRED/);
  assert.equal(await account(),undefined);
  assert.equal((await rows('select * from reward_ledger')).length,1);
});
test('redemption is atomic, JWT-owned, idempotent even after catalogue deactivation', async () => {
  await enableDev(); await fuel(); const original=await redeem();
  await db.query('update rewards set active=false where id=$1',[reward]);
  const replay=await redeem(); assert.equal(replay.redemption_id,original.redemption_id);
  assert.equal(replay.already_processed,true); assert.equal(Number((await account()).available_points),25);
  assert.equal(Number((await account()).lifetime_points),100);
  const debits=await rows("select * from reward_ledger where type='rewardRedeem'");
  assert.equal(debits.length,1); assert.equal(Number(debits[0].points),-75);
  assert.equal((await rows('select * from redemptions')).length,1);
  await assert.rejects(()=>redeem(request,otherReward),/REQUEST_CONFLICT/);
});
test('insufficient balance, inactive reward and malformed request never create a debit', async () => {
  await assert.rejects(()=>redeem(),/INSUFFICIENT_POINTS/);
  await assert.rejects(()=>redeem('short'),/INVALID_REQUEST/);
  await enableDev(); await fuel(); await db.query('update rewards set active=false where id=$1',[reward]);
  await assert.rejects(()=>redeem(),/INACTIVE_REWARD/);
  assert.equal(Number((await account()).available_points),100);
  assert.equal((await rows('select * from redemptions')).length,0);
});
test('queued duplicate redemption intents debit once (single-connection, not race simulation)', async () => {
  await enableDev(); await fuel();
  const results=await Promise.all([redeem(),redeem(),redeem()]);
  assert.equal(new Set(results.map(r=>r.redemption_id)).size,1);
  assert.equal(Number((await account()).available_points),25);
});
test('ordinary users cannot reverse; privileged reversal is compensating and idempotent', async () => {
  await enableDev(); const id=await fuel();
  await denied(()=>reverse(id,false)); await reverse(id); await reverse(id);
  assert.equal(Number((await account()).available_points),0);
  assert.equal(Number((await account()).lifetime_points),0);
  assert.equal((await one('select status from fuel_transactions where id=$1',[id])).status,'reversed');
  assert.equal((await rows("select * from reward_ledger where type='reversal'")).length,1);
  assert.equal(Number((await progress()).fuel_quantity_ml),0);
});
test('reversal removes a lost mission stamp and recomputes annual eligibility/tier', async () => {
  await enableDev();
  const {year,month}=await one("select extract(year from now() at time zone 'Asia/Kolkata')::int as year,extract(month from now() at time zone 'Asia/Kolkata')::int as month");
  const months=Array.from({length:12},(_,i)=>i+1).filter(m=>m!==month);
  await db.query('insert into fuel_passports(user_id,year,completed_months,total_stamps) values($1,$2,$3,11)',[alice,year,months]);
  const id=await fuel({amount:150000,quantity:15000}); await fuel({amount:150000,quantity:15000});
  assert.equal((await account()).current_tier,'platinum'); await reverse(id);
  assert.equal((await passport()).annual_reward_unlocked,false);
  assert.equal((await passport()).total_stamps,11); assert.equal((await account()).current_tier,'gold');
  assert.equal((await progress()).stamp_awarded,false);
});
test('reversal keeps the month if remaining refills still qualify', async () => {
  await enableDev(); const id=await fuel({amount:150000,quantity:15000});
  await fuel({amount:150000,quantity:15000}); await fuel({amount:150000,quantity:15000});
  await reverse(id); assert.equal((await passport()).total_stamps,1);
  assert.equal((await progress()).mission_completed,true);
});
test('spent-point reversal and corrupt contribution fail safely with no partial mutation', async () => {
  await enableDev(); const id=await fuel(); await redeem();
  await assert.rejects(()=>reverse(id),/RECONCILIATION_REQUIRED/);
  assert.equal(Number((await account()).available_points),25);
  assert.equal((await one('select status from fuel_transactions where id=$1',[id])).status,'verified');
  assert.equal((await rows("select * from reward_ledger where type='reversal'")).length,0);
  const other=await fuel();
  await db.query("update fuel_transactions set reward_contribution=jsonb_set(reward_contribution,'{points}','999') where id=$1",[other]);
  await assert.rejects(()=>reverse(other),/RECONCILIATION_REQUIRED/);
  assert.equal(Number((await account()).available_points),125);
});
test('native Auth cutover only switches empty accounts and rejects Firebase JWTs', async () => {
  const migration = await readFile(new URL('../../supabase/migrations/20261005020000_supabase_auth.sql', import.meta.url), 'utf8');
  await db.exec("truncate public.profiles cascade; update app_private.settings set auth_backend='firebase';");
  await db.transaction(tx => tx.exec(migration));
  assert.equal((await one('select auth_backend from app_private.settings')).auth_backend, 'supabase');
  await denied(() => asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Retired']), {
    iss:'https://securetoken.google.com/fuel-stat-ba651', aud:'fuel-stat-ba651'
  }));
  await asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Native']));
  await db.transaction(tx => tx.exec(migration)); // No re-run balance reset.
  assert.equal((await rows('select * from profiles')).length, 1);
  assert.equal(Number((await account()).available_points), 0);
});
test('native Auth cutover refuses existing accounts without changing their IDs/balances', async () => {
  const migration = await readFile(new URL('../../supabase/migrations/20261005020000_supabase_auth.sql', import.meta.url), 'utf8');
  await db.exec("update app_private.settings set auth_backend='firebase';");
  await assert.rejects(() => db.transaction(tx => tx.exec(migration)), /audited Supabase identity migration/);
  assert.equal((await one('select auth_backend from app_private.settings')).auth_backend, 'firebase');
  assert.equal((await rows('select * from profiles')).length, 2);
  assert.equal(Number((await account()).available_points), 0);
});
test('native Auth rejects nonexistent users and anonymous sessions even with valid issuer', async () => {
  await asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Alice']));
  for (const bad of [{sub:'d0000000-0000-4000-8000-000000000004'}, {sub:'not-a-uuid'}, {is_anonymous:true}]) {
    await denied(() => asUser(alice, tx => tx.query('select public.bootstrap_profile($1)', ['Forged']), bad));
  }
});
test('user metadata and legacy top-level verifier claims cannot authorize reversal', async () => {
  for (const extra of [{user_metadata:{fuelVerifier:true}}, {fuelVerifier:true}]) {
    await denied(() => asUser(bob, tx => tx.query('select public.reverse_fuel_transaction($1)', [randomUUID()]), extra));
  }
});

// Fuel Stat v2: authoritative policy and payment provenance.
test('one account cannot create a second vehicle; edit/replace keeps transaction ownership', async () => {
  await assert.rejects(() => asUser(alice, tx => tx.query("insert into vehicles(user_id,nickname,registration_number,vehicle_type,fuel_type) values($1,'Second','SECOND','car','petrol')", [alice])), error => error.code === '23505');
  await fuel();
  await asUser(alice, tx => tx.query("update vehicles set nickname='Replacement',registration_number='NEW',make='Hyundai',model='Creta',model_year=2024 where id=$1", [vehicleA]));
  assert.equal((await rows('select * from vehicles where user_id=$1',[alice])).length,1);
  assert.equal((await one('select vehicle_id from fuel_transactions where user_id=$1',[alice])).vehicle_id,vehicleA);
});
for (const [stamps,tier,points] of [[0,'bronze',100],[3,'silver',110],[6,'gold',125],[12,'platinum',150]]) {
  test(`1000 rupees ${tier} awards ${points} authoritative points and reversible provenance`, async () => {
    await enableDev();
    const months = Array.from({length:stamps},(_,i)=>i+1);
    await db.query("insert into fuel_passports(user_id,year,completed_months,total_stamps) values($1,extract(year from now() at time zone 'Asia/Kolkata'),$2,$3)", [alice,months,stamps]);
    const id = await fuel();
    assert.equal(Number((await account()).available_points),points);
    const contribution = (await one('select reward_contribution from fuel_transactions where id=$1',[id])).reward_contribution;
    assert.equal(contribution.points,points);
    // A later tier change must not change the original credit being reversed.
    await db.query('update fuel_passports set completed_months=ARRAY[1,2,3],total_stamps=3 where user_id=$1',[alice]);
    await reverse(id);
    assert.equal(Number((await account()).available_points),0);
    const reversal = await one("select points from reward_ledger where transaction_id=$1 and type='reversal'",[id]);
    assert.equal(Number(reversal.points),-points);
  });
}
test('2999 rupees with 30 litres leaves the spend objective incomplete; 3000 completes it', async () => {
  await enableDev();
  await db.query('update stations set petrol_price_paise=9997 where id=$1',[station]);
  await fuel({amount:149950,quantity:15000,price:9997});
  await fuel({amount:149950,quantity:15000,price:9997});
  assert.equal(Number((await progress()).fuel_spend_paise),299900);
  assert.equal((await progress()).spend_target_completed,false);
  assert.equal((await progress()).litres_target_completed,true);
  assert.equal((await progress()).mission_completed,false);
  assert.equal((await passport()).total_stamps,0);
  // Start a fresh month fixture to hit exactly 300000 paise.
  await db.exec('truncate fuel_transactions,reward_ledger,monthly_progress,fuel_passports cascade');
  await db.query('update stations set petrol_price_paise=10000 where id=$1',[station]);
  await fuel({amount:150000,quantity:15000});
  assert.equal((await progress()).first_refill_completed,true);
  assert.equal((await progress()).second_refill_completed,false);
  const second = await fuel({amount:150000,quantity:15000});
  assert.equal((await progress()).spend_target_completed,true);
  assert.equal((await progress()).litres_target_completed,true);
  assert.equal((await progress()).mission_completed,true);
  assert.equal((await passport()).total_stamps,1);
  for(let i=0;i<3;i++) await db.query('select public.process_pending_fuel_transaction($1)',[second]);
  assert.equal((await passport()).total_stamps,1);
});
test('29999 ml is incomplete even at 3000 rupees verified spend', async () => {
  await enableDev();
  await fuel({amount:150005,quantity:15000});
  await fuel({amount:149995,quantity:14999});
  const p = await progress();
  assert.equal(Number(p.fuel_spend_paise),300000);
  assert.equal(p.spend_target_completed,true);
  assert.equal(Number(p.fuel_quantity_ml),29999);
  assert.equal(p.litres_target_completed,false);
  assert.equal(p.mission_completed,false);
});
async function payment({uid=alice,vehicle=vehicleA,amount=100000,status='succeeded',id=randomUUID()}={}) {
  await db.query("insert into payments(id,user_id,vehicle_id,station_id,amount_paise,provider,provider_reference,status) values($1,$2,$3,$4,$5,'test',$6,$7)",[id,uid,vehicle,station,amount,id,status]);
  return id;
}
test('payment success alone awards nothing; a verified linked transaction updates points, tank and mission once', async () => {
  const paymentId = await payment();
  assert.equal(Number((await account()).available_points),0);
  assert.equal(await progress(),undefined);
  assert.equal((await rows('select * from reward_ledger')).length,0);
  await enableDev();
  const id=randomUUID();
  const query="insert into fuel_transactions(id,user_id,vehicle_id,station_id,fuel_type,amount_paise,quantity_ml,price_per_litre_paise,payment_id) values($1,$2,$3,$4,'petrol',100000,10000,10000,$5)";
  await asUser(alice,tx=>tx.query(query,[id,alice,vehicleA,station,paymentId]));
  assert.equal(Number((await account()).available_points),100);
  assert.equal(Number((await progress()).fuel_quantity_ml),10000);
  assert.equal((await progress()).first_refill_completed,true);
  await assert.rejects(()=>asUser(alice,tx=>tx.query(query,[randomUUID(),alice,vehicleA,station,paymentId])),error=>error.code==='23505');
  assert.equal(Number((await account()).available_points),100);
});
test('clients cannot create/advance payments, use another account payment, or link an unpaid/mismatched amount', async () => {
  const own = await payment({status:'processing'});
  const other = await payment({uid:bob,vehicle:vehicleB});
  await denied(()=>asUser(alice,tx=>tx.query("update payments set status='succeeded' where id=$1",[own])));
  await denied(()=>asUser(alice,tx=>tx.query("insert into payments(user_id,vehicle_id,station_id,amount_paise,provider) values($1,$2,$3,100000,'fake')",[alice,vehicleA,station])));
  assert.equal((await asUser(alice,tx=>tx.query('select * from payments where id=$1',[other]))).rows.length,0);
  const query="insert into fuel_transactions(user_id,vehicle_id,station_id,fuel_type,amount_paise,quantity_ml,price_per_litre_paise,payment_id) values($1,$2,$3,'petrol',100000,10000,10000,$4)";
  for(const bad of [own,other]) await denied(()=>asUser(alice,tx=>tx.query(query,[alice,vehicleA,station,bad])));
  const mismatch = await payment({amount:50000});
  await denied(()=>asUser(alice,tx=>tx.query(query,[alice,vehicleA,station,mismatch])));
  assert.equal(Number((await account()).available_points),0);
});
test('policy v2 migration refuses existing reward data without rewriting progress', async () => {
  await enableDev(); await fuel();
  const original = await progress();
  const migration = await readFile(new URL('../../supabase/migrations/20261006010000_fuel_stat_policy_v2.sql',import.meta.url),'utf8');
  await assert.rejects(()=>db.exec(migration),/audited legacy reward migration/);
  assert.deepEqual(await progress(),original);
});
test('policy v2 migration refuses duplicate vehicles before touching reward data', async () => {
  const migration = await readFile(new URL('../../supabase/migrations/20261006010000_fuel_stat_policy_v2.sql',import.meta.url),'utf8');
  await assert.rejects(()=>db.transaction(async tx=>{
    await tx.exec('alter table vehicles drop constraint vehicles_one_per_user');
    await tx.query("insert into vehicles(user_id,nickname,registration_number,vehicle_type,fuel_type) values($1,'Old duplicate','OLD','car','petrol')",[alice]);
    await tx.exec(migration);
  }),/audited resolution of duplicate vehicles/);
  assert.equal((await rows('select * from vehicles where user_id=$1',[alice])).length,1);
});
