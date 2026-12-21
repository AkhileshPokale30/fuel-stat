# Vehicle save and account banner fix — 6 October 2026

The production Add Vehicle error was a schema mismatch: Android sent make, model and model_year, including null values for blank optional inputs, before those columns existed on hosted Supabase. A read-only REST probe returned `42703: column vehicles.make does not exist`. The account was already signed in; "SUPABASE ACCOUNT · VERIFICATION REQUIRED" referred to fuel transaction verification, not account verification.

## Applied fix

- Deployed the scoped `20261006005000_single_vehicle_metadata.sql` migration to the existing linked Fuel Stat project. The deployment preview contained only this migration. It adds nullable make/model/model_year, one vehicle per user, and owned metadata insert/update grants. Ownership RLS remains enabled. Existing account, vehicle and reward data is preserved.
- Reloaded the PostgREST schema. Follow-up queries confirmed all three columns, the unique constraint, metadata grants and recorded migration version.
- Split vehicle changes out of the still-pending `20261006010000_fuel_stat_policy_v2.sql`. Reward/payment policy was not deployed; no reward data was reinterpreted and development verification/payments remain disabled.
- Basic vehicle creation omits blank optional fields. Supplied metadata persists, and Edit can clear it.
- Repository errors now map duplicate ownership, missing columns, unauthorized session, missing profile and invalid fields to safe, useful messages displayed by the dialog.
- The real-account banner now reads "Fuel Points from verified fuel payments". Cached records use "Showing saved fuel transactions". The banner no longer names Supabase or suggests account verification is required.

The existing configured APK can save a vehicle after the hosted fix. The new APK also includes the UI/error-handling corrections. Install it over the existing app with the same applicationId and signing setup.

## Validation

84 Flutter tests and 43 PostgreSQL tests pass. Added regressions cover blank-field compatibility, supplied optional metadata and clearing it, safe duplicate/schema errors, the real-account banner, and the vehicle error dialog. Hosted schema/permissions were verified read-only. No connected phone was available for an interactive save under the user's live OAuth session; save behavior was exercised through authenticated repository contract tests. Analyzer reports no issues; the configured release APK build passed. Compiled APK checks confirm the client settings and corrected banner, with the old account-verification banner absent. Corrected artifact: `build/app/outputs/flutter-apk/fuel-stat-vehicle-fix-release.apk`.
