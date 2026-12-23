import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {razorpayPaymentHandler,razorpayWebhookHandler} from '../../supabase/functions/_shared/razorpay.ts';

const id='10000000-0000-4000-8000-000000000001',order='order_test0001',payment='pay_test0001';
const config={keyId:'rzp_test_fixture0001',keySecret:'test-secret-fixture-only-123456789',webhookSecret:'webhook-fixture-not-a-real-secret-12345'};
const create={action:'create',id,amountPaise:101,method:'card',purpose:'fuel_test'};
const req=body=>new Request('https://functions.example.test/razorpay-payments',{method:'POST',body:JSON.stringify(body)});
const signature=(text,secret=config.keySecret)=>createHmac('sha256',secret).update(text).digest('hex');
function setup({uid='alice',providerStatus='captured',mismatch={},gatewayFail=false,keyId=config.keyId}={}) {
  let row=null,reserved=false;
  const calls=[],applied=[];
  const entity=()=>({id:payment,order_id:order,amount:101,currency:'INR',status:providerStatus,
    captured:providerStatus==='captured',amount_refunded:providerStatus==='refunded'?101:0,...mismatch});
  const orderEntity=()=>({id:order,amount:101,currency:'INR',receipt:id});
  const store={
    reserve:async(user,key,amount,method)=>{
      const first=!reserved;reserved=true;
      row??={id:key,user_id:user,amount_paise:amount,method,status:'creating',order_id:null,payment_id:null,
        created_at:'2026-12-22T12:00:00Z',updated_at:'2026-12-22T12:00:00Z'};
      return {payment:{...row},create:first};
    },
    find:async()=>row,byOrder:async()=>row?.order_id?row:null,latest:async()=>row,
    history:async user=>row?.user_id===user?[row]:[],
    attach:async(_,o)=>(row={...row,order_id:o,status:'created'}),
    apply:async(_,p,status)=>{applied.push({p,status});row={...row,payment_id:p,status};return row;},
  };
  const fetcher=async(url,options)=>{
    calls.push({url,options});
    if(gatewayFail) return new Response('{}',{status:503});
    if(options.method==='POST') return new Response(JSON.stringify(orderEntity()));
    if(url.includes('orders?')) return new Response(JSON.stringify({items:[orderEntity()]}));
    if(url.includes('/orders/')&&url.endsWith('/payments')) return new Response(JSON.stringify({items:providerStatus==='none'?[]:[entity()]}));
    if(url.includes('/orders/')) return new Response(JSON.stringify(orderEntity()));
    return new Response(JSON.stringify(entity()));
  };
  const cfg={...config,keyId};
  return {handler:razorpayPaymentHandler({store,config:cfg,authenticate:async()=>uid?{id:uid}:null,fetcher}),
    webhook:razorpayWebhookHandler({store,config:cfg,fetcher}),store,calls,applied,row:()=>row};
}
test('server creates exact-paise INR test orders without returning secrets',async()=>{
  const s=setup({providerStatus:'none'});
  const response=await s.handler(req(create));assert.equal(response.status,200);
  const body=await response.json();assert.equal(body.payment.testOnly,true);assert.equal(body.payment.status,'created');
  const post=s.calls.find(c=>c.options.method==='POST');
  assert.deepEqual(JSON.parse(post.options.body),{amount:101,currency:'INR',receipt:id,partial_payment:false,
    notes:{purpose:'fuel_stat_sandbox',test_only:'true'}});
  assert.equal(JSON.stringify(body).includes(config.keySecret),false);
  assert.equal(JSON.stringify(body).includes(config.webhookSecret),false);
  await s.handler(req(create));assert.equal(s.calls.filter(c=>c.options.method==='POST').length,1);
});
test('parallel creates and restoration reuse the same durable order',async()=>{
  const s=setup({providerStatus:'none'});
  const results=await Promise.all([s.handler(req(create)),s.handler(req(create))]);
  assert.ok(results.every(r=>r.status===200));assert.equal(s.calls.filter(c=>c.options.method==='POST').length,1);
  const restored=await(await s.handler(req({action:'restore'}))).json();assert.equal(restored.payment.orderId,order);
});
test('valid callback confirms only canonical captured provider payment',async()=>{
  const s=setup();await s.handler(req(create));
  const result=await s.handler(req({action:'verify',paymentId:id,orderId:order,providerPaymentId:payment,
    signature:signature(order+'|'+payment)}));
  assert.equal(result.status,200);assert.equal((await result.json()).payment.status,'captured');
});
test('signature verification does not accept another order or malformed callback',async()=>{
  const s=setup({providerStatus:'none'});await s.handler(req(create));
  for(const patch of [{signature:'a'.repeat(64)},{orderId:'order_other'}, {providerPaymentId:'../payments/other'}]) {
    const result=await s.handler(req({action:'verify',paymentId:id,orderId:order,providerPaymentId:payment,
      signature:signature(order+'|'+payment),...patch}));assert.equal(result.status,400);
  }
  assert.equal(s.applied.length,0);
});
test('wrong amount, currency, or provider order never confirms payment',async()=>{
  for(const mismatch of [{amount:102},{currency:'USD'},{order_id:'order_other'}]) {
    const s=setup({mismatch});assert.equal((await s.handler(req(create))).status,503);assert.equal(s.applied.length,0);
  }
});
test('authorized is pending; capture flag is required; refunds remain separate',async()=>{
  const s=setup({providerStatus:'authorized'});
  const authorized=await(await s.handler(req(create))).json();assert.equal(authorized.payment.status,'authorized');
  const notCaptured=setup({mismatch:{captured:false}});const waiting=await(await notCaptured.handler(req(create))).json();
  assert.equal(waiting.payment.status,'created');
  const refunded=setup({providerStatus:'refunded'});const refund=await(await refunded.handler(req(create))).json();
  assert.equal(refund.payment.status,'refunded');
});
test('authentication, amount/membership validation, and Test Mode are mandatory',async()=>{
  assert.equal((await setup({uid:null}).handler(req(create))).status,401);
  assert.equal((await setup({keyId:'rzp_live_fixture'}).handler(req(create))).status,503);
  for(const patch of [{amountPaise:99},{amountPaise:10001},{amountPaise:101.1},{purpose:'membership'},{method:'cash'}]) {
    const s=setup();assert.equal((await s.handler(req({...create,...patch}))).status,400);assert.equal(s.calls.length,0);
  }
});
test('another account cannot read or verify a saved receipt',async()=>{
  const s=setup();await s.handler(req(create));s.row().user_id='bob';
  assert.equal((await s.handler(req({action:'status',paymentId:id}))).status,404);
  const history=await(await s.handler(req({action:'history'}))).json();assert.deepEqual(history.payments,[]);
});
test('provider failure stays pending and cannot trigger duplicate creation',async()=>{
  const s=setup({gatewayFail:true});assert.equal((await s.handler(req(create))).status,503);
  assert.equal((await s.handler(req(create))).status,503);
  assert.equal(s.calls.filter(c=>c.options.method==='POST').length,1);assert.equal(s.applied.length,0);
});
test('webhook requires raw-body signature and uses canonical provider state',async()=>{
  const s=setup({providerStatus:'none'});await s.handler(req(create));
  const raw=JSON.stringify({event:'payment.captured',payload:{payment:{entity:{id:payment,order_id:order,status:'captured',amount:101}}}});
  const send=(text,sig)=>s.webhook(new Request('https://functions.example.test/razorpay-webhook',{
    method:'POST',body:text,headers:{'x-razorpay-signature':sig}}));
  assert.equal((await send(raw,'0'.repeat(64))).status,401);
  assert.equal((await send(raw,signature(raw,config.webhookSecret))).status,200);
  assert.equal(s.row().status,'created'); // Signed event alone is not capture proof.
  assert.equal((await send(raw+' ',signature(raw,config.webhookSecret))).status,401);
});
test('cancel checks for a captured payment before closing checkout',async()=>{
  const captured=setup();await captured.handler(req(create));
  const response=await(await captured.handler(req({action:'cancel',paymentId:id}))).json();assert.equal(response.payment.status,'captured');
  const unpaid=setup({providerStatus:'none'});await unpaid.handler(req(create));
  const closed=await(await unpaid.handler(req({action:'cancel',paymentId:id}))).json();assert.equal(closed.payment.status,'cancelled');
});
