> Fuel Stat policy v2 (6 October 2026): see [restructuring report](FUEL_STAT_RESTRUCTURE.md) for the current points multipliers, four missions, single vehicle and payment schema. Old policy descriptions below are historical. The new migration is prepared locally and has not been deployed.

# Current Android backend: Supabase Auth + Google OAuth

## Restoration diagnosis — 22 December 2026

After the user signed in to the dashboard, the existing **fuel-stat** project
(`grapqkyuuphipnrzbrck`) visibly showed **Restoration in progress**. Supabase says
the project remains offline while restoration runs. The dashboard project ID
matches the app's local client configuration and Android callback configuration.
Both local DNS and an explicit Cloudflare `1.1.1.1` lookup returned name-not-found
for the project hostname; Google's hostname resolved through Cloudflare.

Restoration was already running when inspected and completed during monitoring.
The dashboard now reports **Healthy**. Read-only checks verified:

- `/auth/v1/health` returns HTTP 200.
- Public Auth settings report Google enabled.
- `/auth/v1/authorize?provider=google` returns HTTP 302 to `accounts.google.com`.
- Google's callback is the existing project URL ending in `/auth/v1/callback`.
- The Google authorization request reaches an HTTP 200 sign-in page, with no
  detected `redirect_uri_mismatch`, `invalid_client`, `deleted_client` or
  `org_internal` error.
- Dashboard URL Configuration retains the exact `fule.stat://auth-callback`
  redirect, matching the Android intent filter and Flutter configuration.

The agent did not recreate the project, change credentials or modify any auth
settings. This recovery required no app code change or new APK. The user should
reopen the existing configured app and retry Continue with Google. Successful
interactive phone sign-in/account loading still needs that manual check.

## Sign-in diagnosis — 21 December 2026

The user reports that browser sign-in opens a page that cannot be reached.
Read-only checks found:

- The 21 December debug APK contains both the configured Supabase URL and its matching publishable key. This is not the earlier missing-build-configuration problem.
- `grapqkyuuphipnrzbrck.supabase.co` fails resolution through both the system resolver and an explicit Cloudflare `1.1.1.1` lookup; the latter returns **DNS name does not exist**.
- `accounts.google.com` resolves successfully through both resolvers.
- The request to the public Supabase Auth settings endpoint fails before HTTP because the project hostname cannot be resolved. Google-provider settings could not be reverified while the hostname is unavailable.
- No Android device is connected for inspecting the phone's browser state or logs.

Next check the existing project's status in the [Supabase dashboard](https://supabase.com/dashboard/project/grapqkyuuphipnrzbrck). If it is paused, resume that same project and wait for it to become available, then retry sign-in. A new APK is not needed if the URL and client key stay the same. If it is active, compare its current Project URL against the configured hostname; if the exact active hostname still does not resolve, investigate Supabase DNS provisioning/support. A paused/deleted project or incorrect hostname are possible causes; the dashboard state has not yet been inspected. Do not recreate the project, reset users, change keys or alter OAuth redirects based on DNS failure alone.

Sources: [Supabase NXDOMAIN troubleshooting](https://supabase.com/kb/troubleshooting/nxdomain-error-connecting-to-a-supabase-project), [resuming a paused project](https://supabase.com/docs/guides/platform/free-project-pausing).

On 2026-10-05 the user requested removal of Firebase dependencies, retaining
Google login. The Flutter Android app now uses Supabase for authentication,
profiles, vehicle/fuel records, reward accounts, ledger and passport data.
Historical Firebase server files and cloud data are not deleted or migrated.
No existing balances are reset or reinterpreted. No iOS/Web implementation work.

## Google login

The existing Continue with Google button opens browser OAuth through Supabase.
There is no Firebase Auth session or native google_sign_in package. This route
does not require an Android Google OAuth package/SHA-1 client registration.
Google still requires a correctly configured WEB OAuth client.

- Supabase project: `grapqkyuuphipnrzbrck`.
- Enable Google under Authentication / Sign In / Providers / Supabase Auth,
  not the Third-Party Firebase integration.
- Store the Google web OAuth client ID and secret in that provider configuration.
  The secret belongs ONLY on Supabase's server, never in Flutter/.env/build defines.
- On that SAME web OAuth client, authorize this redirect URI:
  `https://grapqkyuuphipnrzbrck.supabase.co/auth/v1/callback`.
- Supabase URL Configuration / Redirect URLs must allow
  `fule.stat://auth-callback`.
- The currently configured Google OAuth client is
  `1005678839353-medcpkud4hkchouri4dvhpeeanu3g3co.apps.googleusercontent.com`.
  This differs from the previous Firebase-managed Google web client. A Google
  Cloud client does not need Firebase; ensure changes are made to this exact one.

The Flutter SDK owns PKCE verifier storage, callback exchange, session persistence
and refresh. The Android manifest registers exactly the callback scheme/host.
Flutter's default deep-link router is disabled so app_links/Supabase handles auth
callbacks instead of GoRouter interpreting them as app routes. Only a code/error
on the exact callback URI is handled; implicit token-fragment links are rejected.
The SDK's PKCE verifier is required to exchange a valid code. Browser launch is
not considered authentication success. Authentication state changes unlock the
existing account gate only after a Supabase session exists.

Never send passwords, OAuth client secrets, refresh/access tokens, Firebase Admin
private keys or Supabase service-role/secret keys to chat or package them in APKs.

## Identity and database migration

`20261005020000_supabase_auth.sql` was approved and deployed to the hosted project.
It locks the account tables and refuses cutover if account/financial data exists
or the prior auth configuration is unexpected. Original deployed migrations stay
unchanged. No seeded stations/rewards or fake balances were pushed to production.

Native auth requires the configured Supabase JWT issuer, authenticated audience/
role, a non-anonymous identity and a matching record in `auth.users`. Ownership
columns remain TEXT but now contain Supabase UUID user IDs. The current-user
helper replaces and removes both old Firebase identity helper functions. Existing
ownership, catalogue, column grants and financial rules remain enforced by RLS.
Firebase JWTs no longer authorize these tables or RPCs, even if an old Third-Party
Firebase dashboard entry still exists. That dashboard entry is unused, not an app
dependency. It can be reviewed/removed separately without deleting Firebase data.

Supabase sessions scoped to one user reject requests before and after a user
switch. Token refresh uses the root native Auth SDK. Realtime channel auth follows
native session refresh. Wallet request IDs survive same-user refreshes and remain
UID-bound. No client can modify balances/ledger/stamps or verify its own refill.
Trusted verifier authorization now reads server-managed `app_metadata.fuelVerifier`;
user_metadata and old top-level Firebase claims cannot self-grant privileges.

Development verification remains FALSE. New Google users get a zero reward
account; Firebase balances or existing Firebase account UIDs are not automatically
transferred. Production reward fulfilment and real purchase verification are
unchanged and still require trusted operational processing.

## Android build

`BACKEND_MODE=supabase` is the default; `demo` is explicitly selectable. Unknown
values including the retired `firebase` mode fail instead of silently substituting
demo data. The visible demo-entry button remains debug-only.

The ignored `config/supabase.local.json` holds only client-safe Supabase URL and
publishable key. Do not put credentials or Google secrets there.

```powershell
flutter clean
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define-from-file=config/supabase.local.json
```

Output: `build/app/outputs/flutter-apk/app-release.apk`. Install this new build,
not one of the earlier Firebase-bridge APKs. Existing release signing uses the
debug keystore: suitable for the demo, not a Play production release. Kotlin
2.3.20, AGP 8.9.1 and Gradle 8.11.1 are unchanged. No dependencies upgraded;
Firebase/Firestore/Functions/native Google Sign-In Flutter packages were removed.
Their old Android google-services.json is no longer read by Gradle; it remains
locally as historical public configuration, not an active client configuration.

### Missing configuration fix, 2026-10-06

The Fuel Stat restructuring APK was mistakenly built without the `--dart-define-from-file` argument. That APK contained neither the Supabase URL nor publishable key, so sign-in stayed disabled with "Waiting for Supabase configuration". The existing local client configuration is valid, and the project's public Auth settings respond successfully with Google enabled.

Build the corrected APK with the command above, or on Windows:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_android_release.ps1
```

The helper validates the ignored client-only config, locates Flutter, and passes the file into the release build. Android's `preReleaseBuild` now rejects missing/invalid client definitions even when Flutter is invoked directly. The GitHub APK/AAB workflow uses repository variables `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` to supply the same settings. Service-role/secret keys are rejected; no server credentials or auth/database policy changes are required for this fix. Debug demo/widget tests remain usable without hosted configuration.

Corrected artifact: `build/app/outputs/flutter-apk/fuel-stat-configured-release.apk` (54,655,187 bytes). SHA-256: `10770aefb13ea6dbc93d57abd326ed4814331540f570a5713a542de22029f90c`. Its compiled Android library was checked for both expected client settings, and packaged identity remains `fule.stat` / Fuel Stat. Release build, analyzer and all 79 Flutter tests passed. Missing config, secret keys and extra config fields were rejected by the build helper; direct Gradle validation also rejected missing definitions. No connected Android device was available for an interactive Google sign-in test. Install the corrected APK over the existing build and reopen the app.

## Verification

- Native Auth/RLS/trusted reward engine: 32 local PostgreSQL/PGlite tests pass.
- Flutter analyzer and widget/HTTP contract tests cover route/session gates,
  owned writes, changed-user token rejection, safe errors and wallet retry IDs.
- Hosted setting is native Supabase Auth; old Firebase identity helpers removed.
- Supabase reports Google enabled and accepts the Android callback allowlist.
- Authorization redirects to Google with the Supabase callback. A read-only
  unauthenticated Google request reaches its sign-in page, not an OAuth error page.
- Manual Google account selection/consent is required on the Pixel 9a emulator.
  The agent must not enter user credentials or bypass the consent step.

These checks are not proof that interactive Google sign-in/account loading has
completed. Confirm the home screen loads, then check sign-out/sign-in and app
restart. Do not change RLS, manufacture tokens or enable development verification
to bypass a failed interactive test.

## First-time walkthrough and current release, 2026-10-05

After Google sign-in and successful account loading, users without the Boolean
`fuelpay_walkthrough_completed: true` in their Supabase user metadata see a
four-step walkthrough before Home. Next/Back navigate; Skip or Get started saves
completion to the signed-in account. Returning users bypass it across devices.
Closing midway does not mark completion; a failed save stays on the tour with a
safe retry message. Local demo mode bypasses it. Accounts created before this
feature with no completion flag also see it once.

The tour covers vehicles/stations, pending refill verification, Fuel Points and
the Fuel Passport. It does not change balances or reward rules. The completion
flag is a non-security preference, not an authorization claim. No SQL migration,
new dependency, Firebase dependency or iOS/Web work is required.

- Flutter analyzer: no issues. Complete Flutter suite: 65 PASS, including 10 new
  walkthrough tests (navigation, account switching, completion, Skip, failed-save
  retry, metadata mapping and small-screen/large-text layout).
- Release APK build: PASS, 177.0 seconds, 54,787,171 bytes (~52.2 MiB).
- APK: `D:\EV\EV-Stat\build\app\outputs\flutter-apk\app-release.apk`.
- SHA-256: `D6BEC80E3E1BBB114E6FA5BBC0998F918255A69187826D398EBDDE5856F6E751`.
- Signature verified with unchanged demo signing. Installed with data preserved
  and launched on Pixel_9a / emulator-5554; login screen visually inspected.
- Live Google login and walkthrough completion remain unverified: the emulator
  is signed out and needs the user's Google account selection/consent.
- Existing non-blocking Cupertino font warning remains; no icon bypass flags.
- Source/documentation files changed for this feature:
  `lib/features/auth/auth_repository.dart`, `lib/features/auth/auth_gate.dart`,
  `lib/features/onboarding/walkthrough_gate.dart`,
  `lib/features/onboarding/walkthrough_page.dart`, `test/walkthrough_test.dart`,
  and `docs/SUPABASE_AUTH.md`.

## Initial native Auth release handoff, 2026-10-05 (before walkthrough)

- Clean release build: PASS, 165.7 seconds, 54,754,403 bytes (~52.2 MiB).
- APK: `D:\EV\EV-Stat\build\app\outputs\flutter-apk\app-release.apk`.
- SHA-256: `6D56755E3776E0420F97589051D02281F61CF02A22E914D47238C330B59B324A`.
- APK signature verified; package `fule.stat`, target API 36, INTERNET permission,
  ARM64/ARMv7/x86_64 native libraries. Existing demo debug signing retained.
- Final analyzer: no issues. Final complete Flutter suite: 55 PASS. PostgreSQL
  SQL/RLS suite: 32 PASS. No project dependency upgrades.
- Pixel_9a / emulator-5554: installation PASS; app process running; login screen
  visually inspected from Android screenshot; no unhandled Flutter/fatal Android
  startup exception. Android resolves the callback to `fule.stat/.MainActivity`.
- Packaged DEX scan: no Firebase SDK class descriptors. Flutter plugin registrant
  contains only current plugins, not integration_test/Firebase/native Google login.
  Packaged .env has no legacy Firebase/Google-sign-in entries; no Admin-key files.
- Interactive Google account selection/consent and home/account load remain
  UNVERIFIED pending the user's action. Windows computer-use native connection
  was unavailable; Android SDK device commands handled installation/inspection.
- Relevant warning: existing non-blocking Cupertino font reference during icon
  tree-shaking. No direct CupertinoIcons use, no icon bypass flag, no Firebase Auth
  Kotlin metadata failure in this clean Firebase-free release.
- Kotlin before/after this cutover: 2.3.20 / 2.3.20. AGP/Gradle unchanged.
- integration_test remains temporarily absent; normal flutter_test tests retained.

## Files changed for this cutover

Source/config/documentation changes only; this is not the full pre-existing dirty
worktree. Build/generated files, regenerated plugin registrants and emulator smoke
artifacts are not manually edited source files. `flutter clean` removed previous
generated builds; the APK above is the replacement artifact.

- `.env`
- `.env.example`
- `pubspec.yaml`
- `pubspec.lock`
- `android/app/build.gradle.kts`
- `android/settings.gradle.kts`
- `android/app/src/main/AndroidManifest.xml`
- `lib/main.dart`
- `lib/core/config/environment.dart`
- `lib/core/config/supabase_config.dart`
- `lib/core/config/router.dart` (auth-neutral comment)
- `lib/core/config/constants.dart` (unused FCM constants removed)
- `lib/core/config/firebase_bootstrap.dart` (removed obsolete Flutter bootstrap)
- `lib/features/auth/auth_repository.dart`
- `lib/features/auth/auth_providers.dart`
- `lib/features/auth/auth_gate.dart`
- `lib/features/auth/login_page.dart` (integration/setup copy only; layout retained)
- `lib/backend/backend_providers.dart`
- `lib/backend/repositories/supabase_repositories.dart`
- `lib/backend/repositories/redemption_support.dart` (shared types/ID helper extracted)
- `lib/backend/repositories/firebase_redemption_service.dart` (obsolete adapter removed)
- `lib/backend/repositories/firestore_repositories.dart` (obsolete adapter removed)
- `lib/backend/presentation_adapter.dart` (unused legacy type alias removed)
- `lib/backend/domain/reward_policy.dart` (auth-neutral comment)
- `lib/features/fuel/demo_fuel_repository.dart` (auth-neutral comment)
- `lib/features/profile/profile_page.dart` (backend label only)
- `lib/features/wallet/wallet_page.dart` (shared helper import only)
- `test/auth_navigation_test.dart`
- `test/backend_presentation_test.dart`
- `test/supabase_backend_test.dart`
- `test/wallet_server_test.dart`
- `test/widget_test.dart`
- `test/redemption_support_test.dart` (replaces `test/firebase_redemption_service_test.dart`;
  obsolete callable-only tests retired, Supabase RPC guards/errors still tested)
- `supabase/config.toml`
- `supabase/migrations/20261005020000_supabase_auth.sql` (new)
- `tools/supabase/database.test.mjs`
- `docs/SUPABASE.md` (historical-note warning added; old notes retained)
- `docs/SUPABASE_AUTH.md` (new current guide and release handoff)

The removed adapters/bootstrap were obsolete source files, not user records.
No cloud projects/users, Firebase server files, live balances or catalogue rows
were deleted. Reintroducing a Firebase app variant would require restoring those
adapters/dependencies from an earlier source snapshot; it is not enabled by this APK.

References: [Google OAuth](https://supabase.com/docs/guides/auth/social-login/auth-google),
[Flutter OAuth](https://supabase.com/docs/reference/dart/auth-signinwithoauth),
[mobile deep linking](https://supabase.com/docs/guides/auth/native-mobile-deep-linking).
