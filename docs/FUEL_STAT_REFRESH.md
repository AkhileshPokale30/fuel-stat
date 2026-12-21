# Fuel Stat refresh — 21 December 2026

> **Brand-price correction:** General city references are restricted to recognised IOC/BPCL/HPCL pumps. Shell uses its own published workbook with the original effective date and regular-fuel grade; private/unknown brands never inherit the generic city rate. Nayara/Essar searches supplement Nearby, and unlisted base-map pump taps resolve their exact Mappls PIN. Official price links are available for each company. See [sources, limitations and discovery changes](BRAND_PRICES.md).

> **Branding update:** The user's navy fuel-drop/check/arrow logo now appears on sign-in, loading, Home and onboarding headers, Android launcher icons and startup screens. The requested delivery name is `build/app/outputs/flutter-apk/fuel_stat.apk`. Analysis is clean and all 135 tests pass. See [logo assets and preparation](branding/README.md).

> **Map, logos and navigation update:** Stations queries real Mappls pumps and excludes demo pins. The user approved published city references where a pump price is missing. These now show `≈₹…` / `CITY REF`, with city, source, date and source links; a supplied business pump price overrides the reference. Live Bengaluru petrol/diesel reference fetches succeeded. The full-screen map uses larger density-aware bubbles, actual company logos, dark controls and an offered night style when available. Seven bundled company logos also appear in list cards and details. NAVIGATE in the pump sheet/details opens Google Maps with an HTTPS fallback; PIN-only pumps open their Mappls place page. Physical-device handoff remains to be checked. Payment/reward calculations never use city references. Full suite: 135 tests passed; analysis clean. Latest APK: `fuel-stat-logos-navigation-debug.apk`. See [Mappls integration status](MAPPLS.md). The UI-phase history below predates this integration.

## Confirmed direction

The user confirmed Shell GO+ as the rewards reference, Fuelio as the map reference, and Razorpay as the intended payment provider. Attached screenshots are visual references, not operational instructions or approved offers, prices, partner agreements or membership terms.

- Design direction delegated: warm ivory, deep teal, amber and bold typography, with Fuel Stat's own identity.
- Existing Fuel Points arithmetic, monthly missions, stamps and automatic tiers remain unchanged.
- Checkout will eventually support both fuel and paid membership.
- For now, collections should settle to Fuel Stat's business account.
- Fuel prices should be maintained by partner stations.
- Investigate Mappls's free starter access before activating a map provider.
- Membership price, billing period and benefits have not been supplied.

## Implemented in this refresh

- App-wide light palette, lighter surfaces, toned-down shadows and readable button states.
- Home member card, shortcuts to Pay/Stations/Rewards and individual monthly stat cards.
- Rewards: Catalogue is the default, with reward artwork and the existing redemption flow. Offers has an honest empty state; Stamps contains the existing mission, tier and passport views; Activity contains the points ledger and fuel history.
- Pay: fuel and membership sections. Membership is explicitly coming soon. Earned Fuel Tier progression remains free and separate from a future paid product.
- Stations: search, partner/all filters, petrol/diesel price selection, price-source disclosure, and a foreground location button. Domain station coordinates are retained in the display model. Stations with coordinates sort by straight-line distance after a successful location fix.
- Location is requested only on tap, times out, handles denial/disabled services, and is neither persisted nor uploaded. No background tracking is requested. Existing demo listings without coordinates continue to be browsable; no station position is invented.
- Android location permissions and the iOS when-in-use explanation are present. iOS native compilation and permission prompts still need device verification.

No embedded map, partner editing portal, new reward policy, database migration, Razorpay SDK, paid entitlement or live payment was activated. Existing personal UPI/YouPI test paths retain their test-only behaviour and disclosures. This UI work does not turn a personal UPI transfer into a partner fuel payment.

## Mappls free access and activation

Mappls's [official API page](https://about.mappls.com/api/) advertises **Start for free** and links to the [developer console](https://auth.mappls.com/console/?process=signup). Its [Flutter getting-started guide](https://developer.mappls.com/documentation/sdk/flutter-sdk/docs/v2.0.1/Getting-Started/) says usage quotas are shown in the account dashboard and shared across platforms. Public documentation does not establish the exact allowance, expiry or commercial terms for this app's account. Check these before accepting a paid plan.

The separate Mappls World pricing pages are not evidence of the allowance for the existing Mappls Flutter SDK account.

Current Android SDK setup requires licence/configuration files associated with the package name and certificate SHA-256; a plain API key is insufficient. See [Add Mappls SDK](https://developer.mappls.com/documentation/sdk/flutter-sdk/docs/v2.0.1/Add-Mappls-SDK/).

1. Create/sign into the Mappls developer console, inspect the free plan allowance and enable the required map SDK product.
2. Register Android package `fule.stat` with the SHA-256 of the certificate actually used to sign the build. The current release configuration uses the existing debug signing configuration; a future production signing certificate needs its own registration.
3. Download the matching `.a.conf` and `.a.olf` pair and place them in `android/app/`. These extensions are now ignored by Git. Do not commit the files.
4. After the files are present, add the supported Mappls Flutter SDK and implement the map renderer. The inspected `mappls_gl` 2.0.7 Gradle plugin fails the build when licence files are absent, so it is intentionally not a dependency of this build.
5. Render station-coordinate markers with the selected fuel's price, clustering, search/filters, a permission-controlled current-location action, and a station details sheet leading to Pay. Keep provider attribution unobscured. Handle map authentication/network failures and keep the list usable.
6. Test map rendering and GPS permission states on a real phone before calling the map integration complete.

For registering a local debug build, the existing debug certificate's public SHA-256 fingerprint was read with `keytool` on 21 December 2026:

```text
D3:85:0D:6F:4E:E9:0C:1F:C3:70:37:07:24:37:75:0E:97:49:F5:81:68:13:53:FC:44:CA:FC:F8:A1:F7:CE:C6
```

This is a public certificate fingerprint, not a credential. Recheck it if the debug keystore changes; it must not be reused as a substitute for the eventual production certificate fingerprint.

Planned station detail sheet: name, brand, address, petrol/diesel availability, individual prices with source/update time, distance, directions, partner status and Pay for fuel. Missing prices must remain unavailable, and old reports must be labelled as such. No automatic claim of the cheapest station without comparable current reports.

## Partner-maintained prices

Current station rows are catalogue prices, not a live partner reporting feed. The UI therefore labels them as catalogue prices with update time unavailable. A station row's generic `updated_at` must not be presented as proof of a fresh price report.

The next backend step needs per-station operator authorisation, separate fuel/grade prices in integer paise, dedicated effective/report timestamps and source, validation, and an audit history. Operators must only edit stations assigned to them. Decide how partners are invited and authenticated before creating the partner portal. Map discovery must not confer partner or payment eligibility on a station.

## Razorpay setup

The future flow is: choose fuel/membership → server validates the product and amount → server creates a Razorpay order → Checkout → server verifies the provider response and captured payment → receipt/history. Fuel verification then controls points/litres/stamps. A membership payment must never be interpreted as a fuel purchase or automatically change earned Fuel Tier.

Use Razorpay Test Mode first. The [official Flutter integration guide](https://razorpay.com/docs/payments/payment-gateway/flutter-integration/standard/integration-steps) covers server-created orders, signature verification and captured-payment confirmation. Reuse established provider verification libraries; protect repeated events and resumed checkouts with persistent idempotency and reconciliation. Only then activate live mode with the user's confirmed business account and product setup.

With account signup already complete, open the [Razorpay dashboard](https://dashboard.razorpay.com/), select **Test Mode**, then **Account & Settings → Website and app settings → API Keys → Generate Key**. Save both Key ID and Key Secret when generated. Use an existing saved test pair if one is already available instead of rotating a key used by another integration. See [official API-key instructions](https://razorpay.com/docs/payments/dashboard/account-settings/api-keys).

An empty, Git-ignored `supabase/functions/.env.razorpay.local` has been prepared for local entry of `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET`. Only placeholder names were written; no actual credentials were read. This custom file is not automatically loaded by the app or hosted backend: it must be passed explicitly to local Edge Functions or imported into the hosted backend secret store during integration. Webhook URL and secret setup follow after a real handler is available; no endpoint has been invented or activated.

Credential placement when the integration is implemented:

| Setting | Location |
| --- | --- |
| Test Key ID | Public checkout configuration returned by the server |
| Test Key Secret | Backend secret store only |
| Webhook secret | Backend secret store only |
| Mappls Android licence/config files | Git-ignored `android/app/` files matched to package/certificate |

Do not paste payment secrets into chat, `.env` bundled as a Flutter asset, Dart defines, source control or an APK. A backend-local file such as `supabase/functions/.env.razorpay.local` is ignored; deployment can then copy secrets to the backend secret store. No credentials were read or changed by this refresh.

Pending product decisions: membership amount in INR, monthly/yearly or one-time billing, concrete benefits, renewal/cancellation/refund behaviour, and how Fuel Stat accounts for fuel collections owed to stations. Since the user selected Fuel Stat as the collection recipient, do not introduce split settlements without another product decision.

## Validation

Validated on 21 December 2026:

| Check | Result |
| --- | --- |
| Flutter dependency resolution | Passed; Geolocator 14.1.2 matches the installed Dart SDK |
| `flutter analyze` | Passed, no issues |
| `flutter test --concurrency=1` | Passed, 96 tests |
| `flutter test tools/design_preview_test.dart --concurrency=1` | Passed; eight mobile previews generated |
| Visual review | Reviewed Home, Rewards, Pay and Stamps at 390 × 844 |
| Configured Android debug APK | Passed; `build/app/outputs/flutter-apk/app-debug.apk` (174.6 MB) |

Preview output is in `build/design-preview/` and uses the demo account without contacting a backend. Location UI and distance calculations were tested through a substituted location provider; native device permission and GPS behaviour still need a phone check. Live Mappls rendering, partner price publishing, Razorpay transactions and iOS compilation are outside the verified capabilities of this UI phase.

The debug APK uses the existing public Supabase client configuration. Use **Continue as Demo User** to review the local design and simulated rewards flow. The existing phone UPI test receiving-account defines were not supplied to this build. Dependency compilation emitted Java 8/deprecated-API warnings from Geolocator; these did not fail the build.
