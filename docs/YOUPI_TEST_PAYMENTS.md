# Phone UPI tests and local YouPI testing

## Phone-only test (current APK)

The current phone test APK uses an on-device UPI handoff. **TEST PAY** opens an
installed UPI app with the configured personal receiving UPI ID and ₹1 amount.
It requires no PC gateway, USB, fuel station or vehicle. If no UPI app handles
the request, Fuel Stat shows a QR and the receiving UPI ID inside the app.
The QR can also be scanned from another device.

This is a direct UPI test, separate from YouPI's observer-backed confirmation.
Returning to Fuel Stat does **not** confirm payment. Check the outcome in the
UPI app or official bank history. **CLOSE TEST (NO PAYMENT CONFIRMATION)** clears
the local test without awarding fuel/rewards or recording a successful payment.
The pending intent is stored on the phone as a convenience for reopening it;
it is not an authoritative payment record. UPI apps/banks may reject a request
for their own account or app restrictions; the app exposes a copyable UPI ID.

Build this APK using only the public receiving UPI ID/name from the private env:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_android_upi_test.ps1 -Mode release
```

Output: `build/app/outputs/flutter-apk/fuel-stat-phone-upi-release.apk`.
The build contains no account number, IFSC, webhook secret, Gmail credential
or bank password. Sign-in still uses the existing Supabase Auth configuration.
The receiving UPI ID/name build defines take priority over the older debug
bridge override. Omit them to use the separately configured YouPI gateway.

The handoff uses the `upi://pay` URI fields documented in the
[UPI payment request reference](https://developers.google.com/pay/india/api/web/create-payment-method).

## Optional YouPI gateway path

The Pay tab opens the upstream YouPI UPI checkout. The default test is ₹1;
the app and server accept ₹1–₹100. These are **real transfers to the personal
receiving account**, separate from fuel-station settlement. A signed successful
payment never adds fuel, points, missions or stamps.

Personal UPI, payee and tester email settings are in the Git-ignored
`supabase/functions/.env.youpi.local`. Bank account numbers and IFSC codes are
not needed by YouPI and are not stored in the app. The upstream runtime,
SQLite data and secrets are ignored under `tools/youpi/runtime/`.

## Run locally

Node 24 or newer is required. The upstream runtime has already been installed
and its receiving account configured on this computer. To recreate it:

```powershell
git clone --depth 1 https://github.com/youpi-pg/YouPI-PG.git tools/youpi/runtime
# For reproducibility, use the revision in tools/youpi/UPSTREAM_REVISION.
npm.cmd ci --prefix tools/youpi/runtime --ignore-scripts --no-audit --no-fund
node tools/youpi/setup-local.mjs
```

Keep the existing private environment file. The setup script preserves its
webhook secret and configures a local callback; it does not authorize bank access.
The tested upstream commit is recorded in `tools/youpi/UPSTREAM_REVISION`.

```powershell
node tools/youpi/start-local.mjs
```

Local services bind to loopback only:

| Service | Address |
| --- | --- |
| Merchant admin | http://localhost:6001 |
| Payment API | http://localhost:6100 |
| Checkout | http://localhost:7000 |
| Fuel Stat test bridge | http://localhost:7100 |

Use the admin token in `tools/youpi/runtime/data/.secrets/admin_api_token` in the
local admin screen when requested. Do not put it in chat or Flutter configuration.
The local bridge validates the app's existing Supabase sign-in and the configured
tester email. Payment rows remain in local `data/fuel-stat-bridge.sqlite`; no cloud
payment or fuel/reward writes occur. An internet connection is needed for sign-in
and UPI. Requests and checkout URLs survive restarting the bridge or app.

## Run the Android app

For a USB-connected phone, forward the local bridge and checkout ports:

```powershell
adb reverse tcp:7100 tcp:7100
adb reverse tcp:7000 tcp:7000
D:\EV\flutter\bin\flutter.bat run --debug --dart-define-from-file=config/supabase.local.json --dart-define=YOUPI_LOCAL_BRIDGE_URL=http://127.0.0.1:7100
```

For the Android emulator, use `http://10.0.2.2:7100` as the bridge URL instead.
For Flutter web on this computer, use `http://localhost:7100`.
The bridge override and HTTP checkout are accepted only in debug builds. The
debug Android manifest enables local HTTP; release still requires HTTPS.

Open Pay, select a vehicle and partner station for test context, use ₹1, then
tap **TEST PAY** and **OPEN UPI CHECKOUT**. Returning to the app checks status;
**CHECK PAYMENT STATUS** retries the same saved payment. A pending payment locks
new attempts. Only the signed webhook can mark it successful. The gateway's
terminal failure status can release an expired/cancelled checkout.

## Complete account pairing before transferring money

The receiver is configured, but automated bank confirmation is **not yet
connected**. In YouPI admin:

1. Pair the WhatsApp sender required by upstream checkout authentication.
2. Pair the Android SMS/notification observer, or configure and authorize the
   Gmail observer with the bank-alert inbox. The supplied email alone does not
   grant access. Gmail OAuth credentials remain in the gateway, never Flutter.
3. If using Gmail, start its service separately:
   `node --env-file=tools/youpi/runtime/.env tools/youpi/runtime/apps/gmail-observer/src/index.js`.
   Its configured local OAuth callback is `http://localhost:6003/oauth/callback`.
4. Confirm the payee in the UPI app, then reconcile any real test against the
   official bank transaction history. No real transfer has been made by this setup.

YouPI is an experimental research project, and bank-alert detection is not proof
of settlement by itself. Its guidance limits controlled experiments to at most
20 attempts per receiving account per day. See the [upstream README](https://github.com/youpi-pg/YouPI-PG)
and [observer setup](https://github.com/youpi-pg/YouPI-PG/blob/main/docs/OBSERVERS_SETUP.md).

## Checks

```powershell
node --test tools/youpi/youpi.test.mjs tools/youpi/local-store.test.mjs
node tools/youpi/smoke-local.mjs
npm.cmd test --prefix tools/supabase
D:\EV\flutter\bin\flutter.bat test test/payment_flow_test.dart
npx.cmd --yes deno check supabase/functions/youpi-payments/index.ts supabase/functions/youpi-webhook/index.ts
```

The upstream smoke check uses an in-memory database, verifies ₹1 checkout creation,
the receiving account snapshot and duplicate recovery, and moves no money.

## Optional hosted deployment later

No cloud changes were deployed for this local setup. For future hosting, use
public HTTPS API/checkout URLs, set the merchant callback to
`<SUPABASE_URL>/functions/v1/youpi-webhook`, and load the secrets from the private
environment file into Supabase. Apply only the reviewed
`20261021010000_youpi_test_payments.sql` migration when appropriate; do not blindly
push older pending migrations, including the separate guarded reward-policy cutover.
Deploy `youpi-payments` and `youpi-webhook` with the configuration in
`supabase/config.toml`. The payment handler validates Supabase users explicitly;
the webhook verifies HMAC over raw bytes. The separate test payment table cannot
satisfy a real fuel transaction's payment foreign key. See
[Supabase secrets](https://supabase.com/docs/guides/functions/secrets).
