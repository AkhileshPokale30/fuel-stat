# Razorpay test checkout

Fuel Stat now uses the official Razorpay Flutter SDK for signed-in Android users
when built with `--dart-define=RAZORPAY_ENABLED=true`. Demo mode continues to use
the existing demo payment service.

This integration accepts **Test Mode keys only**, with amounts from **₹1 to ₹100**.
It simulates a payment to Fuel Stat. It does not collect real money, buy fuel,
activate membership, or award Fuel Points, litres, missions or stamps. Native
checkout offers the payment methods enabled on the merchant's Razorpay account.

## Deployment

The following were deployed to Supabase project `grapqkyuuphipnrzbrck`:

- Migration `20261222010000_razorpay_test_checkout`, including its migration history
  entry. Only this migration was applied; older pending migrations were not run.
- `razorpay-payments`: authenticated order creation, status verification, recovery,
  cancellation and receipt history.
- `razorpay-webhook`: raw-body signature validation and payment reconciliation.

Server credentials are loaded from the ignored file
`supabase/functions/.env.razorpay.local` using Supabase secrets. The API secret and
webhook secret must never be passed as Flutter build defines or committed to Git.
Only the public Test Key ID and server-created order are returned to checkout.

To deploy subsequent function changes:

```powershell
supabase secrets set --env-file supabase/functions/.env.razorpay.local --project-ref grapqkyuuphipnrzbrck
supabase functions deploy razorpay-payments razorpay-webhook --project-ref grapqkyuuphipnrzbrck --use-api
```

## Finish the Razorpay dashboard webhook setup

The endpoint is deployed, but the merchant dashboard subscription still needs to
be added. In the Razorpay Dashboard, select **Test Mode**, then **Account & Settings
→ Webhooks → Add New Webhook**.

- URL: `https://grapqkyuuphipnrzbrck.supabase.co/functions/v1/razorpay-webhook`
- Secret: copy the value of `RAZORPAY_WEBHOOK_SECRET` from the local file above.
  This is separate from the API Key Secret. Do not paste it into chat.
- Enable `payment.authorized`, `payment.captured`, `payment.failed`, `order.paid`
  and `refund.processed`.
- Save and enable the webhook.

Enable automatic payment capture in Razorpay's Test Mode payment capture settings
if automatic capture is desired. An authorized payment remains pending in Fuel
Stat until Razorpay reports capture. A successful SDK callback alone never marks
an order paid. Checkout also fetches provider status immediately; the webhook
keeps delayed payments and refunds up to date when the app is closed.

## Payment behavior

The server creates INR orders using integer paise and an immutable local UUID as
the provider receipt. Requests are bound to the signed-in account; anonymous or
unconfirmed users cannot create orders. A database lock and one-open-order index
prevent duplicate creation on concurrent requests. An interrupted creation is
recovered by the exact receipt rather than creating another provider order. An
unresolved creation stays pending for investigation instead of guessing success.
Provider receipt search can lag order creation; checking status later retries the
lookup without submitting a second order.

SDK callbacks are verified using the server's stored order ID and standard
Razorpay HMAC verification. The server then fetches Razorpay's canonical payment,
matching order, amount and currency. Only a captured payment with a provider
payment ID is shown as verified. Cancellation checks provider status first, so a
late capture is preserved. Refund notifications are reconciled with Razorpay too.

Receipts live in `razorpay_test_payments`, outside real fuel payment tables.
Authenticated users can read only their own receipts and cannot modify records
or execute the trusted mutation functions. Server verification writes the status.
The Pay page restores the latest order, can resume native checkout and shows the
last five receipts from a history response limited to twenty.

## Membership

The planned price is **₹1**. Validity, benefits and manual versus automatic renewal
are not defined yet. Membership checkout remains unavailable until these terms
and their server-side fulfillment rules are supplied.

## Build and verify

```powershell
flutter analyze
flutter test
node --test tools/razorpay/razorpay.test.mjs
npm --prefix tools/supabase test
npx --yes deno check supabase/functions/razorpay-payments/index.ts supabase/functions/razorpay-webhook/index.ts
flutter build apk --debug --dart-define-from-file=config/supabase.local.json --dart-define=MAPPLS_ENABLED=true --dart-define=RAZORPAY_ENABLED=true
Copy-Item build/app/outputs/flutter-apk/app-debug.apk build/app/outputs/flutter-apk/fuel_stat.apk
```

Install the APK, sign in with a real account and open **Pay**. Enter ₹1, continue
to Razorpay and use its documented Test Mode payment flow. Confirm the receipt
becomes **Test verified**, reopen the app to check recovery, and confirm fuel
transactions and rewards remain unchanged. Repeat for cancellation and failure.
Complete this manual device check before enabling live payments. Automated tests
use injected SDK responses; they do not prove a phone's native checkout UI.

Validated on 22 December 2026: Flutter analysis was clean; 155 Flutter tests,
11 payment handler tests and 55 database tests passed. Both Edge Functions passed
Deno type checking. The deployed database has row-level security enabled and
denies client writes and trusted RPC access. Actual Razorpay credentials created
a ₹1 Test Mode order and recovered it by receipt; no payment was captured.
The hosted payment endpoint rejected unauthenticated requests, and the hosted
webhook rejected an invalid signature and accepted a correctly signed diagnostic
event. This checks endpoint configuration, not the Razorpay dashboard subscription
or a full signed-in device payment. No Android device was connected for that test.

The configured debug APK is `build/app/outputs/flutter-apk/fuel_stat.apk`.
Its signature retains the existing Android debug certificate used by Mappls.
All 730 APK entries were scanned for the actual API and webhook secret values;
neither was present. The local credential file is ignored by Git.

Live payments require a separate implementation/configuration review: live-key
support, fuel station eligibility and settlement, fulfillment, refunds, support
and the confirmed membership terms. The present handler intentionally rejects
Live Mode keys.

## Official references

- [Razorpay Flutter integration](https://razorpay.com/docs/payments/payment-gateway/flutter-integration/standard/integration-steps)
- [Create an order](https://razorpay.com/docs/api/orders/create)
- [Fetch orders and filter by receipt](https://razorpay.com/docs/api/orders/fetch-all)
- [Webhook setup](https://razorpay.com/docs/webhooks/setup-edit-payments)
- [Supabase function deployment](https://supabase.com/docs/guides/functions/deploy)
