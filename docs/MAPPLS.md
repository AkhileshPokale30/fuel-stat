# Mappls Android integration

## Current status — 21 December 2026

Brand-specific pricing and missing-Nayara handling now supersede the earlier
all-brand city fallback described below. See [brand sources and discovery](BRAND_PRICES.md):
Shell's published city workbook is separate; general city references are limited
to recognised IOC/BPCL/HPCL pumps. Nayara/Essar supplement searches and exact-PIN
base-map tap resolution are implemented without inventing outlet prices.

The incorrect Android registration was replaced with user approval by **Fuel Stat Android**, package `fule.stat`, using the APK's verified signing SHA-256. **Mappls Nearby returned 20 real pumps with coordinates and further pages. City-reference prices are now connected to public Hindustan Times city-price data**, following the user's explicit choice to show clearly labelled city references when a pump-specific price is missing. A live check returned Bengaluru petrol ₹110.93/L and diesel ₹98.80/L, both dated 21 December 2026. Amounts are fetched at runtime, not embedded as defaults. Stations excludes demo pumps. The map fills the viewport, offers full-screen mode, uses dark controls and selects a night style only when the installed SDK offers one. Interactive native map/GPS/night-style validation remains pending; API and layout/price logic have been checked. No Razorpay changes were made.

The user supplied matching `.a.conf` / `.a.olf` files named `app1797856945440i2090573225`. Both were copied byte-for-byte into `android/app/` and verified against the originals. Source and generated licence/config files are Git-ignored. Their protected contents were not modified or decrypted.

An Android APK built successfully and was installed in a temporary, read-only Pixel 9a emulator. The native SDK terminated during licence validation with:

```text
IllegalStateException: You are using Invalid Configuration. Please check your Package Name / App Fingerprint & download it from the dev console again
```

The originally supplied Mappls registration did not match the app:

| Item | Mappls registration | Built Android APK |
| --- | --- | --- |
| Package | `fuel.stat` | `fule.stat` |
| SHA-256 | Matches the existing local debug certificate | Same certificate, verified from the APK |

Mappls disables editing the package field on that registration. With the user's explicit approval, the incorrect `fuel.stat` registration was deactivated. This restored Android in the new-app form. A replacement named **Fuel Stat Android** was created for `fule.stat` and the existing local debug SHA-256. No paid plan was selected and no payment was submitted. Do not rename the application ID, modify the licence, disable SDK validation or reset existing app/account data to get past licence errors.

The replacement archive is `app1797859186575i1453551640.zip`; its matching `.a.conf` / `.a.olf` files were copied byte-for-byte to `android/app/` and verified by hash. The rejected pair was preserved under the Git-ignored `build/mappls-smoke/rejected-license/` directory, outside the plugin's licence search path. Only the corrected pair remains in `android/app/`.

The map uses an explicit `MAPPLS_ENABLED` build flag, default false. Builds without it present a list fallback without starting the native SDK. The SDK throws on a native worker before Dart can catch an invalid-licence error, so a Dart error handler alone cannot prevent that crash. The corrected licence/package/signing combination passed this check; the delivered debug APK enables the map. Other signing environments still need their own matching credentials.

## Implemented behaviour

- Stations opens with Map/List controls, All pumps selected, name/address filtering, city/locality/PIN-code search, and foreground location search. `TRNPMP` Nearby queries request 20 places per page within 10 km. Load more pumps requests the next page and deduplicates place IDs; moving the map and tapping Search this area queries a different centre. This is area-based discovery, not a promise to download every Indian pump in one request.
- The map uses Mappls's Android renderer with provider attribution visible above the floating navigation bar. iOS and web licences were not supplied; those platforms retain the list fallback.
- Readable price bubbles use the phone's pixel density, the bundled Inter font and actual company logos. IndianOil, Bharat Petroleum, Hindustan Petroleum, Shell, Nayara, Reliance and Jio-bp logos are bundled for offline display in pins, list cards and details; unknown or ambiguous names retain a pump icon. Asset provenance is recorded in [logo sources](../assets/brands/SOURCES.md). Company identity never grants Fuel Stat partnership. The former fixed 2× raster plus 0.5 native scale was removed because it made labels tiny on dense phone displays. A city reference is explicitly marked `≈₹…` and `CITY REF`; cards/details include source, date, city and a source link. Actual catalogue pump prices take priority and omit the approximation marker. Unknown prices remain unavailable, never ₹0. Native GeoJSON clusters and official SDK PIN annotations remain supported.
- A pin opens a station sheet with both fuel prices, address, distance when shared, source disclosure, station details and the existing Pay flow for eligible catalogue partners. Tapping a loaded pump's Mappls base-map POI also opens its sheet.
- NAVIGATE appears in the station sheet and details for partner and non-partner pumps. With coordinates it opens Google Maps driving navigation on Android, falling back to a universal HTTPS directions URL if the app is unavailable. PIN-only stations open their unique Mappls place page, which offers directions; address-only stations use their full name/address. No Maps API key is required. Fuel Stat does not forward the user's origin; Maps handles its own location permissions. Launch failures show a recoverable message.
- Current location is fetched once, only when requested. It adds a blue position marker and centres the camera. No background location stream is started. Fuel Stat does not persist/upload a location record; centring the map necessarily requests that viewport from Mappls.
- Search, fuel and partner filters apply to both map and list. Search text survives switching/failure fallback. Listings without exported coordinates remain in the list. Searching an area can also use a geocoded Mappls PIN if coordinates are not returned.
- The map fills a Stack rather than a small Expanded panel beneath a header. Search/filter controls and a scrollable status card float above it. Provider branding is raised above app navigation. The full-screen route removes app navigation and shares the current location only in memory. The native map is created only on an active/current route; retry/disposal guards discard stale operations.
- Map errors and loading timeout offer retry/list controls. These Dart callbacks cover normal renderer failures; they cannot catch the invalid-licence native process termination described above.

## Data scope

Pump names, addresses, coordinates/PINs and available hours now come from online Mappls search. Searches are user initiated and handle loading, no results, failure, retries, stale responses and pagination. They never fall back to sample pumps on failure. The source-tagged demo station catalogue is excluded even in a demo account.

Mappls Nearby supplies pump details, not the price reference feed. Price display now follows this precedence: valid business-catalogue pump price → explicitly labelled published city reference → unavailable. A city reference never changes `FuelStation.priceFor`, backend amounts, payment eligibility or rewards calculations. It is not a confirmed quote from that station, brand or fuel grade. A Mappls POI does not become a Fuel Stat partner through its brand, location or provider partnersFlag. Only an explicit Mappls PIN link attaches an existing catalogue record's payment identity/prices. Driver-contributed/shared pump-price ingestion has not been deployed; the override currently comes from the existing business catalogue.

`city_price_source.dart` reads only the publisher's public structured city/fuel/date/price facts over HTTPS. It validates city aliases, state, fuel, date and a plausible finite price. It rejects mismatched cities/states/fuels, malformed dates, future quotes and source dates older than two days. A previous-day reference retains its actual source date. Responses are bounded to 4 MB and time out; HTTP errors/unsupported cities/changed page structure return no quote. There are no copied article bodies, hard-coded rate fallbacks, API secrets or signup/payment requirements. City/state come from Mappls address tokens, or the city immediately before a recognised state in the address. Unsupported or uncertain locations stay unavailable.

Requests are deduplicated per city/state/fuel, cached only in memory for one hour (failed lookups for two minutes), and watched references are refreshed periodically. Only city slugs are sent to the publisher; no GPS coordinates, station IDs or account information are transmitted. Exact station prices are read through the existing catalogue independently of this reference cache. Publisher coverage and structured-page availability can vary.

`20261221010000_station_mappls_pin.sql` prepares an optional, validated, uniquely indexed `stations.mappls_pin` link. The domain/adapter accepts it while remaining compatible with old rows. This migration has **not** been applied to the remote database, and no partner links/prices were invented or written. Partner price publishing remains a separate backend task. Legacy loyalty/payment simulations retain their own explicit demo fixtures; those fixtures no longer populate Stations.

## Build and verify

Before enabling the map, obtain a licence/configuration pair for package **`fule.stat`** and the certificate actually signing the build. The current debug SHA-256 is:

```text
D3:85:0D:6F:4E:E9:0C:1F:C3:70:37:07:24:37:75:0E:97:49:F5:81:68:13:53:FC:44:CA:FC:F8:A1:F7:CE:C6
```

Keep exactly one matching `.a.conf` / `.a.olf` pair in `android/app/`; the plugin picks the first pair it finds. Preserve rejected/older licences outside that directory rather than leaving multiple candidates. Do not commit them. A different production/CI signing certificate requires its own matching registration and licence; the current local files must not be assumed valid for a runner's generated debug keystore.

Run the isolated native map smoke entry with the corrected pair:

```powershell
D:\EV\flutter\bin\flutter.bat build apk --debug -t tools/mappls_smoke.dart
```

That entry uses only the demo account and deliberately starts the SDK for validation. Do not distribute it as the normal app. After native licence validation, build the normal app as below. Verify a rendered base map, visible price pins, cluster zoom, tap-to-sheet and permission-controlled location on a functioning Android device before publishing:

```powershell
D:\EV\flutter\bin\flutter.bat build apk --debug --dart-define-from-file=config/supabase.local.json --dart-define=MAPPLS_ENABLED=true
```

The ordinary build without the last flag offers the station list without starting the SDK. No automatic deployment, GitHub secret upload, paid plan or account deletion was performed. CI needs appropriate private licence-file provisioning and consistent signing before its map-enabled artifacts can work.

## Verification

- Final `flutter analyze`: passed, no issues.
- Latest full `flutter test --concurrency=1`: passed, 147 tests.
- Discovery/map/location coverage: 21 tests. They cover online-response mapping, no sample fallback, exact partner identity joins, missing prices/coordinates, pagination deduplication/retry, stale responses/disposal, city search and a full-viewport map canvas at 390×844, including the actual app shell beneath its floating navigation.
- Normal configured Android debug APK: `build/app/outputs/flutter-apk/fuel_stat.apk`, with Mappls enabled and the user's Fuel Stat logo. Previous delivery filenames are updated to this same build. Isolated probe/smoke APKs under `build/mappls-smoke/` must not be distributed. See [brand assets](branding/README.md).
- The logo/navigation APK built successfully, contains all seven bundled logo images and retains the existing certificate SHA-256 registered with Mappls. Delivery copies were verified by matching hashes.
- Widget tests cover filtering, selected-fuel labels, preserving search on fallback, coordinate order/missing coordinates, location consent timing, station-sheet payment routing and inactive-tab lifecycle.
- Ten logo/navigation tests cover company matching and ambiguity, offline decoding of all seven logos, actual logo pixels in high-density price pins, exact destinations, native-to-web fallback, PIN/address destinations, the sheet/details buttons, repeated launch taps and failure feedback. External Maps launching uses an injected test launcher; the physical-device handoff remains to be checked.
- Twelve brand-price/discovery regressions cover regular/premium column separation, original effective dates, invalid workbooks and asset domains, HTTP cache/failure recovery, state/city checks, private-brand isolation, Nayara/Essar supplement requests, exact-PIN place details, preserving tapped pumps during pending searches and the unlisted-pump sheet/navigation flow. The live Shell reader returned Bengaluru regular petrol ₹127.87/L and diesel ₹131.54/L, explicitly effective 26 May 2026 and unverified today.
- Online Android probe (`tools/mappls_live_probe.dart`, public Bengaluru centre, no GPS/account/backend): 20 online pumps; 20 with coordinates; more=true. Only counts were logged, never provider response bodies, credentials or a user's location. The temporary emulator was shut down afterwards.
- Live price reader (`dart run tools/city_price_probe.dart`): both Bengaluru references fetched and parsed through the same HTTP reader used by the app. Eleven additional tests cover city/state/fuel/date validation, stale/future data, deduplication/cache recovery, address resolution, reference-versus-payment separation, actual-price precedence, high-density rasters and supported-night-style selection.
- Native build/installation passed. The original licence failed for the proven package mismatch; the replacement passed the native licence check and the app remained running. Base-map rendering, native price-pin/cluster interaction and real GPS remain unverified on a functioning Android display. Do not treat the emulator's System UI ANR screenshots as successful map previews.

The browser changes used the Computer Use skill with explicit user approval for both replacement credential creation and deactivation of the incorrect registration. The existing application ID, signing key, backend records, quotas and payment settings were not changed. Native testing used a temporary read-only emulator; an 8 GB session exhausted host memory, a 2 GB session reported Android `LOW_MEMORY` exits, and 4 GB sessions repeatedly showed a System UI ANR. Emulator Wi-Fi was initially disabled; enabling it in the disposable session restored connectivity. Computer Use refused the emulator app (`qemu-system-x86_64`), so no interactive check through that tool was possible. The temporary emulator was shut down, and the saved AVD configuration was not changed.

References: [Mappls Flutter setup](https://developer.mappls.com/documentation/sdk/flutter-sdk/docs/v2.0.1/Add-Mappls-SDK/), [map overlays](https://developer.mappls.com/documentation/sdk/flutter-sdk/docs/v2.0.1/Map-Overlay/).
