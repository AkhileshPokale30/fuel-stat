> Fuel Stat policy v2 (6 October 2026): see [restructuring report](FUEL_STAT_RESTRUCTURE.md) for the current points multipliers, four missions, single vehicle and payment schema. Old policy descriptions below are historical. The new migration is prepared locally and has not been deployed.

# Firebase backend foundation

## Status and deployment boundary

The Android application is wired to Cloud Firestore 6.6.0 and the existing Firebase Authentication project `fule-stat` (Android application ID `fule.stat`). Existing Firebase Core 4.11.0, Auth 6.5.3, Google Sign-In and Android build versions are retained. No live Firebase project configuration, security deployment or production data changes were performed by this implementation.

Live Google sign-in and Firestore persistence still need an authenticated Android device smoke test after the console actions below. The local rules emulator verifies security; it does not prove a live deployment.

The subsequent trusted-server phase now implements Cloud Functions and callable redemption, but nothing has been deployed. See [FUNCTIONS.md](FUNCTIONS.md) for the implemented flow, explicit development-verification gate, reversal policy, emulator tests and deployment instructions. Until authorized deployment/verification activation, real transactions remain pending. Demo mode stays independent.

## Activate the real backend

1. In Firebase Console, open project **fule-stat**, then Build → Firestore Database → Create database. Create the **default** Cloud Firestore database in production mode. Select the desired region deliberately (India region `asia-south1` is a possible choice for this India-first application); database location is a deployment decision. If the database already exists, keep its existing region and data.
2. Retain Authentication → Sign-in method → Google enabled. Keep the existing Android app registration `fule.stat` and Google OAuth configuration. Check that the SHA-1/SHA-256 of the key used to sign the APK are registered. This project's current release build uses the debug signing key. Do not replace google-services.json unless the Firebase app configuration has actually changed.
3. Publish **firestore.rules** and **firestore.indexes.json** to this project. The local Firebase CLI is included under tools/firestore. From the repository root, after logging in to the correct Google account:

   ```powershell
   & .\tools\firestore\node_modules\.bin\firebase.cmd login
   & .\tools\firestore\node_modules\.bin\firebase.cmd deploy --only firestore:rules,firestore:indexes --project fule-stat
   ```

   Review the project ID before executing the deployment. Wait for the compound indexes to become ready.
4. Create station and reward catalogue records through Firebase Console or a trusted Admin SDK process, with the exact typed fields below. Do not enable client writes or public test rules to seed data. Use true integer Firestore number values for paise, millilitres and points. Use timestamps for dates, booleans for flags, and null for optional fields.
5. Install the default release APK, sign in with Google, and verify `users/{Firebase UID}` and the zero `reward_accounts/{Firebase UID}` document. Update the application display name in Console, sign out/in, and verify that it is preserved.
6. In Profile, add a vehicle. Open an active station, select your vehicle and submit a refill. Verify the matching owner UID, integer quantities, `status: pending`, `pointsEarned: 0`, server `createdAt`, and null `verifiedAt` at submission. After authorized deployment to an explicitly gated development project, the trigger verifies eligible claims and streams authoritative results; default production verification remains deferred.
7. Check another signed-in account has no access to that profile, vehicle, transaction, account, ledger, progress, Passport or redemption.

The package was chosen using its [official pub.dev dependency metadata](https://pub.dev/packages/cloud_firestore/versions/6.6.0). Queries and security follow [Firebase's rules/query requirements](https://firebase.google.com/docs/firestore/security/rules-query), including owner predicates and active catalogue filters.

## Persistent schema

Document IDs are selectors; identifying fields are also stored in each record. Money is integer **paise**, quantity is integer **millilitres**. Dates are Firestore Timestamp values. Domain DateTime fields can be null during unresolved local server-timestamp writes.

| Collection/document | Fields |
| --- | --- |
| `users/{uid}` | `id` (String), `displayName` (String), `email` (String), `photoUrl` (String?), `phoneNumber` (String?), `createdAt` (timestamp?), `updatedAt` (timestamp?) |
| `users/{uid}/vehicles/{vehicleId}` | `id` (String), `userId` (String), `nickname` (String), `registrationNumber` (String), `vehicleType` (String), `fuelType` (FuelType), `createdAt` (timestamp?), `updatedAt` (timestamp?) |
| `stations/{stationId}` | `id` (String), `name` (String), `brand` (String), `address` (String), `latitude` (number (coordinate)), `longitude` (number (coordinate)), `isPartner` (bool), `petrolPricePaise` (int), `dieselPricePaise` (int), `active` (bool), `createdAt` (timestamp?), `updatedAt` (timestamp?) |
| `fuel_transactions/{transactionId}` | `id` (String), `userId` (String), `vehicleId` (String), `stationId` (String), `fuelType` (FuelType), `amountPaise` (int), `quantityMl` (int), `pricePerLitrePaise` (int), `status` (TransactionStatus), `pointsEarned` (int), `createdAt` (timestamp?), `verifiedAt` (timestamp?) |
| `reward_accounts/{uid}` | `userId` (String), `availablePoints` (int), `lifetimePoints` (int), `currentTier` (RewardTier), `stampsCompleted` (int), `updatedAt` (timestamp?) |
| `reward_ledger/{ledgerEntryId}` | `id` (String), `userId` (String), `transactionId` (String?), `redemptionId` (String?), `type` (LedgerEntryType), `points` (int), `reason` (String), `createdAt` (timestamp?) |
| `monthly_progress/{uid}_{year}_{month}` | `userId` (String), `year` (int), `month` (int), `fuelSpendPaise` (int), `fuelQuantityMl` (int), `verifiedRefills` (int), `verifiedPartnerRefills` (int), `firstRefillCompleted` (bool), `secondRefillCompleted` (bool), `verifiedRefillCompleted` (bool), `litresTargetCompleted` (bool), `missionCompleted` (bool), `stampAwarded` (bool), `updatedAt` (timestamp?) |
| `passports/{uid}_{year}` | `userId` (String), `year` (int), `completedMonths` (List<int>), `totalStamps` (int), `annualRewardUnlocked` (bool), `updatedAt` (timestamp?) |
| `rewards/{rewardId}` | `id` (String), `title` (String), `description` (String), `pointsCost` (int), `type` (String), `valuePaise` (int?), `active` (bool), `createdAt` (timestamp?) |
| `redemptions/{redemptionId}` | `id` (String), `userId` (String), `rewardId` (String), `pointsSpent` (int), `status` (RedemptionStatus), `createdAt` (timestamp?), `redeemedAt` (timestamp?) |

`monthly_progress` adds `verifiedPartnerRefills` so the two-partner-refill condition is independently represented. `fuelSpendPaise` and `fuelQuantityMl` are totals of verified refills for the program month; partner refill count is tracked separately. Pending, rejected and reversed records do not count. No stored percentage is authoritative.

Progress ID month is zero-padded (`uid_2026_01`, `uid_2026_10`); Passport ID is `uid_2026`. Program dates are calculated in India time (UTC+05:30), with provider invalidation at midnight.

Transaction statuses: `pending`, `verified`, `rejected`, `reversed`.
Tier values: `bronze`, `silver`, `gold`, `platinum`.
Ledger types: `fuelEarn`, `rewardRedeem`, `manualAdjustment`, `reversal`, `referral`, `bonus`. Referral/bonus model values are reserved; no referral feature is implemented.
Redemption statuses: `pending`, `fulfilled`, `rejected`, `cancelled`.

## Repository and provider architecture

Screens receive Riverpod state or call repository methods; none obtains FirebaseFirestore.instance. Persistent domain models are in lib/backend/domain and remain separate from legacy showcase snapshots and demo display models.

- UserRepository: ensure missing profile/account, observe profile, update normal profile.
- VehicleRepository: createVehicle, getVehicles, updateVehicle, deleteVehicle.
- StationRepository: getStations (active; optional partner filter), getStationById.
- FuelTransactionRepository: stable request ID, pending submission, metadata-aware owner history.
- RewardsRepository: reward account, immutable ledger reads, active catalogue, owner redemptions.
- PassportRepository: monthly progress and annual Passport reads.
- VerifiedTransactionProcessor: no privileged client implementation; Functions handle verification/reversal. RedemptionService: authenticated callable adapter, sending only rewardId/requestId.

Profile/bootstrap reads the authenticated Firebase identity. An online Firestore transaction reads both documents before creating only missing records, using server timestamps. Existing application profile fields are never overwritten at login. Existing cached profile/account documents let returning users proceed offline. No predefined vehicle is created.

The existing screen layouts use a **presentation adapter** over the Firestore streams. That adapter reads backend reward/progress/stamp values; it does not calculate credits or write mission completion.

## Demo versus Firebase

Default: `BackendMode.firebase`. An explicit compile setting switches the provider layer to the preserved demo repository:

```powershell
& D:\EV\flutter\bin\flutter.bat run --dart-define=BACKEND_MODE=demo
& D:\EV\flutter\bin\flutter.bat build apk --release --dart-define=BACKEND_MODE=demo
```

Debug “Continue as Demo User” also selects demo mode. In release/profile that unauthenticated entry remains disabled; a demo-mode release still requires the existing Google sign-in flow.

| Feature | Firebase mode | Demo mode |
| --- | --- | --- |
| Identity | Existing Firebase Auth UID | Debug entry or real identity with simulated business account |
| Profile | Firestore AppUser, preserves application name | Existing demo profile |
| Vehicles | Owner Firestore list and manual Add Vehicle | Existing sample Hyundai Creta, local only |
| Stations / details | Active Firestore catalogue; no fabricated distance/rating/live availability | Existing local sample locations/prices |
| Refills / history | Real pending Firestore submissions; ownership enforced | Existing simulated verified refills |
| Dashboard / points / membership | Firestore reward account; no seed balance | Existing local points/stamps |
| Tank Meter / monthly mission | Backend monthly totals/flags; zero/empty until processed | Existing deterministic October mission |
| Passport | Backend completed months/eligibility; no automatic client stamps | Existing local stamped months |
| Analytics | Backend monthly totals; station chart shows verified history | Existing demo totals and seeded savings |
| Rewards | Active Firestore catalogue; authenticated callable requests, streamed server balances/history; fulfilment pending | Existing local simulated redemption |

Savings statistics are hidden in Firebase mode because realised savings are not implemented. The profile preference “Manage vehicles” remains a later UI feature; update/delete repository methods are available, while this phase adds only the small vehicle creation dialog.

Switching modes/authenticated users reconstructs the demo repository and real listeners; demo state is never written into Firestore. Deployment/network errors surface a bounded loading/error view with retry and sign-out, rather than silently reverting to sample account balances.

## Offline and submission semantics

Android keeps [Firestore's normal persistent cache](https://firebase.google.com/docs/firestore/manage-data/enable-offline); no custom synchronization engine is added. Transaction history listens to metadata changes. Queued writes show **Pending · waiting to sync**; server-stored verified records read offline show **Verified · cached**. Cached transaction state is indicated in the page banner.

First provisioning needs connectivity if profile/account are not cached. Initial listeners and writes have finite 15-second UI waits. A timed-out write is **not cancelled** by Dart's timeout and may synchronize later. The submission dialog retains its request ID and freezes its inputs for retry. Reusing a cached identical request waits for pending writes instead of creating another record. Users are told to check history before submitting again. Creating a new request intentionally creates a new pending record; trusted receipt deduplication remains a verification-stage responsibility.

Station price/type/quantity are validated at submission, but these records remain untrusted receipt claims. No client-generated estimate proves a fuel purchase. Security checks are repeated by Firestore rules even if Flutter validation is bypassed.

## Security rules

Default deny. Signed-in users may read only active station/reward catalogue data and their own profile, vehicles and business data.

- Profile: create own typed profile with auth email and server timestamps; update only displayName, photoUrl, phoneNumber and updatedAt. No arbitrary admin/reward fields or identity/timestamp rewrites.
- Vehicles: owner-only CRUD, immutable id/userId/createdAt on update.
- Transactions: owner-only reads, create-only pending records; owned vehicle, matching fuel type, active station, catalogue price, positive bounded integer totals and consistent amount/quantity required. Zero points and null verification timestamp are mandatory. All client updates/deletes are denied.
- Reward account: own reads; one missing-document creation at exact zero/bronze, with no extra fields. All subsequent client mutations/deletes denied.
- Ledger, monthly progress, Passport and redemptions: own reads; every client write denied.
- Missing progress/Passport documents can be read as empty by signed-in users, without allowing access to another user's existing documents.
- Station/reward writes: trusted server/Console only. Admin SDK authorization is controlled by IAM because server SDKs bypass mobile security rules.

No admin dashboard, custom claim issuance or privileged client mutation path is provided. The reversal callable requires an Admin-issued `fuelVerifier` custom claim, as documented in FUNCTIONS.md.

## Indexes

Three compound descending-history indexes match the implemented queries: `fuel_transactions(userId, createdAt)`, `reward_ledger(userId, createdAt)`, and `redemptions(userId, createdAt)`. Active/partner station filtering uses equality predicates and Firestore single-field index merging, so an additional compound index is unnecessary for the current query. No broad collection scans for private history.

## Cloud Functions implementation boundary

The following architecture checklist has now been implemented locally (not deployed); see FUNCTIONS.md for actual entry points, tests and production boundaries:

1. Authenticate/authorize the verifier and validate a real purchase, receipt identity, owned vehicle, station, integer amounts/quantity and partner status. Ordinary users must not be able to invoke privileged verification.
2. Run a Firestore transaction that reads the fuel record, account, progress and Passport plus a deterministic ledger/deduplication key. Already processed records must be a no-op. Do not merely flip pending → verified from a client.
3. Calculate points using the domain rule `amountPaise ~/ 1000` (₹10 = one point), then append an immutable `fuelEarn` ledger record referencing transactionId and update available/lifetime points atomically.
4. Add verified totals to the India-time month determined from the original refill createdAt; increment verifiedRefills and verifiedPartnerRefills independently. Recompute the flags from underlying totals: >=2 verified partner refills, >=1 verified refill, and >=30000 total verified ml.
5. If complete and not previously stamped, mark stampAwarded and add that month to completedMonths exactly once in the same atomic operation. Maintain totalStamps/account.stampsCompleted and tiers (0–2 bronze, 3–5 silver, 6–11 gold, 12 platinum). Set annualRewardUnlocked only at all twelve distinct months. No annual payout.
6. Implement rejection/reversal as separate authorized operations with immutable reversal ledger entries and explicit account/progress/Passport reconciliation. Do not delete audit records.
7. Callable redemption derives userId from auth and uses a client request ID for deduplication. It atomically validates reward existence/active status/current server cost and sufficient balance, debits points, appends rewardRedeem ledger, and creates redemption. The client does not provide trusted points cost or change its balance.

Concurrent trigger delivery and repeat redemption requests now have server/emulator tests. Real purchase/receipt deduplication is not implemented: structural development verification is not proof of purchase. Keep service account credentials outside the app/repository.

## Local development tooling and validation

Foundation-phase validation (superseded by the trusted-server results in FUNCTIONS.md): flutter pub get succeeded; flutter analyze reported no issues;
all 37 Flutter tests passed; all 7 Firestore security emulator suites passed;
the emulator-only station seed succeeded; flutter build apk --release produced
build/app/outputs/flutter-apk/app-release.apk (51.6 MB), with its APK v2 signature
verified. Live Firebase deployment and authenticated Android persistence testing
remain manual activation steps. The existing non-blocking Cupertino font warning
remains, and the full Firestore build emitted a Java unchecked-operations note.
Icon tree-shaking was retained.

Node >=22 and Java 21 are needed for the included Firebase CLI/emulator version. Install isolated development tooling and run the security suites:

```powershell
Set-Location tools/firestore
npm.cmd ci
$env:JAVA_HOME = 'D:\Android Studio\jbr'
$env:PATH = $env:JAVA_HOME + '\bin;' + $env:PATH
$env:DEBUG = ''
npm.cmd test
```

The suites use the isolated local **demo-fuel-rewards** project, never fule-stat. They test bootstrap/profile preservation, zero-only reward account creation, owner vehicle CRUD, active-only catalogues, forged/refill constraints, scoped history, and deny all client ledger/mission/stamp/redemption changes.

Optional station fixture:

```powershell
& .\node_modules\.bin\firebase.cmd emulators:exec --only firestore --project demo-fuel-rewards --config ../../firebase.json "node seed.mjs"
```

The fixture is **local emulator only**, clearly prefixes names with DEVELOPMENT DEMO, and sets developmentSeed=true. It refuses non-local emulator endpoints, never writes production stations, and does not create vehicles for users. The Flutter app is configured for its real project; it does not automatically point to this isolated security-test emulator. Use Console/trusted admin tooling to create deliberately chosen development records for fule-stat.

Flutter validation:

```powershell
& D:\EV\flutter\bin\flutter.bat pub get
& D:\EV\flutter\bin\flutter.bat analyze
& D:\EV\flutter\bin\flutter.bat test
& D:\EV\flutter\bin\flutter.bat build apk --release
```

Tests cover domain precision/rules, all model serialization, pending/cached/verified presentation, session identity changes, real-controller mutation denial, loading/errors, existing navigation and the full retained demo flow.

## Remaining work in priority order

1. Create/confirm the live database, deploy rules/indexes, enter catalogue data, and smoke-test sign-in, profile, vehicle, pending submission and offline/re-login on Android.
2. Replace structural development approval with real trusted purchase verification and receipt deduplication; atomic reward processing is implemented.
3. Establish operational reconciliation for reversals whose credits have already been spent, legacy records and alerting; atomic safe reversal/tests are implemented.
4. Implement trusted reward fulfilment and cancellation/refund workflows; authenticated atomic reservation/debit and status presentation are implemented.
5. Add vehicle edit/delete and normal profile editing to the UI using the existing repository contracts; add pagination when history volume warrants it.

Payments, QR, maps, live prices, notifications, referrals, dashboards and payouts remain outside this phase.
