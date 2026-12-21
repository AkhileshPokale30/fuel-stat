import { readFileSync } from 'node:fs';
import { before, after, beforeEach, test } from 'node:test';
import {
  initializeTestEnvironment, assertFails, assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, doc, getDoc, getDocs, orderBy, query,
  runTransaction, serverTimestamp, setDoc, setLogLevel, Timestamp,
  updateDoc, where,
} from 'firebase/firestore';
import assert from 'node:assert/strict';

setLogLevel('silent');
let environment;
let alice, bob, anonymous;
const profile = (uid) => ({
  id: uid, displayName: 'Member', email: uid + '@example.test',
  photoUrl: null, phoneNumber: null, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
});
const account = (uid) => ({
  userId: uid, availablePoints: 0, lifetimePoints: 0,
  currentTier: 'bronze', stampsCompleted: 0, updatedAt: serverTimestamp(),
});
const vehicle = (uid, id = 'car') => ({
  id, userId: uid, nickname: 'My car', registrationNumber: 'KA01TEST',
  vehicleType: 'Car', fuelType: 'petrol',
  createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
});
const transaction = (id, uid = 'alice', overrides = {}) => ({
  id, userId: uid, vehicleId: 'car', stationId: 'station', fuelType: 'petrol',
  amountPaise: 100000, quantityMl: 10000, pricePerLitrePaise: 10000,
  status: 'pending', pointsEarned: 0, createdAt: serverTimestamp(),
  verifiedAt: null, ...overrides,
});
before(async () => {
  environment = await initializeTestEnvironment({
    projectId: 'demo-fuel-rewards',
    firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8') },
  });
  alice = environment.authenticatedContext('alice', { email: 'alice@example.test' }).firestore();
  bob = environment.authenticatedContext('bob', { email: 'bob@example.test' }).firestore();
  anonymous = environment.unauthenticatedContext().firestore();
});
after(async () => { await environment?.cleanup(); });
beforeEach(async () => {
  await environment.clearFirestore();
  await environment.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'stations/station'), {
      id: 'station', active: true, isPartner: true,
      petrolPricePaise: 10000, dieselPricePaise: 9000,
    });
    await setDoc(doc(db, 'stations/inactive'), { id: 'inactive', active: false });
    await setDoc(doc(db, 'rewards/reward'), { id: 'reward', active: true, pointsCost: 100 });
    await setDoc(doc(db, 'rewards/inactive'), { id: 'inactive', active: false });
    await setDoc(doc(db, 'users/alice/vehicles/car'), vehicle('alice'));
    await setDoc(doc(db, 'users/bob/vehicles/bob-car'), vehicle('bob', 'bob-car'));
  });
});

test('first-login transaction bootstraps once and preserves application profile', async () => {
  async function bootstrap() {
    await runTransaction(alice, async (tx) => {
      const userRef = doc(alice, 'users/alice');
      const accountRef = doc(alice, 'reward_accounts/alice');
      const userDoc = await tx.get(userRef);
      const accountDoc = await tx.get(accountRef);
      if (!userDoc.exists()) tx.set(userRef, profile('alice'));
      if (!accountDoc.exists()) tx.set(accountRef, account('alice'));
    });
  }
  await assertSucceeds(bootstrap());
  await assertSucceeds(updateDoc(doc(alice, 'users/alice'), {
    displayName: 'Custom application name', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(bootstrap());
  const saved = await getDoc(doc(alice, 'users/alice'));
  assert.equal(saved.data().displayName, 'Custom application name');
  assert.equal((await getDoc(doc(alice, 'reward_accounts/alice'))).data().availablePoints, 0);
  await assertFails(getDoc(doc(bob, 'users/alice')));
  await assertFails(getDoc(doc(anonymous, 'users/alice')));
  await assertFails(updateDoc(doc(alice, 'users/alice'), { email: 'spoof@example.test', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(alice, 'users/alice'), { admin: true, updatedAt: serverTimestamp() }));
  await assertFails(setDoc(doc(bob, 'users/alice'), profile('alice')));
  await assertFails(deleteDoc(doc(alice, 'users/alice')));
});

test('reward account initialization permits only exact zero and no later mutations', async () => {
  for (const [field, value] of [
    ['availablePoints',100], ['lifetimePoints',100], ['stampsCompleted',12],
    ['currentTier','platinum'], ['availablePoints',0.5], ['admin',true],
  ]) {
    await assertFails(setDoc(doc(alice, 'reward_accounts/alice'), { ...account('alice'), [field]: value }));
  }
  await assertSucceeds(setDoc(doc(alice, 'reward_accounts/alice'), account('alice')));
  await assertSucceeds(getDoc(doc(alice, 'reward_accounts/alice')));
  await assertFails(getDoc(doc(bob, 'reward_accounts/alice')));
  await assertFails(updateDoc(doc(alice, 'reward_accounts/alice'), { availablePoints: 100 }));
  await assertFails(setDoc(doc(alice, 'reward_accounts/alice'), account('alice')));
  await assertFails(deleteDoc(doc(alice, 'reward_accounts/alice')));
});

test('vehicles have owner-only CRUD and immutable identity fields', async () => {
  const ref = doc(alice, 'users/alice/vehicles/new-car');
  await assertSucceeds(setDoc(ref, vehicle('alice', 'new-car')));
  await assertSucceeds(getDocs(collection(alice, 'users/alice/vehicles')));
  await assertSucceeds(updateDoc(ref, { nickname: 'Updated', fuelType: 'diesel', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { userId: 'bob', updatedAt: serverTimestamp() }));
  await assertFails(setDoc(doc(alice, 'users/alice/vehicles/forged'), vehicle('bob', 'forged')));
  await assertFails(getDoc(doc(bob, 'users/alice/vehicles/new-car')));
  await assertFails(deleteDoc(doc(bob, 'users/alice/vehicles/new-car')));
  await assertSucceeds(deleteDoc(ref));
});

test('station and reward queries require signed-in and active filters', async () => {
  for (const name of ['stations','rewards']) {
    await assertSucceeds(getDocs(query(collection(alice, name), where('active','==',true))));
    await assertFails(getDocs(collection(alice, name)));
    await assertFails(getDocs(query(collection(anonymous, name), where('active','==',true))));
    await assertFails(getDoc(doc(alice, name + '/inactive')));
    await assertFails(setDoc(doc(alice, name + '/new'), { active: true }));
  }
  await assertSucceeds(getDocs(query(collection(alice, 'stations'),
    where('active','==',true), where('isPartner','==',true))));
});

test('fuel submissions are integer pending zero-point records for owned vehicles', async () => {
  await assertSucceeds(setDoc(doc(alice, 'fuel_transactions/valid'), transaction('valid')));
  assert.equal((await getDoc(doc(alice, 'fuel_transactions/valid'))).data().status, 'pending');
  let i = 0;
  for (const overrides of [
    {userId:'bob'}, {vehicleId:'bob-car'}, {stationId:'inactive'},
    {stationId:'missing'}, {fuelType:'diesel'}, {status:'verified'},
    {status:'reversed'}, {pointsEarned:100}, {verifiedAt:serverTimestamp()},
    {amountPaise:100000.5}, {quantityMl:10000.5}, {pricePerLitrePaise:9999},
    {quantityMl:30000}, {amountPaise:-1}, {quantityMl:0},
    {createdAt:Timestamp.fromMillis(0)}, {admin:true},
    {vehicleId:'v'.repeat(129)}, {stationId:'s'.repeat(129)},
    {verificationMethod:'development_structural'}, {rewardContribution:{points:100}},
  ]) {
    const id = 'invalid-' + i++;
    await assertFails(setDoc(doc(alice, 'fuel_transactions/' + id), transaction(id,'alice',overrides)));
  }
  await assertFails(setDoc(doc(anonymous, 'fuel_transactions/anonymous'), transaction('anonymous')));
  const longId = 'x'.repeat(129);
  await assertFails(setDoc(doc(alice, 'fuel_transactions/' + longId), transaction(longId)));
  await assertFails(updateDoc(doc(alice, 'fuel_transactions/valid'), { status:'verified', pointsEarned:100 }));
  await assertFails(updateDoc(doc(alice, 'fuel_transactions/valid'), { amountPaise:50000 }));
  await assertFails(deleteDoc(doc(alice, 'fuel_transactions/valid')));
});

test('fuel history is scoped by userId and sorted by createdAt', async () => {
  await assertSucceeds(setDoc(doc(alice, 'fuel_transactions/history'), transaction('history')));
  await assertSucceeds(getDocs(query(collection(alice,'fuel_transactions'),
    where('userId','==','alice'),orderBy('createdAt','desc'))));
  await assertFails(getDocs(collection(alice,'fuel_transactions')));
  await assertFails(getDoc(doc(bob,'fuel_transactions/history')));
  await assertFails(getDocs(query(collection(bob,'fuel_transactions'),where('userId','==','alice'))));
});

test('progress/passport permit empty own reads; ledger and redemption stay server-only', async () => {
  await assertSucceeds(getDoc(doc(alice, 'monthly_progress/alice_2026_10')));
  await assertSucceeds(getDoc(doc(alice, 'passports/alice_2026')));
  for (const [name, id] of [
    ['monthly_progress','alice_2026_10'], ['passports','alice_2026'],
    ['reward_ledger','entry'], ['redemptions','redemption'],
  ]) {
    await assertFails(setDoc(doc(alice, name + '/' + id), { userId:'alice', points:100, stampAwarded:true }));
    await environment.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), name + '/' + id), { userId:'alice', createdAt:serverTimestamp() });
    });
    await assertSucceeds(getDoc(doc(alice, name + '/' + id)));
    await assertFails(getDoc(doc(bob, name + '/' + id)));
    await assertFails(updateDoc(doc(alice, name + '/' + id), { stampAwarded:true, points:100 }));
    await assertFails(deleteDoc(doc(alice, name + '/' + id)));
    await assertSucceeds(getDocs(query(collection(alice,name),where('userId','==','alice'))));
  }
  await assertFails(getDoc(doc(alice, 'unrecognized/anything')));
});
