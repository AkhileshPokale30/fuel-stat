import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/payments/pay_page.dart';
import 'package:ev_stat/features/payments/payment_controller.dart';
import 'package:ev_stat/features/payments/payment_service.dart';
import 'package:ev_stat/features/payments/phone_upi_payment_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend_presentation_test.dart' show fixture;

const receiver = UpiTestReceiver(id: 'tester@bank', name: 'A Test & Payee');
const request = PaymentRequest(
    id: 'test-order-1',
    vehicleId: '',
    stationId: '',
    amountPaise: 101,
    method: PaymentMethod.upi);
PhoneUpiPaymentService service([String user = 'alice']) =>
    PhoneUpiPaymentService(userId: user, receiver: receiver);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
      'phone handoff uses correct payee, exact amount and percent-encoded text',
      () async {
    final result = await service().pay(request);
    final uri = Uri.parse(result.checkoutUrl!);
    expect(uri.scheme, 'upi');
    expect(uri.host, 'pay');
    expect(uri.queryParameters, {
      'pa': 'tester@bank',
      'pn': 'A Test & Payee',
      'am': '1.01',
      'cu': 'INR',
      'tn': 'Fuel Stat test'
    });
    expect(uri.toString(), isNot(contains('+')));
    expect(result.succeeded, isFalse);
    expect(result.testOnly, isTrue);
    expect(result.pending, isTrue);
  });
  test(
      'restarting or checking a test never manufactures success or creates a second intent',
      () async {
    final first = await service().pay(request);
    final restarted = service();
    final saved = await restarted.restore();
    final duplicate = await restarted.pay(const PaymentRequest(
        id: 'test-order-2',
        vehicleId: '',
        stationId: '',
        amountPaise: 10000,
        method: PaymentMethod.upi));
    expect(saved!.paymentId, first.paymentId);
    expect(duplicate.checkoutUrl, first.checkoutUrl);
    expect((await restarted.check(first.paymentId!)).succeeded, isFalse);
    expect(await service('bob').restore(), isNull);
  });
  test('closing a test clears the local intent without asserting settlement',
      () async {
    final phone = service();
    await phone.pay(request);
    await phone.closeTest();
    expect(await service().restore(), isNull);
  });
  test('invalid amount and non-UPI method cannot be saved or launched',
      () async {
    for (final amount in [99, 10001]) {
      await expectLater(
          service().pay(PaymentRequest(
              id: 'bad',
              vehicleId: '',
              stationId: '',
              amountPaise: amount,
              method: PaymentMethod.upi)),
          throwsA(isA<PaymentFailure>()));
    }
    await expectLater(
        service().pay(const PaymentRequest(
            id: 'bad',
            vehicleId: '',
            stationId: '',
            amountPaise: 100,
            method: PaymentMethod.card)),
        throwsA(isA<PaymentFailure>()));
    expect(await service().restore(), isNull);
  });
  testWidgets(
      'Test Pay launches on phone without a vehicle, station or PC bridge',
      (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      backendViewProvider.overrideWithValue(AsyncData(fixture())),
      currentVehicleProvider.overrideWithValue(null),
      vehiclesProvider.overrideWith((ref) => Stream.value([])),
      displayStationsProvider.overrideWithValue([]),
      paymentServiceProvider.overrideWithValue(service()),
      checkoutLauncherProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return true;
      }),
    ], child: const MaterialApp(home: PayPage())));
    await tester.pumpAndSettle();
    final pay = find.text('TEST PAY ₹1');
    await tester.scrollUntilVisible(pay, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(opened.single.scheme, 'upi');
    expect(opened.single.queryParameters['pa'], receiver.id);
    expect(opened.single.queryParameters['am'], '1.00');
    expect(find.textContaining('ports 7100'), findsNothing);
    await tester.scrollUntilVisible(
        find.text('CLOSE TEST (NO PAYMENT CONFIRMATION)'), -200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('CHECK PAYMENT STATUS'), findsNothing);
    await tester
        .ensureVisible(find.text('CLOSE TEST (NO PAYMENT CONFIRMATION)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CLOSE TEST (NO PAYMENT CONFIRMATION)'));
    await tester.pumpAndSettle();
    expect(await service().restore(), isNull);
  });
  testWidgets('a phone with no matching UPI app gets an in-app QR fallback',
      (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      backendViewProvider.overrideWithValue(AsyncData(fixture())),
      currentVehicleProvider.overrideWithValue(null),
      vehiclesProvider.overrideWith((ref) => Stream.value([])),
      displayStationsProvider.overrideWithValue([]),
      paymentServiceProvider.overrideWithValue(service()),
      checkoutLauncherProvider.overrideWithValue((uri) async => false),
    ], child: const MaterialApp(home: PayPage())));
    await tester.pumpAndSettle();
    final pay = find.text('TEST PAY ₹1');
    await tester.scrollUntilVisible(pay, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(find.text('No UPI app could open this payment.'), findsOneWidget);
    expect(find.textContaining('Scan this QR from another device'),
        findsOneWidget);
  });
}
