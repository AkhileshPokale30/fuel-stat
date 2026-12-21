# Fuel Stat logo

The user supplied `Gemini_Generated_Image.png` on 21 December 2026 and selected it
as the app's identity. The original is preserved as `fuel-stat-reference.png`.
The navy fuel drop/check/upward arrow and FUEL STAT wordmark are used together on
sign-in and loading screens. The mark appears on the Home header, onboarding
header, native launcher and Android splash. Web/iOS launcher assets match too;
only the Android build was compiled in this Windows workspace.

## Preparation

The built-in `image_gen` tool (imagegen skill) removed the paper mockup and
straightened the logo. No CLI/API fallback was used. The transparent output was
visually checked on a white background and copied to
`docs/branding/fuel-stat-clean-master.png`.

Final edit prompt:

> Edit the supplied Fuel Stat logo photograph into a production logo asset on a genuinely transparent background. This is background-extraction and perspective correction, NOT a redesign. Preserve the exact dark navy blue outline fuel drop with its diagonal check mark ending in an up-right arrow, and the exact bold uppercase words FUEL STAT centered below it. Preserve the original symbol geometry, relative proportions, stroke widths, lettering shapes and navy colour. Remove all paper texture, lighting, shadows, perspective tilt, surrounding surface and the faint lower-right sparkle. Make the logo straight, upright, flat and sharp, keeping icon above wordmark in the same arrangement. Output only this single clean centered logo lockup with real alpha transparency, ample transparent margin, no additional elements, no alternate logos, no mockup.

`scripts/prepare_fuel_stat_brand.ps1` crops the inspected master into the lockup
and mark, then resizes them for platform packaging. It does not redraw the logo.
Runtime Flutter assets are `assets/branding/fuel_stat_logo.png` and
`assets/branding/fuel_stat_mark.png`. Launcher resources have an ivory background;
adaptive Android and web maskable icons keep the mark inside their safe areas.
Android 12+ uses the mark on its system splash; earlier Android versions show the
full lockup. Both day and night startup resources use a light background so the
navy mark remains visible.

## APK

The delivery filename is **fuel_stat.apk**, under `build/app/outputs/flutter-apk/`.
Build using the existing configured debug variant with Mappls enabled, then copy
`app-debug.apk` to `fuel_stat.apk`. The application ID stays `fule.stat`, with the
existing signing certificate and Mappls licence. Changing a delivery filename
does not change the installed app's identity.

This branding update preserves the station logos, city-reference price
disclosures and Navigate flow from the preceding build.

Validation: `flutter analyze` reports no issues, and the existing full suite of
135 tests passes, including onboarding at small sizes and large text. Launcher
PNGs were visually checked. Physical-device startup remains to be checked.
The configured Android build succeeded. Both packaged Flutter logo assets match
their source hashes; all eleven legacy/adaptive launcher resources are present.
The APK certificate matches the existing Mappls registration, and all delivery
copies match the builder output. That branding-phase build was 213,387,197 bytes;
the current delivery also includes the [brand-price correction](../BRAND_PRICES.md).
