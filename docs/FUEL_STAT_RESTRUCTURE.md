# Fuel Stat restructuring — 6 October 2026

> **Nayara and Shell correction:** Mappls searches now supplement the general category with Nayara/Essar names; unlisted base-map pump taps fetch exact-PIN details. Shell references come from Shell's published workbook, preserving its source date and regular fuel grades. Generic city rates are never assigned to private/unknown brands. See [official sources and limitations](BRAND_PRICES.md).

> **Logo update, 21 December 2026:** The supplied Fuel Stat logo replaces the placeholder branding in sign-in/loading and appears in app headers, the Android launcher and splash. Latest delivery: `build/app/outputs/flutter-apk/fuel_stat.apk`. Analysis is clean; all 135 tests pass. See [logo preparation](branding/README.md).

> **Price-pin, logo and navigation update:** The user approved clearly labelled city references for pumps without a station price. Runtime published-city prices now populate `≈₹…` pins and cards with source/date details; supplied pump prices take precedence. Density-aware labels fix the tiny pins reported on phones. Seven actual company logos appear in map pins, cards and details. Selecting a pump shows NAVIGATE, opening Google Maps with a web fallback, or its unique Mappls place page when only a PIN is available. Dark map controls and available night styles follow the supplied reference. These display references never become payment prices. Validation: clean analysis, 135 tests passed, live Bengaluru petrol/diesel reference fetches. Latest APK: `fuel-stat-logos-navigation-debug.apk`; physical Maps handoff remains to be checked. See [Mappls and price details](MAPPLS.md).

> **21 December 2026 update:** The visual refresh uses ivory, teal and amber, a rewards member card, a catalogue with Offers/Stamps/Activity sections, and fuel/membership payment sections. Existing reward rules remain unchanged. Stations now excludes demo pumps, defaults to All pumps, and searches Mappls online by location, city or map area with pagination. A native API probe returned 20 real pumps with coordinates and more pages. The map fills its viewport and offers a full-screen route. Credentials match `fule.stat`; interactive native map/GPS verification remains pending. See [Mappls status](MAPPLS.md). Partner price publishing and Razorpay checkout remain pending. See [the rollout guide](FUEL_STAT_REFRESH.md). The report below records the historical October phase.

## BRANDING

Fuel Stat is applied to the Flutter application title, Android display label, iOS/web display metadata, login, Home, onboarding, member fallback text, and account/auth loading and error screens. Internal `FuelPayApp`, widget/theme class names, Dart package `ev_stat`, Android namespace/applicationId `fule.stat`, OAuth callback scheme, and identifiers stay stable. No replacement of the application or auth cutover was introduced.

## NAVIGATION

Home → Stations → Pay → Fuel Points → Profile. Analytics is retained as an unlinked migration file. Stations default to partner pumps, with an optional all-pumps filter. Station details use PAY FOR FUEL and open the Pay tab with the station selected. Tab selection survives account-gate refreshes, including saving a vehicle.

## VEHICLE RULE

`vehicles_one_per_user UNIQUE(user_id)` enforces one ownership record, including concurrent creates. All existing vehicle ownership RLS remains. Flutter presents the current vehicle instead of an empty add form: Vehicle Profile, EDIT VEHICLE, REPLACE VEHICLE. Empty accounts show ADD VEHICLE. Edit is prefilled; Replace shows the current vehicle and saves replacement details into the same ownership record, preserving historical fuel/payment foreign keys. Make/model are optional; model_year is stored and preserved on edits. No vehicle is automatically created for a real account.

## PAYMENT FLOW

PaymentRequest → PaymentService → PaymentResult → pending FuelTransaction → trusted verification → immutable ledger credit + account/monthly progress/passport updates. UI states: ready, processing, paymentSucceeded, verifyingFuelTransaction, verified, failed, rejected. Payment success alone does not award points or litres. Retry after a confirmed payment reuses its transaction/payment IDs and submits only the fuel claim. No vehicle blocks Pay, and the add dialog returns to the same Pay screen. The single vehicle and its fuel type are selected automatically.

`DemoPaymentService` is selected only for Demo. `PendingPaymentService` is unavailable in production and returns failure if invoked; no production success or history is fabricated. Server-confirmed transaction feeds drive the verified/rejected status. Cached/queued events cannot confirm a payment's fuel verification.

## POINTS POLICY

Money stays in integer paise. Backend arithmetic floors the base points first, then the multiplier:

```text
basePoints = amountPaise / 1000 (integer floor)
finalPoints = basePoints × multiplierBasisPoints / 10000 (integer floor)
```

| Tier | Fuel Stamps | Basis points | Multiplier | ₹1,000 verified spend |
| --- | --- | ---: | ---: | ---: |
| Bronze | 0–2 | 10000 | 1.00x | 100 |
| Silver | 3–5 | 11000 | 1.10x | 110 |
| Gold | 6–11 | 12500 | 1.25x | 125 |
| Platinum | 12 | 15000 | 1.50x | 150 |

Flutter's shared RewardPolicy supplies estimates only. PostgreSQL and retained Firebase Functions supply trusted calculations. Tier is taken from the current program year's passport before the transaction awards a new stamp. The earned contribution records its multiplier, so a later reversal removes the original credit even after tier changes. Tier upgrades are automatic; Fuel Points/Profile show VIEW UPGRADE PATH with the next threshold and benefits. No paid upgrade was added.

## MISSION POLICY

Exactly four objectives, derived from verified partner fuel records:

1. First verified partner payment (`verified_partner_refills >= 1`).
2. Second verified partner payment (`verified_partner_refills >= 2`).
3. ₹3,000 verified monthly fuel spend (`fuel_spend_paise >= 300000`).
4. 30 L verified monthly fuel quantity (`fuel_quantity_ml >= 30000`).

`verified_refill_completed` is retained as a legacy diagnostic, never a fifth mission objective. `spend_target_completed` is explicit; the client cannot set completion flags.

## FUEL STAMP LINK

All four objectives → monthly mission complete → one stamp for that month → passport/tier refresh. User/year/month primary keys, unique month membership, per-user account locking, transaction status deduplication and unique reward ledger credits prevent duplicate awards. A trusted reversal recalculates the month and removes its stamp if it no longer qualifies. The UI clearly names the monthly mission and unlocked Fuel Stamp; it no longer invents an automatic mission voucher.

## HOME / TANK METER

Tank Meter remains the main visualization and counts verified litres only. Home now contains compact monthly spend, litres, verified refills, ledger-based points earned and savings. Real savings count fulfilled fuel rewards only; pending requests and estimated points value count as no savings. Missing historical reward values display unavailable. Fuel Points uses the real reward ledger for earning, redemption, mission bonus, reversal and adjustment history. Demo ledger includes seeded credits and an explicit opening adjustment.

## DATABASE MIGRATIONS

Migrations: vehicle-only `supabase/migrations/20261006005000_single_vehicle_metadata.sql` and reward/payment policy `supabase/migrations/20261006010000_fuel_stat_policy_v2.sql`.

- Unique vehicle per user; optional make, model, model_year, with bounded metadata and column grants.
- Monthly progress spend objective and policy version 2.
- Separate payments table with provider/reference, integer amount, lifecycle status and timestamps. Ownership RLS permits users to read their payments; trusted services alone can create/update them. No payment credentials are stored.
- Nullable fuel_transactions.payment_id, composite payment-owner foreign key and a unique transaction per payment.
- Linked fuel claims require a succeeded payment matching user, vehicle, station and amount. Trusted processing repeats the payment validation.
- Integer tier multiplier calculation, v2 reward provenance and matching reversal logic.
- Ledger support for missionBonus and adjustment, retaining older ledger types.
- Payments added to the insert/update Realtime publication.

**Vehicle-only migration deployed to fix Add Vehicle; the full reward/payment policy remains prepared and locally tested, not deployed.** See [vehicle save fix](VEHICLE_SAVE_FIX.md). The full policy migration supports an empty reward program and zero-balance profiles with at most one vehicle. It deliberately aborts before schema writes when it finds duplicate vehicles, accrued reward balances, legacy progress/passports/ledger or verified/reversed fuel records. It does not delete records or silently reinterpret old mission data.

For a populated program: pause trusted processing, take an operator backup, audit and resolve vehicle ownership without deleting referenced history, and create a reviewed migration that preserves original credited amounts and reversals while explicitly rebuilding/versioning monthly progress from verified contributions. Decide treatment of already-issued stamps and tiers as a product/data migration. Do not bypass the guard with deletion or automatically replay old rewards under the new multiplier. Retained Firebase processing likewise rejects unversioned legacy progress/passports pending an audited migration.

## FILES CHANGED

Branding: `lib/main.dart`, `ios/Runner/Info.plist`, `web/{index.html,manifest.json}`, `android/app/src/main/AndroidManifest.xml`, `lib/features/auth/login_page.dart`, `lib/features/auth/auth_gate.dart`, `lib/backend/backend_gate.dart`, `lib/features/onboarding/walkthrough_page.dart`.

Flow/UI: `lib/core/config/router.dart`, `lib/features/navigation/app_shell.dart`, `lib/features/dashboard/dashboard_page.dart`, `lib/features/profile/profile_page.dart`, `lib/features/stations/station_detail_page.dart`, `lib/features/stations/stations_page.dart`, `lib/features/wallet/wallet_page.dart`, `lib/features/rewards/fuel_passport.dart`, `lib/features/rewards/tank_meter.dart`, `lib/features/rewards/upgrade_tier.dart`, `lib/features/payments/{pay_page,payment_controller,payment_service}.dart`, `lib/backend/vehicle_editor.dart`, `lib/core/widgets/gamification.dart`, `lib/core/providers/app_backend_provider.dart` (retired Diamond label).

Domain/repositories: `lib/backend/domain/{models,reward_policy}.dart`, `lib/backend/{presentation_adapter,monthly_stats}.dart`, `lib/backend/repositories/{repositories,supabase_repositories}.dart`, `lib/features/fuel/{demo_fuel_repository,fuel_models,fuel_providers,demo_refill_sheet}.dart`, `lib/features/rewards/reward_models.dart`.

Trusted processing: the new SQL migration; `functions/src/rewards/policy.ts`, `functions/src/shared/aggregate.ts`, `functions/src/fuel/{processor,reversal,verification}.ts`.

Tests: `test/{backend_domain_test,backend_models_test,demo_flow_scenario,fuel_repository_test,fuel_stat_policy_test,payment_flow_test,monthly_stats_test,supabase_backend_test,walkthrough_test,widget_test}.dart`, `tools/supabase/database.test.mjs`, `functions/test/{policy.test,emulator.test}.cjs`.

Documentation: this report, README and the demo guide; current backend guides link to this policy. Existing uncommitted work was preserved; the Git status also contains earlier work outside this phase. No commit was performed. Only the scoped vehicle migration was subsequently deployed to fix Add Vehicle.

## TEST RESULTS

Validated on 6 October 2026:

| Check | Result |
| --- | --- |
| flutter pub get | Passed |
| flutter analyze | Passed, no issues |
| flutter test | Passed, 79 tests |
| flutter build apk --release | Passed, 52.1 MB APK |
| tools/supabase npm.cmd test | Passed, 43 PostgreSQL tests |
| functions npm.cmd test | Passed, 13 policy/claim tests |
| functions npm.cmd run test:emulator | Passed, 35 Firestore tests |
| Pay layout smoke render at 390 x 844 | Passed, no layout exceptions |

APK: `build/app/outputs/flutter-apk/app-release.apk`. Release builds must include `--dart-define-from-file=config/supabase.local.json`; the corrected configuration and release guard are documented in [SUPABASE_AUTH.md](SUPABASE_AUTH.md). The original restructuring build omitted these client settings and was replaced after the sign-in configuration error was reported.

PostgreSQL testing uses actual SQL/PLpgSQL/RLS in isolated PGlite; it does not test Supabase gateways, Realtime delivery or multi-connection races. Firebase tests use a local emulator. Flutter widget tests cover the full demo and account/navigation boundaries; they do not prove live Google OAuth or a real payment provider.

## DEMO MODE

Debug builds expose Continue as Demo User. Demo starts with one Hyundai Creta, Gold, 2,450 points, seven stamps, 18.4 verified litres, ₹1,930 verified spend and 241 earned points. Only the two partner seed records are verified; other seed entries have no credit. The initial mission is 2/4. Fixed calendar: October 2026; memory-only data resets on logout/restart/reset.

At IndianOil, PAY ₹1,000 → 9.542 L internally (9.54 L displayed), +125 points → 2,575 balance, 27.942 L and ₹2,930 spend. Redeeming the ₹50 cashback demonstration uses 500 points → 2,075. PAY ₹500 → 4.771 L, +62 points → 2,137 balance, 32.713 L and ₹3,430 spend; all four objectives complete and the passport becomes 8/12. Reprocessing does not duplicate credit or stamp. Historical ₹136 demo savings remain explicitly labelled demo. No money, voucher or fuel is issued.

## PRODUCTION PAYMENT TODO

Implement a production PaymentService and authenticated server initiation; validate signed provider webhooks and settled amounts; persist provider events/idempotency and durable recovery of payment/submission intents; implement trusted fuel/receipt verification; wire reconciliation/refunds and reward fulfilment. Production payment and production evidence verification remain intentionally unavailable. No gateway SDK or credentials were added. Release signing still uses the repository's existing debug signing setup. Stop at this restructuring phase.
