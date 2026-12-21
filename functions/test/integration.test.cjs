const {test,after} = require('node:test');
const assert = require('node:assert/strict');
const {initializeApp,deleteApp} = require('firebase-admin/app');
const {getFirestore,FieldValue} = require('firebase-admin/firestore');
const {getAuth} = require('firebase-admin/auth');
assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:9099');
const project='demo-fuel-rewards';
const app=initializeApp({projectId:project});
const db=getFirestore(app);
async function accountToken(email,signup=false) {
  const response=await fetch(`http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:${signup?'signUp':'signInWithPassword'}?key=emulator-only`,{
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,password:'emulator-only-password',returnSecureToken:true})});
  assert.equal(response.status,200);return response.json();
}
async function callable(name,data,token) {
  const response=await fetch(`http://127.0.0.1:5001/${project}/asia-south1/${name}`,{
    method:'POST',headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:JSON.stringify({data})});
  return {status:response.status,body:await response.json()};
}
async function waitVerified(id) {
  for(let i=0;i<100;i++) {
    const data=(await db.doc('fuel_transactions/'+id).get()).data();
    if(data?.status==='verified') return data;
    await new Promise(resolve=>setTimeout(resolve,200));
  }
  assert.fail('Document-create trigger did not verify within 20 seconds');
}
after(async()=>{await db.terminate();await deleteApp(app);});
test('actual document-create trigger plus authenticated redemption and privileged reversal',async()=>{
  const clear=await fetch(`http://127.0.0.1:8080/emulator/v1/projects/${project}/databases/(default)/documents`,{method:'DELETE'});
  assert.equal(clear.status,200);
  const email='integration@example.test';const auth=await accountToken(email,true);const uid=auth.localId;
  const batch=db.batch();
  batch.set(db.doc('users/'+uid),{id:uid});
  batch.set(db.doc(`users/${uid}/vehicles/car`),{id:'car',userId:uid,fuelType:'petrol'});
  batch.set(db.doc('stations/partner'),{id:'partner',active:true,isPartner:true,petrolPricePaise:10000,dieselPricePaise:9000});
  batch.set(db.doc('reward_accounts/'+uid),{userId:uid,availablePoints:0,lifetimePoints:0,currentTier:'bronze',stampsCompleted:0});
  batch.set(db.doc('rewards/voucher'),{id:'voucher',active:true,pointsCost:75});
  await batch.commit();
  // Client REST write runs through real emulator rules with trusted request-time timestamp.
  const response=await fetch(`http://127.0.0.1:8080/v1/projects/${project}/databases/(default)/documents:commit`,{
    method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+auth.idToken},body:JSON.stringify({writes:[{
      update:{name:`projects/${project}/databases/(default)/documents/fuel_transactions/triggered`,fields:{
        id:{stringValue:'triggered'},userId:{stringValue:uid},vehicleId:{stringValue:'car'},stationId:{stringValue:'partner'},fuelType:{stringValue:'petrol'},
        amountPaise:{integerValue:'200000'},quantityMl:{integerValue:'20000'},pricePerLitrePaise:{integerValue:'10000'},
        status:{stringValue:'pending'},pointsEarned:{integerValue:'0'},verifiedAt:{nullValue:null},
      }},updateTransforms:[{fieldPath:'createdAt',setToServerValue:'REQUEST_TIME'}],currentDocument:{exists:false},
    }]})});
  assert.equal(response.status,200,await response.text());
  const verified=await waitVerified('triggered');assert.equal(verified.pointsEarned,200);
  assert.equal(verified.verificationMethod,'development_structural');
  const noAuth=await callable('redeemReward',{rewardId:'voucher',requestId:'integration_request_1'});
  assert.equal(noAuth.status,401);
  const spoofed=await callable('redeemReward',{rewardId:'voucher',requestId:'integration_request_1',userId:'victim'},auth.idToken);
  assert.equal(spoofed.status,400);
  const [first,retry]=await Promise.all(Array.from({length:2},()=>callable('redeemReward',{rewardId:'voucher',requestId:'integration_request_1'},auth.idToken)));
  assert.equal(first.status,200);assert.equal(retry.status,200);
  assert.equal(first.body.result.redemptionId,retry.body.result.redemptionId);
  assert.equal((await db.doc('reward_accounts/'+uid).get()).data().availablePoints,125);
  const forbidden=await callable('reverseFuelTransaction',{transactionId:'triggered'},auth.idToken);
  assert.equal(forbidden.status,403);
  // A second earning permits a valid compensating reversal despite the prior redemption.
  await db.doc('fuel_transactions/second').set({
    id:'second',userId:uid,vehicleId:'car',stationId:'partner',fuelType:'petrol',amountPaise:100000,
    quantityMl:10000,pricePerLitrePaise:10000,status:'pending',pointsEarned:0,verifiedAt:null,createdAt:FieldValue.serverTimestamp(),
  });await waitVerified('second');
  await getAuth(app).setCustomUserClaims(uid,{fuelVerifier:true});
  const privileged=await accountToken(email);
  const reversed=await callable('reverseFuelTransaction',{transactionId:'triggered'},privileged.idToken);
  assert.equal(reversed.status,200);assert.equal(reversed.body.result.result,'reversed');
  const repeat=await callable('reverseFuelTransaction',{transactionId:'triggered'},privileged.idToken);
  assert.equal(repeat.body.result.result,'already_reversed');
  assert.equal((await db.doc('reward_accounts/'+uid).get()).data().availablePoints,25);
  assert.equal((await db.collection('reward_ledger').get()).size,4);
});
