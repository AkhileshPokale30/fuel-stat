'use strict';

const TARGET_PROJECT_ID = 'fuel-stat-ba651';
function assertTargetProject(project) {
  if (project !== TARGET_PROJECT_ID) {
    throw new Error(`Firebase project must be ${TARGET_PROJECT_ID}; refusing a different target.`);
  }
}

// Manual, server-side Admin SDK tool. No credential files are created or put in
// Flutter. Read-only by default; a selected UID and --apply are both required.
function claimsForSupabase(existing = {}) {
  if (existing.role !== undefined && existing.role !== 'authenticated') {
    throw new Error('Conflicting role requires explicit operator review');
  }
  return { ...existing, role: 'authenticated' };
}
async function main() {
  if (process.env.FIREBASE_AUTH_EMULATOR_HOST) {
    throw new Error('Emulator auth environment is set; confirm the intended target before using this operator tool.');
  }
  const args = process.argv.slice(2);
  const uid = args.find(a => a.startsWith('--uid='))?.slice(6);
  const project = args.find(a => a.startsWith('--project='))?.slice(10);
  assertTargetProject(project);
  if (!uid || uid.length > 128 ||
      args.some(a => !a.startsWith('--uid=') && !a.startsWith('--project=') && a !== '--apply')) {
    throw new Error(`Usage: --project=${TARGET_PROJECT_ID} --uid=SELECTED_FIREBASE_UID [--apply]`);
  }
  const { initializeApp, applicationDefault } = require('firebase-admin/app');
  const { getAuth } = require('firebase-admin/auth');
  initializeApp({ projectId: project, credential: applicationDefault() });
  const auth = getAuth();
  const user = await auth.getUser(uid);
  const claims = claimsForSupabase(user.customClaims);
  if (user.customClaims?.role === 'authenticated') {
    console.log('Selected user already has the authenticated role; no change.');
    return;
  }
  if (!args.includes('--apply')) {
    console.log('DRY RUN: selected user needs role=authenticated. Existing claims will be preserved.');
    return;
  }
  // Serialize claim administration operationally; Admin SDK has no claims CAS.
  const current = await auth.getUser(uid);
  await auth.setCustomUserClaims(uid, claimsForSupabase(current.customClaims ?? claims));
  console.log('Selected user updated. Refresh the Firebase ID token or sign out/in.');
}
module.exports = { claimsForSupabase, assertTargetProject, TARGET_PROJECT_ID };
if (require.main === module) {
  main().catch(error => {
    console.error(error.code ? `Admin operation failed (${error.code}); review server credentials/permissions.` : error.message);
    process.exitCode = 1;
  });
}
