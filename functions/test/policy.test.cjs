const {test} = require('node:test');
const assert = require('node:assert/strict');
const {Timestamp} = require('firebase-admin/firestore');
const {fuelPoints, missionFlags, tierFor} = require('../lib/rewards/policy');
const {programMonth, updatePassportMonths} = require('../lib/passport/policy');
const {selectVerifier} = require('../lib/fuel/verification');
const {authenticatedUid, strictInput, safeCallableError} = require('../lib/shared/callable');
const {redemptionId} = require('../lib/rewards/redemption');

test('integer reward calculation and invalid inputs', () => {
  assert.equal(fuelPoints(100000),100);
  assert.equal(fuelPoints(100999),100);
  for (const value of [0,-1,1.5,NaN,Number.MAX_SAFE_INTEGER+1]) assert.throws(() => fuelPoints(value));
});
test('monthly thresholds and required missions', () => {
  assert.equal(missionFlags(29999,2,2,300000).litresTargetCompleted,false);
  assert.equal(missionFlags(30000,2,2,300000).missionCompleted,true);
  assert.equal(missionFlags(30000,1,1,300000).firstRefillCompleted,true);
  assert.equal(missionFlags(30000,1,1,300000).secondRefillCompleted,false);
  assert.equal(missionFlags(30000,2,0,300000).missionCompleted,false);
});
test('unique Passport months, annual eligibility and reversal', () => {
  const result = updatePassportMonths([1,1,2],3,true);
  assert.deepEqual(result.completedMonths,[1,2,3]);
  assert.equal(result.totalStamps,3);
  const full = updatePassportMonths(Array.from({length:11},(_,i)=>i+1),12,true);
  assert.equal(full.annualRewardUnlocked,true);
  assert.equal(updatePassportMonths(full.completedMonths,12,false).annualRewardUnlocked,false);
});
test('all tier boundaries', () => {
  for (const [n,tier] of [[0,'bronze'],[2,'bronze'],[3,'silver'],[5,'silver'],[6,'gold'],[11,'gold'],[12,'platinum']])
    assert.equal(tierFor(n),tier);
});
test('trusted India month boundary and timestamp validation', () => {
  const now = Timestamp.fromDate(new Date('2026-12-31T20:00:00Z'));
  assert.deepEqual(programMonth(Timestamp.fromDate(new Date('2026-09-30T18:30:00Z')),now),{year:2026,month:10});
  assert.throws(() => programMonth(null,now));
  assert.throws(() => programMonth(Timestamp.fromDate(new Date('2027-01-01T20:00:00Z')),now));
});
test('development verifier fails closed outside an explicit development project', () => {
  assert.equal(selectVerifier(false,false,'fule-stat','').decide({}),'deferred');
  assert.equal(selectVerifier(false,true,'fule-stat','another-project').decide({}),'deferred');
  assert.equal(selectVerifier(true,false,'fule-stat','').decide({}),'deferred');
  assert.equal(selectVerifier(true,false,'demo-fuel-rewards','').decide({}),'development_structural');
  assert.equal(selectVerifier(false,true,'fuel-dev','fuel-dev').decide({}),'development_structural');
});
test('callable input cannot supply UID, points or arbitrary keys; auth is required', () => {
  assert.throws(() => authenticatedUid({}),/UNAUTHENTICATED/);
  assert.equal(authenticatedUid({auth:{uid:'alice'}}),'alice');
  for (const extra of [{userId:'bob'},{pointsCost:1},{availablePoints:999999}])
    assert.throws(() => strictInput({rewardId:'reward',requestId:'request1234567890',...extra},['rewardId','requestId']));
  const error = safeCallableError(new Error('secret credential'));
  assert.equal(error.code,'internal');
  assert.ok(!error.message.includes('secret'));
});
test('redemption id is stable, user scoped, unambiguous', () => {
  assert.equal(redemptionId('alice','same'),redemptionId('alice','same'));
  assert.notEqual(redemptionId('alice','same'),redemptionId('bob','same'));
  assert.notEqual(redemptionId('a','bc'),redemptionId('ab','c'));
});

test('tier multipliers floor base points first, with integer arithmetic', () => {
  for(const [bps,expected] of [[10000,100],[11000,110],[12500,125],[15000,150]]) {
    assert.equal(fuelPoints(100000,bps),expected);
    assert.equal(fuelPoints(100999,bps),expected);
  }
  assert.equal(fuelPoints(1900,15000),1);
  assert.throws(()=>fuelPoints(100000,12345));
});
test('spend objective is exactly 300000 paise alongside all other objectives', () => {
  assert.equal(missionFlags(30000,2,2,299900).spendTargetCompleted,false);
  assert.equal(missionFlags(30000,2,2,299900).missionCompleted,false);
  assert.equal(missionFlags(29999,2,2,300000).missionCompleted,false);
  assert.equal(missionFlags(30000,2,2,300000).missionCompleted,true);
});
