const {test,before,beforeEach,after} = require('node:test');
const assert = require('node:assert/strict');
const {initializeApp,deleteApp} = require('firebase-admin/app');
const {getFirestore,Timestamp} = require('firebase-admin/firestore');
const {processFuelTransaction} = require('../lib/fuel/processor');
const {reverseFuelTransaction} = require('../lib/fuel/reversal');
const {redeemReward} = require('../lib/rewards/redemption');
const {DevelopmentPurchaseVerifier,ProductionPurchaseVerifier} = require('../lib/fuel/verification');
const project = 'demo-fuel-rewards';
assert.match(process.env.FIRESTORE_EMULATOR_HOST ?? '',/^127\.0\.0\.1:8080$/,'Emulator-only tests refuse production access');
const app = initializeApp({projectId:project});
const db = getFirestore(app);
const now = Timestamp.fromDate(new Date('2026-12-31T10:00:00Z'));
const createdAt = Timestamp.fromDate(new Date('2026-12-10T10:00:00Z'));
const verifier = new DevelopmentPurchaseVerifier();
const read = async path => (await db.doc(path).get()).data();
const processFuel = id => processFuelTransaction(db,id,verifier,now);
async function fuel(id,overrides={}) {
  await db.doc('fuel_transactions/'+id).set({
    id,userId:'alice',vehicleId:'car',stationId:'partner',fuelType:'petrol',
    amountPaise:100000,quantityMl:10000,pricePerLitrePaise:10000,
    status:'pending',pointsEarned:0,verifiedAt:null,createdAt,...overrides,
  });
}
before(async () => { await db.doc('health/emulator').set({ok:true}); });
beforeEach(async () => {
  const response = await fetch(`http://127.0.0.1:8080/emulator/v1/projects/${project}/databases/(default)/documents`,{method:'DELETE'});
  assert.equal(response.status,200);
  const batch=db.batch();
  batch.set(db.doc('users/alice'),{id:'alice'});
  batch.set(db.doc('users/alice/vehicles/car'),{id:'car',userId:'alice',fuelType:'petrol'});
  batch.set(db.doc('stations/partner'),{id:'partner',active:true,isPartner:true,petrolPricePaise:10000,dieselPricePaise:9000});
  batch.set(db.doc('reward_accounts/alice'),{userId:'alice',availablePoints:0,lifetimePoints:0,currentTier:'bronze',stampsCompleted:0});
  batch.set(db.doc('rewards/voucher'),{id:'voucher',active:true,pointsCost:75});
  await batch.commit();
});
after(async () => {await db.terminate();await deleteApp(app);});

test('1000 rupees awards exactly 100 points with one atomic contribution',async()=>{
  await fuel('one');assert.equal((await processFuel('one')).result,'verified');
  const transaction=await read('fuel_transactions/one');
  assert.equal(transaction.pointsEarned,100);assert.ok(transaction.verifiedAt instanceof Timestamp);
  assert.equal(transaction.verificationMethod,'development_structural');
  assert.equal((await read('reward_accounts/alice')).availablePoints,100);
  const progress=await read('monthly_progress/alice_2026_12');
  assert.equal(progress.fuelQuantityMl,10000);assert.equal(progress.verifiedRefills,1);
  assert.equal(progress.firstRefillCompleted,true);assert.equal(progress.secondRefillCompleted,false);
  assert.equal((await read('reward_ledger/fuelEarn_one')).points,100);
});
test('same event repeated concurrently produces one ledger, points award and litres contribution',async()=>{
  await fuel('retry');
  const results=await Promise.all(Array.from({length:8},()=>processFuel('retry')));
  assert.equal(results.filter(r=>r.result==='verified').length,1);
  assert.equal((await read('reward_accounts/alice')).availablePoints,100);
  assert.equal((await read('monthly_progress/alice_2026_12')).fuelQuantityMl,10000);
  assert.equal((await db.collection('reward_ledger').get()).size,1);
});
test('concurrent distinct refills complete one monthly mission and one Passport stamp',async()=>{
  await fuel('first',{amountPaise:150000,quantityMl:15000});
  await fuel('second',{amountPaise:150000,quantityMl:15000});
  await Promise.all([processFuel('first'),processFuel('second')]);
  await Promise.all([processFuel('first'),processFuel('second')]);
  const progress=await read('monthly_progress/alice_2026_12');
  assert.equal(progress.fuelQuantityMl,30000);assert.equal(progress.secondRefillCompleted,true);
  assert.equal(progress.missionCompleted,true);assert.equal(progress.stampAwarded,true);
  assert.deepEqual((await read('passports/alice_2026')).completedMonths,[12]);
  assert.equal((await read('passports/alice_2026')).totalStamps,1);
});
test('29999 ml stays incomplete, exactly 30000 ml crosses the target',async()=>{
  await fuel('first',{amountPaise:150000,quantityMl:15000});
  await fuel('second',{amountPaise:149990,quantityMl:14999});
  await processFuel('first');await processFuel('second');
  assert.equal((await read('monthly_progress/alice_2026_12')).litresTargetCompleted,false);
  await fuel('third',{amountPaise:10000,quantityMl:1000});await processFuel('third');
  assert.equal((await read('monthly_progress/alice_2026_12')).litresTargetCompleted,true);
});
for(const [previous,tier] of [[2,'silver'],[5,'gold'],[11,'platinum']]) {
  test(`${previous+1} stamps derive ${tier} and annual eligibility`,async()=>{
    const months=Array.from({length:previous},(_,i)=>i+1);
    await db.doc('passports/alice_2026').set({policyVersion:2,userId:'alice',year:2026,completedMonths:months,totalStamps:999,annualRewardUnlocked:false});
    await fuel('first',{amountPaise:150000,quantityMl:15000});
    await fuel('second',{amountPaise:150000,quantityMl:15000});
    await processFuel('first');await processFuel('second');
    const passport=await read('passports/alice_2026'),account=await read('reward_accounts/alice');
    assert.equal(passport.totalStamps,previous+1);assert.equal(account.currentTier,tier);
    assert.equal(account.stampsCompleted,previous+1);assert.equal(passport.annualRewardUnlocked,previous===11);
  });
}
for(const [label,modify,code] of [
  ['wrong vehicle owner',()=>db.doc('users/alice/vehicles/car').update({userId:'bob'}),'INVALID_VEHICLE'],
  ['inactive station',()=>db.doc('stations/partner').update({active:false}),'INVALID_STATION'],
  ['nonpartner station',()=>db.doc('stations/partner').update({isPartner:false}),'NOT_PARTNER'],
  ['unsupported station fuel',()=>db.doc('stations/partner').update({supportedFuelTypes:['diesel']}),'UNSUPPORTED_FUEL'],
  ['missing user',()=>db.doc('users/alice').delete(),'INVALID_USER'],
]) test(`${label} is rejected without any reward mutation`,async()=>{
  await modify();await fuel('bad');assert.equal((await processFuel('bad')).reason,code);
  assert.equal((await read('fuel_transactions/bad')).status,'rejected');
  assert.equal((await read('reward_accounts/alice')).availablePoints,0);
  assert.equal((await db.collection('reward_ledger').get()).size,0);
  assert.equal((await db.collection('monthly_progress').get()).size,0);
});
for(const [label,overrides,code] of [
  ['fractional money',{amountPaise:100000.1},'INVALID_AMOUNT'],
  ['zero quantity',{quantityMl:0},'INVALID_QUANTITY'],
  ['catalogue price mismatch',{pricePerLitrePaise:9900},'PRICE_MISMATCH'],
  ['inconsistent quantity',{quantityMl:9998},'INVALID_QUANTITY'],
  ['client points',{pointsEarned:100},'INVALID_TRANSACTION'],
  ['future timestamp',{createdAt:Timestamp.fromDate(new Date('2027-02-01'))},'INVALID_TIMESTAMP'],
]) test(`${label} fails trusted validation`,async()=>{
  await fuel('bad',overrides);assert.equal((await processFuel('bad')).reason,code);
  assert.equal((await db.collection('reward_ledger').get()).size,0);
});
test('rounding tolerance of 1 ml is accepted',async()=>{
  await fuel('round',{quantityMl:9999});assert.equal((await processFuel('round')).result,'verified');
});
test('production proof boundary leaves structurally valid transactions pending without credits',async()=>{
  await fuel('pending');assert.equal((await processFuelTransaction(db,'pending',new ProductionPurchaseVerifier(),now)).result,'deferred');
  assert.equal((await read('fuel_transactions/pending')).status,'pending');
  assert.equal((await db.collection('reward_ledger').get()).size,0);
});
test('missing aggregate account fails closed atomically',async()=>{
  await db.doc('reward_accounts/alice').delete();await fuel('missing');
  await assert.rejects(processFuel('missing'),/RECONCILIATION_REQUIRED/);
  assert.equal((await read('fuel_transactions/missing')).status,'pending');
  assert.equal((await db.collection('reward_ledger').get()).size,0);
});
test('trusted submission month uses India timezone, not processing month',async()=>{
  await fuel('late',{createdAt:Timestamp.fromDate(new Date('2026-09-30T18:30:00Z'))});await processFuel('late');
  assert.equal((await read('monthly_progress/alice_2026_10')).verifiedRefills,1);
  assert.equal(await read('monthly_progress/alice_2026_12'),undefined);
});
test('redemption commits one debit and pending record, retry survives reward deactivation',async()=>{
  await fuel('earn');await processFuel('earn');
  const key='request_1234567890';
  const results=await Promise.all(Array.from({length:8},()=>redeemReward(db,'alice','voucher',key)));
  assert.equal(results.filter(r=>!r.alreadyProcessed).length,1);
  const account=await read('reward_accounts/alice');assert.equal(account.availablePoints,25);assert.equal(account.lifetimePoints,100);
  assert.equal((await db.collection('redemptions').get()).size,1);
  assert.equal((await db.collection('reward_ledger').where('type','==','rewardRedeem').get()).size,1);
  await db.doc('rewards/voucher').update({active:false});
  assert.equal((await redeemReward(db,'alice','voucher',key)).alreadyProcessed,true);
});
test('different concurrent redemption requests cannot overspend',async()=>{
  await fuel('earn');await processFuel('earn');
  const results=await Promise.allSettled(['request_1234567890','request_1234567891'].map(key=>redeemReward(db,'alice','voucher',key)));
  assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
  assert.equal((await read('reward_accounts/alice')).availablePoints,25);
  assert.equal((await db.collection('redemptions').get()).size,1);
});
test('insufficient points, inactive/invalid rewards and conflicting keys make no partial writes',async()=>{
  await assert.rejects(redeemReward(db,'alice','voucher','request_1234567890'),/INSUFFICIENT_POINTS/);
  assert.equal((await db.collection('redemptions').get()).size,0);
  assert.equal((await db.collection('reward_ledger').get()).size,0);
  await fuel('earn');await processFuel('earn');
  await db.doc('rewards/bad').set({id:'bad',active:true,pointsCost:0});
  await assert.rejects(redeemReward(db,'alice','bad','request_1234567890'),/RECONCILIATION_REQUIRED/);
  await db.doc('rewards/bad').update({pointsCost:1,active:false});
  await assert.rejects(redeemReward(db,'alice','bad','request_1234567890'),/INACTIVE_REWARD/);
  await redeemReward(db,'alice','voucher','request_1234567890');
  await assert.rejects(redeemReward(db,'alice','bad','request_1234567890'),/REQUEST_CONFLICT/);
  assert.equal((await read('reward_accounts/alice')).availablePoints,25);
});
test('full reversal compensates once and removes annual eligibility/tier/stamp without deleting history',async()=>{
  await db.doc('passports/alice_2026').set({policyVersion:2,userId:'alice',year:2026,completedMonths:Array.from({length:11},(_,i)=>i+1)});
  await fuel('first',{amountPaise:150000,quantityMl:15000});await fuel('second',{amountPaise:150000,quantityMl:15000});
  await processFuel('first');await processFuel('second');
  const results=await Promise.all([reverseFuelTransaction(db,'second',now),reverseFuelTransaction(db,'second',now)]);
  assert.equal(results.filter(r=>r.result==='reversed').length,1);
  const account=await read('reward_accounts/alice');assert.equal(account.availablePoints,187);assert.equal(account.lifetimePoints,187);
  assert.equal(account.currentTier,'gold');assert.equal(account.stampsCompleted,11);
  const passport=await read('passports/alice_2026');assert.equal(passport.annualRewardUnlocked,false);
  assert.equal((await read('monthly_progress/alice_2026_12')).stampAwarded,false);
  assert.equal((await read('monthly_progress/alice_2026_12')).fuelQuantityMl,15000);
  assert.equal((await read('reward_ledger/fuelReverse_second')).points,-187);
  assert.equal((await read('reward_ledger/fuelEarn_second')).points,187);
  assert.equal((await processFuel('second')).result,'already_processed');
});
test('spent points block reversal for reconciliation with no negative balance or partial changes',async()=>{
  await fuel('earn');await processFuel('earn');await redeemReward(db,'alice','voucher','request_1234567890');
  await assert.rejects(reverseFuelTransaction(db,'earn',now),/RECONCILIATION_REQUIRED/);
  assert.equal((await read('fuel_transactions/earn')).status,'verified');
  assert.equal((await read('reward_accounts/alice')).availablePoints,25);
  assert.equal(await read('reward_ledger/fuelReverse_earn'),undefined);
  assert.equal((await read('monthly_progress/alice_2026_12')).verifiedRefills,1);
});
test('reversal uses immutable contribution even after station/vehicle catalogue changes',async()=>{
  await fuel('earn');await processFuel('earn');
  await db.doc('stations/partner').delete();await db.doc('users/alice/vehicles/car').delete();
  await reverseFuelTransaction(db,'earn',now);
  assert.equal((await read('reward_accounts/alice')).availablePoints,0);
});
test('reversal preserves a stamp when the remaining two refills still meet the mission',async()=>{
  for (const id of ['one','two','three']) {
    await fuel(id,{amountPaise:150000,quantityMl:15000});await processFuel(id);
  }
  await reverseFuelTransaction(db,'three',now);
  assert.equal((await read('monthly_progress/alice_2026_12')).fuelQuantityMl,30000);
  assert.equal((await read('monthly_progress/alice_2026_12')).stampAwarded,true);
  assert.equal((await read('passports/alice_2026')).totalStamps,1);
});
test('tampered original contribution blocks reversal without corrupting the ledger',async()=>{
  await fuel('earn');await processFuel('earn');
  await db.doc('fuel_transactions/earn').update({'rewardContribution.quantityMl':9999});
  await assert.rejects(reverseFuelTransaction(db,'earn',now),/RECONCILIATION_REQUIRED/);
  assert.equal((await read('reward_accounts/alice')).availablePoints,100);
  assert.equal(await read('reward_ledger/fuelReverse_earn'),undefined);
});

for(const [stamps,points] of [[0,100],[3,110],[6,125],[12,150]]) test(`trusted 1000 rupees with ${stamps} stamps awards ${points} points`,async()=>{
  await db.doc('passports/alice_2026').set({policyVersion:2,userId:'alice',year:2026,completedMonths:Array.from({length:stamps},(_,i)=>i+1)});
  await fuel('tier'); await processFuel('tier');
  assert.equal((await read('reward_ledger/fuelEarn_tier')).points,points);
  assert.equal((await read('fuel_transactions/tier')).pointsEarned,points);
});
test('legacy progress and passport require audited migration rather than reinterpretation',async()=>{
  await db.doc('passports/alice_2026').set({userId:'alice',year:2026,completedMonths:[1,2,3]});
  await fuel('legacy');
  await assert.rejects(processFuel('legacy'),/RECONCILIATION_REQUIRED/);
  assert.equal((await read('reward_accounts/alice')).availablePoints,0);
  assert.equal((await read('fuel_transactions/legacy')).status,'pending');
});
