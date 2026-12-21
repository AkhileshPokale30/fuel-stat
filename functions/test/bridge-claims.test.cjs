const test = require('node:test');
const assert = require('node:assert/strict');
const { claimsForSupabase, assertTargetProject, TARGET_PROJECT_ID } = require('../scripts/prepare-supabase-claims.cjs');

test('Admin bridge targets only the user-selected Firebase project', () => {
  assert.equal(TARGET_PROJECT_ID, 'fuel-stat-ba651');
  assert.doesNotThrow(() => assertTargetProject('fuel-stat-ba651'));
  for (const project of ['fule-stat', 'other-project', undefined]) {
    assert.throws(() => assertTargetProject(project), /refusing a different target/);
  }
});

test('Supabase bridge claim preserves privileged Firebase claims without granting privilege', () => {
  const existing = { fuelVerifier: true, anotherFlag: 'keep' };
  assert.deepEqual(claimsForSupabase(existing), { ...existing, role: 'authenticated' });
  assert.deepEqual(existing, { fuelVerifier: true, anotherFlag: 'keep' });
  assert.deepEqual(claimsForSupabase(), { role: 'authenticated' });
});
test('Supabase bridge role assignment is idempotent and refuses conflicting roles', () => {
  const existing = { role: 'authenticated', fuelVerifier: true };
  assert.deepEqual(claimsForSupabase(existing), existing);
  assert.throws(() => claimsForSupabase({ role: 'service_role' }), /operator review/);
});
