> Fuel Stat policy v2 (6 October 2026): see [restructuring report](FUEL_STAT_RESTRUCTURE.md) for the current points multipliers, four missions, single vehicle and payment schema. Old policy descriptions below are historical. The new migration is prepared locally and has not been deployed.

# Trusted Fuel Rewards server

## Implementation and safety boundary

TypeScript / Firebase Admin SDK / Node.js 22. Three second-generation Functions
are configured, **not deployed**. Admin uses Firebase-managed credentials; do not
put service-account JSON or tokens in Flutter, source control, or logs.
Existing Firebase Core/Auth/Firestore and Android Gradle versions are retained.
The only new Flutter package is `cloud_functions: 6.3.3`.

The default region is `asia-south1`. Confirm the existing **default** Firestore
database location before deployment. Set `FUNCTIONS_REGION` consistently in the
server environment and Flutter `--dart-define=FUNCTIONS_REGION=...` if different.

There is exactly one fuel-processing entry point:
`processPendingFuelTransaction`, a document-create trigger on
`fuel_transactions/{transactionId}`. It does not trigger on its own status writes.
Firebase documents [at-least-once, unordered event delivery](https://firebase.google.com/docs/functions/firestore-events);
the engine reads current state inside a Firestore transaction, not a stale event.
Transient infrastructure errors are retried. Permanent integrity errors are logged
as `fuel_processing_review` and require operator reconciliation; no partial award.

## DEVELOPMENT VERIFICATION — not evidence of a purchase

`DevelopmentPurchaseVerifier` automatically accepts structurally valid claims,
**not** real-world purchase evidence. Verified transactions and earning ledgers
store `verificationMethod: development_structural`; Flutter visibly labels them
**DEVELOPMENT VERIFICATION · not proof of a fuel purchase**.

Auto-approval is enabled only for:

- Local Functions emulator with a `demo-` project ID; or
- `DEVELOPMENT_VERIFICATION_ENABLED=true` **and** an exact project-ID match in
  `DEVELOPMENT_VERIFICATION_PROJECT_IDS` (comma-separated).

Defaults are false/empty. Use a separate development Firebase project; never put
the production project in this allowlist. `functions/.env.example` documents all
settings. `.env.local` is emulator-only; it is not a deployment configuration.
For an explicitly chosen development project, manually create the ignored
`functions/.env.<development-project-id>` with both development settings enabled
and the region. Do not enable these on `fule-stat` if it holds production data.

`ProductionPurchaseVerifier` deliberately returns `deferred`: valid claims remain
pending, without awards. Real pump/QR/receipt verification and purchase-ID
deduplication are **not implemented**. Replace this verifier boundary with trusted
evidence verification; keep the atomic reward engine. Existing pending documents
will not be replayed automatically by an on-create trigger: plan an authorized
backfill/reprocessing procedure before activating real verification.

## Atomic fuel processing

The server validates document identity, zero initial points/null verification,
existing user, owned vehicle and matching fuel, active partner station and supported
fuel. The station's positive catalogue price determines supported petrol/diesel;
an optional server `supportedFuelTypes` array further restricts it. Nonpartners are
rejected for this partner-only MVP.

Amount/quantity/price are safe positive bounded integers, matching client rule
bounds (₹100–₹10,000, up to 200,000 ml). Price must match the trusted catalogue.
Integer cross multiplication allows **at most 1 ml** rounding error. A station
price change before processing rejects a stale claim; production needs a trusted
purchase-time price/evidence snapshot, not a client-controlled override.

`fuelPoints` in `functions/src/rewards/policy.ts` is authoritative:
`BigInt(amountPaise) / 1000n` rounded down. ₹1000 earns 100 points. Dart's policy
is presentation/estimation only, never a credit writer.

In one transaction the engine:

1. Creates `reward_ledger/fuelEarn_<transactionId>` with the positive credit.
2. Updates `reward_accounts/{uid}` available and lifetime points.
3. Updates monthly integer totals and derives all mission flags (two partner
   refills, one verified refill, 30,000 ml).
4. Sets the monthly stamp state and derives unique Passport months/count and
   twelve-month annual eligibility. No actual money, voucher or annual payout.
5. Updates account tier/stamp count and finalizes the verified transaction.

Month is derived from the rule-enforced server `createdAt`, in India UTC+05:30,
not client device time or delayed processing time. Monthly IDs zero-pad the month.
Tier is based on the **current India calendar year's** Passport: bronze 0–2,
silver 3–5, gold 6–11, platinum 12. Historical processing updates its original
Passport without assigning last year's tier to this year's account. Account
`tierYear` records the year. A calendar rollover refresh for accounts without new
activity remains production work; annual Passport/provider reads already use the
current year.

Verified/rejected/reversed records are no-ops on retry. Deterministic ledger
creation and transaction conflict retries prevent duplicate credits, litres,
refill counts or stamps. A pending record with an existing earning ledger is
treated as corrupted state, not re-awarded. Different transaction IDs are distinct
claims: this does **not** deduplicate a real receipt entered twice.

Invalid claims get trusted `rejected`, zero points, `processedAt` and a safe
machine reason code. No aggregate or ledger is written. Flutter shows only
“Refill could not be verified.”, not internal anti-fraud diagnostics.

Server-added transaction fields: `processedAt`, `verificationMethod`,
`processorVersion: 1`, immutable `rewardContribution` (original validated values,
program year/month and points); rejected records have `rejectionCode`, reversed
records `reversedAt`. Clients cannot create these extra fields or update records.

## Authenticated redemption

`redeemReward` accepts **only** `{rewardId, requestId}`. Firebase callable auth
supplies UID; extra fields including arbitrary UID/cost/balance are rejected.
The server reads active reward/cost and the user's account, then atomically debits
available points, creates a negative `rewardRedeem` ledger and a redemption with
`status: pending`. Lifetime earned points are unchanged. This is a reservation /
request, **not voucher fulfilment**. No automatic fulfillment/cancellation/refund
endpoint is provided; those need an audited compensating workflow later.

`requestId` must contain 16–128 ASCII letters/digits/underscore/hyphen. Redemption
ID is SHA-256 of `JSON.stringify([authenticatedUid, requestId])`. Debit ledger ID
is `rewardRedeem_<redemptionId>`. Same user/key returns the original result even
if price/availability later changes; reusing it for another reward is a conflict.
Concurrent distinct keys cannot overdraw the transactional balance.

Flutter retains an unacknowledged cryptographic request ID per reward for the
signed-in session, including screen navigation, and reuses it after failure.
Inputs are disabled while confirming/submitting. Retry remains available even if
a lost successful response already reduced the streamed balance. Only a confirmed
response completes the intent; the balance always comes from Firestore. A process
restart/sign-out loses in-memory intent IDs: users must check redemption history
before intentionally requesting again. Durable cross-restart intent storage is
remaining production hardening, not a guarantee of this phase.

## Privileged reversal

`reverseFuelTransaction` accepts only `{transactionId}` and requires authenticated
`fuelVerifier: true` custom claim. Claim issuance is restricted to trusted Admin /
IAM operations; no client/admin dashboard or claim-granting endpoint is added.
Preserve other existing claims if provisioning an operator.

For this engine's verified records, reversal uses the immutable original
contribution and earning ledger, never today's edited/deleted vehicle or station.
One atomic transaction appends `fuelReverse_<transactionId>` with negative points,
reduces available **and lifetime** points, subtracts original monthly spend/ml/
counts, derives flags/Passport/tier/annual eligibility, and sets `reversed`.
Audit documents are never deleted; repeated reversal is a no-op. If other refills
still satisfy the mission, its stamp remains valid.

If available points cannot cover the credited amount, or any integrity guard
fails, reversal is **blocked for trusted reconciliation**, with no negative balance
and no partial changes. Cancelling fulfilled rewards, recovering debt, reversing
legacy/untracked verified records, and manual repairs are not automated here.

## Security and logging

Client Firestore write restrictions remain intact. Only stricter 128-character
transaction/vehicle/station IDs were added to match processing bounds. Admin
bypasses client rules; review deployment/runtime service-account IAM.
Callable Firebase Auth is mandatory; authenticated ordinary users cannot reverse.
`REQUIRE_APP_CHECK=false` initially, because Android App Check is not configured.
After configuring the Android provider and app integration, set it to `true`;
runtime adapters then require SDK-verified `request.app` before any writes.
See [Firebase App Check guidance](https://firebase.google.com/docs/app-check/cloud-functions).
Rate limits, fraud controls, App Check rollout and privileged IAM audit remain
production hardening; maxInstances 10 is a capacity ceiling, not rate limiting.

Structured logs identify function, event ID / transaction ID, user/operator and
safe result. Never log raw requests, tokens, credentials, or sensitive receipts.

## Local validation (no production access)

Use **Node 22** and Java 21. Scripts refuse non-local Firestore/Auth hosts, use
isolated `demo-fuel-rewards`, and clear only its emulator documents. Stop any other
emulator on ports 8080, 5001, 9099 before running. Do not run suites concurrently.

```powershell
Set-Location D:\EV\EV-Stat\functions
npm.cmd ci
npm.cmd run build
npm.cmd test
$env:JAVA_HOME = 'D:\Android Studio\jbr'
$env:PATH = $env:JAVA_HOME + '\bin;' + $env:PATH
$env:DEBUG = ''
npm.cmd run test:emulator
npm.cmd run test:integration
Set-Location ..\tools\firestore
npm.cmd ci
npm.cmd test
```

If global Node is not 22, a temporary runtime can be used without upgrading it:
`npx.cmd --yes --package=node@22 --call "npm.cmd run test:integration"`.
Emulators may emit a harmless local Google metadata lookup timeout.

Dependency audit currently reports two moderate transitive advisories (`uuid`
and dependent `gaxios`) through Admin SDK's optional `@google-cloud/storage`.
This phase does not use Storage or UUID v3/v5/v6 APIs. Review upstream patches /
reachability before production; no broad audit-fix/dependency upgrades were applied.

Tests include integer policy/tier/calendar boundaries, invalid claims, concurrent
duplicate and distinct events, exactly one stamp, annual unlock/removal, safe
reversal, missing-account atomic failure, concurrent redemption and retry/conflict.
The integration test submits through authenticated Firestore REST/rules, runs the
actual trigger and callable endpoints, and checks unauthenticated/forged UID and
unprivileged reversal denial. Security suites still deny client financial/stamp
writes. Flutter tests preserve the full independent demo flow and test safe
callable payload/errors/session guards and streamed presentation.

Latest local results: Functions install/build passed; 8 policy tests, 30 Firestore
backend emulator tests, 1 actual trigger/callable integration scenario and 7 client
security-rule suites passed. Functions suites were run under Node 22.23.3.
Flutter analyze reports no issues; all 44 Flutter tests pass, including demo flow
and lost-response retries without local debits. Android release build passed:
`D:\EV\EV-Stat\build\app\outputs\flutter-apk\app-release.apk`
(54,549,599 bytes; 52.0 MB reported by Flutter), APK v2 signature verified.
Icon tree-shaking remains enabled; the existing nonblocking Cupertino font warning
remains. No Android build-system versions changed in this phase.

## Files changed in this phase

Server/configuration: `.gitignore`, `firebase.json`, new `firebase.emulators.json`,
`functions/package.json`, `functions/package-lock.json`, `functions/tsconfig.json`,
`functions/.env.example`; new sources `src/index.ts`, `src/fuel/processor.ts`,
`src/fuel/verification.ts`, `src/fuel/reversal.ts`, `src/rewards/policy.ts`,
`src/rewards/redemption.ts`, `src/passport/policy.ts`, `src/shared/errors.ts`,
`src/shared/aggregate.ts`, `src/shared/callable.ts` (all under functions/).
New server tests: `functions/test/policy.test.cjs`, `functions/test/emulator.test.cjs`,
`functions/test/integration.test.cjs`.

Client: `pubspec.yaml`, `pubspec.lock`,
`lib/backend/backend_providers.dart`, `lib/backend/domain/models.dart`,
`lib/backend/presentation_adapter.dart`, `lib/backend/repositories/repositories.dart`,
new `lib/backend/repositories/firebase_redemption_service.dart`,
`lib/features/fuel/fuel_models.dart`, `lib/features/fuel/fuel_widgets.dart`,
`lib/features/wallet/wallet_page.dart`. Client tests:
`test/backend_presentation_test.dart`, new `test/firebase_redemption_service_test.dart`,
new `test/wallet_server_test.dart`.

Security/docs: `firestore.rules`, `tools/firestore/rules.test.mjs`,
`docs/BACKEND.md`, new `docs/FUNCTIONS.md`.
Ignored emulator `.env.local`, compiled functions/lib, node_modules, logs and
Flutter build/plugin state are generated, not committed source edits.
Existing unrelated worktree changes were preserved; no iOS/Web implementation.

## Manual deployment — do not execute automatically

Review project, billing, database location, IAM, development gates, and
[Firebase deployment prerequisites](https://firebase.google.com/docs/functions/get-started)
first. Use defaults **false/empty** for development approval on production.
Create an ignored `functions/.env.fule-stat` explicitly with:

```dotenv
FUNCTIONS_REGION=asia-south1
DEVELOPMENT_VERIFICATION_ENABLED=false
DEVELOPMENT_VERIFICATION_PROJECT_IDS=
REQUIRE_APP_CHECK=false
```

Keep the actual confirmed region instead if different; set App Check true only
after its Android rollout. Production verification remains deferred regardless.

```powershell
Set-Location D:\EV\EV-Stat
npm.cmd --prefix functions ci
npm.cmd --prefix functions run build
& .\functions\node_modules\.bin\firebase.cmd login
& .\functions\node_modules\.bin\firebase.cmd deploy --only firestore:rules,firestore:indexes --project fule-stat
& .\functions\node_modules\.bin\firebase.cmd deploy --only functions:fuel-rewards --project fule-stat
```

No deployment or production data mutation was performed by this implementation.
After an authorized deployment, Android sign-in/refill/streams/redemption/offline
and re-login need a live device smoke test. Existing release debug-key signing is
unchanged; configure a production signing key before distribution.

Stop at this phase: real purchase verification, partner fulfilment, App Check /
fraud controls and reconciliation procedures are follow-up work, not new UI,
payments, maps, QR scanning, notifications or dashboards in this change.
