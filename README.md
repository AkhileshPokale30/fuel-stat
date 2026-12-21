# Fuel Stat

Flutter Android fuel rewards app with Riverpod, GoRouter, repository/domain boundaries, Supabase Auth and PostgreSQL, plus an isolated offline demo.

Navigation: **Home, Stations, Pay, Fuel Points, Profile**. Verified partner fuel transactions drive the Tank Meter, Fuel Points, four monthly mission objectives and one monthly Fuel Stamp. A single current vehicle is required before payment.

Read the [restructuring report](docs/FUEL_STAT_RESTRUCTURE.md) for the points/tier policy, safe schema transition, changed files, validation and production payment TODO. Follow [Supabase Auth setup](docs/SUPABASE_AUTH.md) for the current authentication configuration. Older Firebase/phase documents are retained as historical references.

## Run and validate

On the current Windows machine Flutter is installed at `D:\EV\flutter`:

```powershell
$env:Path = 'D:\EV\flutter\bin;' + $env:Path
Copy-Item .env.example .env
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define-from-file=config/supabase.local.json
```

Debug builds offer **Continue as Demo User**. See [demo walkthrough](docs/DEMO.md). The Pay tab supports [phone UPI tests and optional local YouPI checkout](docs/YOUPI_TEST_PAYMENTS.md). The phone test APK opens a UPI app directly with a ₹1 default, with an in-app QR fallback; no PC or USB is required. Direct UPI outcomes remain unverified. The optional YouPI gateway uses signed webhook confirmation. Personal-account tests award no fuel or rewards. Production fuel settlement and evidence verification remain pending.

Release builds require the ignored `config/supabase.local.json` containing the project HTTPS URL and client-safe publishable key. On Windows, `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_android_release.ps1` validates this file and supplies it to Flutter. Android release builds fail early when these settings are absent. GitHub releases require repository variables `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`; no secret/service-role key belongs in an app build.

Local `.env`, Firebase client configuration, payment backend environments and
Mappls licence files are excluded from Git. Copy the environment example only
when setting up a new checkout; keep an existing local `.env` intact. For native
maps, follow [Mappls setup](docs/MAPPLS.md) and supply a licence matching your
package and signing certificate. The latest changes are documented in
[brand prices and Nayara discovery](docs/BRAND_PRICES.md).

```powershell
# Local SQL/PLpgSQL/RLS regression tests (PGlite)
cd tools/supabase
npm.cmd test
# Retained Firebase trusted-policy tests
cd ../../functions
npm.cmd test
npm.cmd run test:emulator
```

## Architecture

- `lib/core`: config, routing, theme and shared widgets.
- `lib/features`: Home, Stations, payments, Fuel Points, Profile, passport and onboarding.
- `lib/backend/domain`: persistent integer-unit models and shared estimate policy.
- `lib/backend/repositories`: authenticated Supabase repository interfaces and implementations.
- `supabase/migrations`: RLS schema and trusted transactional processing.
- `functions`: retained Firebase trusted processing and local emulator tests.
- `test`: domain, repository, auth, payment and end-to-end demo tests.

The package name `ev_stat` and Android applicationId `fule.stat` remain stable. The vehicle-only migration `20261006005000_single_vehicle_metadata.sql` was deployed to fix Add Vehicle. Reward/payment policy `20261006010000_fuel_stat_policy_v2.sql` remains prepared and locally tested, not deployed. See [vehicle save fix](docs/VEHICLE_SAVE_FIX.md). Existing accrued reward data or duplicate vehicles require an audited migration; the migration never deletes or silently recalculates them.
