import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {before,beforeEach,after,test} from 'node:test';
import assert from 'node:assert/strict';
const db=new PGlite();
const id='10000000-0000-4000-8000-000000000001',other='20000000-0000-4000-8000-000000000002';
const one=async(sql,args=[]) => (await db.query(sql,args)).rows[0];
const reserve=(uid='alice',key=id,amount=101)=>one('select reserve_razorpay_test_payment($1,$2,$3,$4) as result',[uid,key,amount,'card']);
const apply=(status,payment='pay_fixture')=>one('select (apply_razorpay_test_payment($1,$2,$3,$4,$5)).*',[id,'order_fixture',payment,101,status]);
before(async()=>{
  await db.exec(`create role anon;create role authenticated;create role service_role bypassrls;
    create table profiles(user_id text primary key);
    create function current_user_id() returns text language sql stable as $$select current_setting('test.user',true)$$;`);
  await db.exec(await readFile(new URL('../../supabase/migrations/20261222010000_razorpay_test_checkout.sql',import.meta.url),'utf8'));
  await db.exec("insert into profiles values('alice'),('bob')");
});
beforeEach(()=>db.exec('truncate razorpay_test_payments'));
after(()=>db.close());
test('reserve is idempotent and only one request may create an order',async()=>{
  assert.equal((await reserve()).result.create,true);assert.equal((await reserve()).result.create,false);
  assert.equal((await reserve('alice',other,201)).result.payment.amount_paise,101);
  assert.equal((await one('select count(*)::int as n from razorpay_test_payments')).n,1);
});
test('cross-user and amount reuse conflicts fail',async()=>{
  await reserve();await assert.rejects(reserve('bob'));await assert.rejects(reserve('alice',id,102));
});
test('order mapping is immutable and mismatched events fail',async()=>{
  await reserve();await db.query('select attach_razorpay_test_order($1,$2)',[id,'order_fixture']);
  await assert.rejects(db.query('select attach_razorpay_test_order($1,$2)',[id,'order_other']));
  await assert.rejects(db.query('select apply_razorpay_test_payment($1,$2,$3,$4,$5)',[id,'order_fixture','pay_fixture',102,'captured']));
});
test('capture is idempotent, survives late cancellation, and refunds are terminal',async()=>{
  await reserve();await db.query('select attach_razorpay_test_order($1,$2)',[id,'order_fixture']);
  assert.equal((await apply('captured')).status,'captured');assert.equal((await apply('cancelled')).status,'captured');
  assert.equal((await apply('authorized')).status,'captured');assert.equal((await apply('refunded')).status,'refunded');
  assert.equal((await apply('captured')).status,'refunded');
  await assert.rejects(apply('captured','pay_other'));
});
test('a later captured attempt can replace an earlier authorization',async()=>{
  await reserve();await db.query('select attach_razorpay_test_order($1,$2)',[id,'order_fixture']);
  await apply('authorized','pay_attempt1');assert.equal((await apply('captured','pay_attempt2')).payment_id,'pay_attempt2');
});
test('authenticated users can read only their receipts and cannot write or invoke trusted functions',async()=>{
  await reserve();await reserve('bob',other);
  await db.transaction(async tx=>{
    await tx.exec("set local role authenticated;select set_config('test.user','alice',true)");
    assert.equal((await tx.query('select * from razorpay_test_payments')).rows.length,1);
  });
  for(const sql of ["update razorpay_test_payments set status='captured'",'select reserve_razorpay_test_payment(\'alice\',\''+other+'\',101,\'upi\')']) {
    await assert.rejects(db.transaction(async tx=>{await tx.exec('set local role authenticated');await tx.exec(sql);}));
  }
});
