# Supabase migration: opt-in Flutter Android backend

> HISTORICAL FIREBASE BRIDGE NOTES — superseded on 2026-10-05.
> The current Android app uses Supabase Auth directly and no Firebase Flutter
> dependencies. Follow [the current Supabase Auth guide](SUPABASE_AUTH.md),
> not the Firebase claim/configuration or old APK instructions below.

The original three SQL migrations were operator-deployed on 2026-10-05.
Firebase Auth, Google Sign-In, Firestore repositories, Functions source and demo
mode remain. No existing user balances/data were copied or reset. The default
backend mode remains Firebase; Supabase is an explicit build-time selection.

On 2026-10-05 the user selected Firebase project `fuel-stat-ba651` instead of the
legacy Android project `fule-stat`. Android app `fule.stat` is now registered in
the selected project and its supplied `google-services.json` is applied to Android.
The prior public Android client configuration is preserved in ignored file
`config/google-services.fule-stat.20261005.backup.json`. Google sign-in is enabled;
register signing SHA-1 `60:85:ED:5C:E1:25:03:13:03:EF:1F:7D:F5:51:C2:E9:AC:80:AD:82`
for the current debug-signed release. Rebuild Android before retrying this project;
the older APKs listed below still use `fule-stat`. No iOS/Web settings are changed.
The Admin SDK private key is not an Android client configuration file and must
never be copied into Flutter assets or the APK. Admin-key filenames are Git-ignored;
move private credentials outside the source tree and keep them only in a trusted
operator environment.

Migration `20261005010000_firebase_project.sql` switches the private issuer/audience
setting only when no user/account/financial data exists, and refuses an unexpected
prior project. The user approved its deployment and selected-account claim update
on 2026-10-05; both were applied and verified. The hosted account and financial
tables were empty at the read-only preflight. Development verification remains
disabled. Firebase UID `5aTyYSgpOXQzKTPWNKPZxdI1xU13` now has `role: authenticated`;
no other user claims were changed. The release signing SHA-1 is registered and
Google sign-in is enabled. Existing Firebase users and data are not transferred
between projects. Every other signed-in UID needs separate trusted role provisioning;
no all-user update or automatic signup hook was deployed. Refresh the Firebase token
by signing out and back in after installing the rebuilt APK.

## Flutter configuration and modes

Use the official `supabase_flutter` package, pinned to 2.18.0. No Supabase JS,
SSR or Next.js dependencies. Tested SDK: Flutter 3.41.9 / Dart 3.11.5.

`BACKEND_MODE` accepts `firebase` (default), `supabase`, or `demo`. Unknown values
fail rather than silently selecting demo data. Release demo selection is explicit;
the existing visible demo-entry button remains debug-only.

`config/supabase.example.json` documents the build-time configuration. The supplied
publishable key is in ignored `config/supabase.local.json`, not Dart source or
`.env`. A publishable key is public client configuration, not a database/admin key.
Do not add database passwords, service-role/secret keys, Firebase Admin credentials,
Supabase management tokens or Firebase ID tokens to either Flutter configuration file.

```powershell
flutter pub get
flutter analyze
flutter test
# Opt-in Supabase build, only after completing the dashboard/SQL steps below:
flutter build apk --release --dart-define-from-file=config/supabase.local.json
# Firebase backend mode (also uses the selected Android Firebase project):
flutter build apk --release
```

Both commands write `build/app/outputs/flutter-apk/app-release.apk`; the last build
replaces the previous variant. Android INTERNET permission was already present.
Kotlin stays at 2.3.20. New AndroidX Browser 1.9.0/Core 1.17.0 AARs required AGP
8.9.1 instead of 8.6.0; AGP's documented minimum Gradle 8.11.1 replaces 8.7.
This is a targeted toolchain compatibility change, not a general package upgrade.
See [Android compatibility](https://developer.android.com/build/releases/agp-8-9-0-release-notes)
and [Kotlin compatibility](https://kotlinlang.org/docs/gradle-configure-project.html).
The existing release signing configuration uses the debug keystore: suitable for
an installable demo, not a Play production release.

## Migrations and tables

Apply these versioned files in order with Supabase CLI:

1. `20261003010000_schema.sql`: ten tables, foreign keys, checks, integer money/
   quantities, unique ledger/idempotency indexes and private settings.
2. `20261003010100_rls.sql`: RLS and narrow table/column grants.
3. `20261003010200_trusted_engine.sql`: SQL RPCs, processing/account triggers,
   serialized financial operations and safe Realtime publication setup.
4. `20261005010000_firebase_project.sql`: guarded switch to `fuel-stat-ba651`.
   The first three files remain unchanged because they have already been deployed.

Public tables: `profiles`, `vehicles`, `stations`, `fuel_transactions`,
`reward_accounts`, `reward_ledger`, `monthly_progress`, `fuel_passports`, `rewards`,
`redemptions`. Firebase `user_id` is TEXT. Entity IDs are UUIDs. There is no
`auth.users` dependency and no UUID cast of Firebase subjects.

For a disposable local Supabase stack, install Supabase CLI and Docker separately,
run `supabase start`, then `supabase db reset --local`. That reset erases only the
local stack and loads migrations plus development seed; do not run it against a
linked/remote database. Neither CLI nor Docker was available in this environment.

For the hosted project, an authorized operator must review the migrations and
confirm the target, then run:

```powershell
supabase link --project-ref grapqkyuuphipnrzbrck
supabase db push --linked --dry-run
# After review/approval of that exact target and migration plan:
supabase db push --linked
```

Hosted linking/database credentials belong only to the operator's CLI environment,
never the Flutter APK. Do not add `--include-seed` to a production deployment.
These files intentionally fail on conflicting pre-existing table/function names;
inspect them rather than dropping or replacing existing production objects.

## Firebase Auth bridge / dashboard prerequisites

1. In the correct Supabase project's Authentication settings, add the third-party
   Firebase integration for project ID **fuel-stat-ba651**. Existing Google sign-in still
   runs through Firebase, not Supabase Auth.
2. Firebase users need the Admin-issued custom claim `role: authenticated`.
   Without it, Supabase maps their tokens to `anon` and all private access fails.
3. Use trusted Firebase Admin credentials outside the app. A selected-user tool
   is prepared in `functions/scripts/prepare-supabase-claims.cjs`. It preserves
   existing custom claims (including `fuelVerifier`), refuses a conflicting role,
   and performs no write unless `--apply` is supplied:

   ```powershell
   cd functions
   node scripts/prepare-supabase-claims.cjs --project=fuel-stat-ba651 --uid=SELECTED_FIREBASE_UID
   # Only after inspecting that selected account and obtaining operator approval:
   node scripts/prepare-supabase-claims.cjs --project=fuel-stat-ba651 --uid=SELECTED_FIREBASE_UID --apply
   ```

4. Refresh the Firebase ID token (`getIdToken(true)`) after claim provisioning, or
   sign out and back in. Do not display, save or paste the token. Arrange trusted
   role provisioning for future sign-ups before enabling Supabase for all users;
   this phase does not deploy a new auth trigger or require Identity Platform.

The startup `accessToken` callback retrieves the current Firebase SDK ID token.
Session-scoped database clients additionally bind token retrieval to the captured
Firebase UID, preventing an old intent from executing as a newly signed-in user.
Firebase ID-token changes refresh channel auth. Identity changes dispose the old
client/channels. Supabase Auth persistence/refresh are not used; no app-managed
token store or second authentication session is introduced.

Official requirements: [Supabase Firebase integration](https://supabase.com/docs/guides/auth/third-party/firebase-auth)
and [Flutter initialization](https://supabase.com/docs/reference/dart/initializing).

## RLS / client permissions

The identity helper reads `auth.jwt()` and requires the Firebase issuer, audience,
authenticated role and nonempty string subject. An additional restrictive policy
guards all ten tables against other Firebase projects. Unauthenticated reads and
writes are denied. Clients cannot execute private helpers or edit private settings.

| Table | Authenticated client access |
| --- | --- |
| profiles | Own select/insert; update only normal profile fields, not identity/email/timestamps |
| vehicles | Own CRUD; cannot reassign ownership or forge server timestamps |
| stations, rewards | Select active rows only; no catalogue mutation |
| fuel_transactions | Own select; insert own claim with owned vehicle; default pending, zero points, server dates |
| reward_accounts, reward_ledger, monthly_progress, fuel_passports, redemptions | Own select only; all writes trusted |

Fuel client grants exclude status, points, verification, timestamps and contribution
columns. Account/ledger/progress/passport mutations are never performed by widgets
or repositories. Referenced vehicles cannot be deleted because their transactions
are retained for audit; unused owned vehicles can be deleted.

## Trusted SQL operations

`bootstrap_profile` derives UID/email from the signed JWT and atomically initializes
only a missing zero account; repeat calls never overwrite an existing balance.

The AFTER INSERT fuel trigger invokes private `process_fuel`. Validation checks
ownership, active partner station, fuel support, integer bounds, current catalogue
price and amount/quantity consistency within one millilitre of rounding. Bad
claims become rejected without earnings. Valid claims stay pending by default.

Private `development_verification_enabled` defaults to false. On an explicitly
disposable development/staging database ONLY, an operator can enable it:

```sql
-- DEVELOPMENT DATABASE ONLY: never enable this for real customer rewards.
update app_private.settings set development_verification_enabled=true where singleton;
```

Approved development records carry `verification_method=development_structural`
and the UI displays **DEVELOPMENT VERIFICATION · not proof of a fuel purchase**.
This is not fraud prevention or proof of payment. Production needs trusted QR/
pump evidence verification, which is deliberately not implemented or enabled.

Verified inserts atomically update status, unique earn ledger, account, monthly
progress, distinct month stamp, tier and annual eligibility. Points are integer
`amount_paise / 1000`. The India program calendar is derived from server timestamps.
Month target: 30000 ml plus two verified partner refills and at least one verified
refill. Tiers: 0–2 bronze, 3–5 silver, 6–11 gold, 12 platinum; 12 enables eligibility
only, never automatic cash or voucher fulfilment.

`process_pending_fuel_transaction` is a service-role-only operational replay RPC.
It does not let ordinary clients self-verify; replaying processed records is a no-op.
`redeem_reward` takes only reward/request IDs, derives UID from JWT, locks the reward
account and atomically creates one redemption/negative ledger/debit. A repeated
UID/request ID returns the same redemption even if that reward was later deactivated;
reuse for a different reward fails. Fulfilment remains pending, not a real voucher.

`reverse_fuel_transaction` requires trusted Firebase `fuelVerifier: true`, checks
the immutable contribution and original ledger, locks the account and atomically
adds one compensating ledger entry, reverses totals and recomputes mission/passport/
tier/eligibility. Reversal is rejected for spent/corrupt balances rather than
creating negative points or silently issuing debt. No client reversal UI is added.
All SECURITY DEFINER functions fix their search_path and deny PUBLIC/anon execution.

## Repositories, Realtime and offline behavior

All six Supabase repositories implement the existing interfaces. Riverpod selects
the backend centrally; UI does not import or call Supabase. The existing immutable
presentation adapter reads authoritative server totals for both real backends.
The wallet reuses request IDs across lost responses/screen navigation and never
locally debits real points. Fuel submission uses a UUID and checks duplicate claims
without updating an existing server-processed row.

Realtime INSERT/UPDATE signals trigger fresh authorized REST snapshots, with a
30-second fallback refresh for missed events, deletes and catalogue deactivation.
The migration disables DELETE/TRUNCATE broadcasts because Postgres Changes DELETE
payloads are not subject to ownership RLS. It refuses to alter a shared publication
containing unrelated tables or ALL TABLES without operator review. No unrelated
publication is created/modified. If no Realtime publication exists, REST polling
still works; enable/review hosted Realtime before the live smoke test.
See [Realtime limitations](https://supabase.com/docs/guides/realtime/postgres-changes).

Supabase does not pretend to offer Firestore's durable offline write queue/cache.
Initial requests are bounded by 15-second timeouts and existing retry/sign-out gates.
Request IDs currently survive navigation but not app restart; check server history
after an uncertain result. Add persistent UID-bound pending intents before production.
Catalogue/vehicle removals may take up to 30 seconds to appear. Test refresh/logout
and app lifecycle behavior on an actual Android device before changing defaults.

## Development seed

`supabase/seed.sql` has four fictional DEVELOPMENT DEMO stations (three partner test
fixtures and one nonpartner) and three fictional rewards. They are not real commercial
partners or fulfilment promises. Seed execution is idempotent and does not enable
development approval or seed user balances/stamps. Use only on local/staging.

## Tests and live smoke checklist

Validated during the Firebase project switch on 2026-10-05:

- `flutter clean`, `flutter pub get`: PASS; no dependency/toolchain upgrades.
- `flutter analyze`: PASS, no issues.
- `flutter test`: PASS, 58 tests.
- PostgreSQL migration/RLS/trusted engine: PASS, 28 tests including three guarded
  project-switch cases; legacy-project JWTs are rejected after the switch.
- Firebase Functions policy/claim bridge: PASS, 11 tests; TypeScript build PASS.
- Hosted issuer/audience setting, selected-user authenticated role, enabled Google
  provider and registered release SHA-1: verified through read-only checks.
- Supabase Android release rebuild: PASS (290.4 seconds), APK Signature Scheme v2
  verified. Compiled Android project ID is `fuel-stat-ba651`; the ARM64 application
  contains the configured Supabase URL and the APK contains no Admin-key files.
- Current APK: `build/app/outputs/flutter-apk/app-release.apk`, 57,006,035 bytes,
  SHA-256 `B0AB8E43DFB220BED62ED44179468817050A83C0E33901270877CC66ABFAF788`.
- On-device Google sign-in/account loading remains to be confirmed by the user.
  Install the new APK over the existing app, sign out, then sign in with the same
  Google email as the selected Firebase user. Another UID needs its own role claim.

Files changed for this project switch only: `.gitignore`,
`android/app/google-services.json`, `config/google-services.fule-stat.20261005.backup.json`
(ignored public client-config backup), `docs/SUPABASE.md`,
`functions/scripts/prepare-supabase-claims.cjs`, `functions/test/bridge-claims.test.cjs`,
`supabase/config.toml`, `supabase/migrations/20261005010000_firebase_project.sql`,
and `tools/supabase/database.test.mjs`. No UI or reward/business-logic files were
changed and no project dependencies were upgraded. Kotlin remains 2.3.20;
AGP remains 8.9.1 and Gradle remains 8.11.1. The earlier temporary removal of
`integration_test` remains in place; all normal Flutter tests still pass.

Historical baseline on 2026-10-03 (legacy `fule-stat` Firebase project):

- `flutter pub get`: PASS; existing Firebase package versions retained.
- `flutter analyze`: PASS, no issues.
- `flutter test`: PASS, 58 tests (existing demo/Firebase plus Supabase contracts/wallet).
- PostgreSQL migration/RLS/trusted engine: PASS, 25 tests.
- Firebase Functions policy/claim bridge: PASS, 10 tests; TypeScript build PASS.
- Supabase-selected release APK: PASS, then preserved separately.
- Default Firebase release APK: PASS, built last.
- Both APKs: Android APK Signature Scheme v2 verified; existing debug signing key.

Historical artifacts (each 57,006,023 bytes, about 54.4 MiB):

- Safe Firebase default: `build/app/outputs/flutter-apk/app-release.apk`
  SHA-256 `57D7E0672944203A51B59E7D468C3D3B760EB6F6494FB820C39DAF67DFC30DC3`.
- Opt-in Supabase: `build/app/outputs/flutter-apk/app-supabase-release-20261003.apk`
  SHA-256 `D0BED00EAF997381693EB80AEDBDD0FBD5467860E344B0A9E1415338472F06CD`.

`flutter clean` removed those older generated build outputs on 2026-10-05. They are
not the current download targets; source and the prior public Android Firebase
configuration are preserved, but use the new selected-project release APK below.

Verified package `fule.stat`, minimum Android API 24, target API 36, INTERNET
permission, arm64/armeabi-v7a/x86_64 libraries. Inspected compiled ARM64 artifacts:
the Supabase URL is present only in the opt-in APK, not the default Firebase APK.
APK compilation/signature verification is not a real-device/live-backend smoke test.

Non-blocking warnings: missing Cupertino font reference from Flutter SDK adaptive
text-field code (no direct `CupertinoIcons` usage in app Dart), and existing native
plugin deprecation/unchecked-operation notes on fresh compilation. A fresh AGP build
also emitted a Kotlin metadata diagnostic from its embedded lint compiler:
`com.android.tools.external.com-intellij:kotlin-compiler:31.9.1` reports
`2.1.0-for-lint`, distinct from the application's Kotlin plugin 2.3.20.
Both release variants succeeded; no metadata-check bypass or `--no-tree-shake-icons`
was used. Later incremental builds emitted only the non-blocking font warning.

```powershell
cd tools/supabase
npm.cmd ci --no-audit --no-fund
npm.cmd test
cd ../../functions
npm.cmd test
cd ..
flutter analyze
flutter test
```

Database tests execute the actual migration SQL/PLpgSQL, grants and RLS in an isolated
in-memory [PGlite PostgreSQL engine](https://pglite.dev/docs/); they do not mock reward
arithmetic. They cover integer rewards, exact/near tank thresholds, mission/stamp
idempotency, silver/gold/platinum/annual eligibility, UID/issuer isolation, forbidden
writes, duplicate debit, rejected claims, atomic failure and compensating reversal.
PGlite is single-connection: queued duplicate intents are NOT proof of multi-session
concurrency behavior. Docker/Supabase gateway and hosted Realtime are not exercised.

Before switching the default, smoke-test the reviewed hosted/staging deployment:

1. Two Firebase Google users sign in; their profiles/zero accounts bootstrap safely.
2. Each sees only their vehicles, refills, ledger, progress, passport and redemptions.
3. Cross-user HTTP reads/writes and forged reward/status/date fields are denied.
4. In staging only, two 15 L partner fixtures create 300 points/one stamp; replay
   produces no extra points/stamp. Verify INSERT/UPDATE delivery and fallback refresh.
5. Retry a lost redemption response with the same ID: exactly one debit/history row.
6. Use two real DB sessions for simultaneous refills/redemptions/reversals; validate
   account locking, unique indexes, nonnegative balances and complete rollback.
7. Verify privileged reversal and spent-points refusal, token refresh, UID switch,
   logout, network outage/recovery and Android release startup.
8. Leave production structural approval disabled; do not change Firebase defaults
   until the production evidence verifier and smoke checks pass.

## Remaining migration work

Hosted deployment/auth claims/Realtime validation are operator steps, not completed
live actions. Existing Firestore IDs are not UUIDs: prepare and audit durable mappings
for vehicles/stations/transactions/rewards/redemptions before a staged data import.
Preserve Firebase text UIDs, integer units, historical contribution/ledger records,
timestamps and totals; reconcile snapshots before cutover. Do not simply seed balances
or replay existing earned transactions. No automatic import/backfill is implemented.

Production QR/pump evidence, reward fulfilment, durable retry intents, annual-tier
rollover scheduling, operational audit/monitoring and true multi-session load tests
remain. Server tier materialization updates on processing/reversal and includes
`tier_year`; add a reviewed year-boundary job before production. Auth remains Firebase;
removing Firestore/Functions or migrating Supabase Auth is explicitly a later phase.

## Files added/changed for this phase

New: `config/supabase.example.json`, ignored `config/supabase.local.json`,
`lib/core/config/supabase_config.dart`, `lib/backend/repositories/supabase_repositories.dart`,
`supabase/config.toml`, three `supabase/migrations/*.sql`, `supabase/seed.sql`,
`tools/supabase/{package.json,package-lock.json,database.test.mjs}`,
`functions/scripts/prepare-supabase-claims.cjs`, `functions/test/bridge-claims.test.cjs`,
`test/supabase_backend_test.dart`, this document.

Updated: `.gitignore`, `pubspec.yaml`, `pubspec.lock`, `lib/main.dart`,
`lib/backend/backend_providers.dart`, `lib/backend/presentation_adapter.dart`,
`lib/features/fuel/fuel_providers.dart`, `lib/features/fuel/fuel_widgets.dart`,
`lib/features/wallet/wallet_page.dart`, `test/wallet_server_test.dart`,
`functions/package.json`, `android/settings.gradle.kts`,
`android/gradle/wrapper/gradle-wrapper.properties`.
Generated plugin state was refreshed by Flutter, never manually edited. No iOS/Web
implementation files or unrelated application features were changed in this phase.
