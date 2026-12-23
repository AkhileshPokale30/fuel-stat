import 'dart:async';
import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/payments/pay_page.dart';
import 'package:ev_stat/features/payments/payment_controller.dart';
import 'package:ev_stat/features/payments/payment_service.dart';
import 'package:ev_stat/features/payments/razorpay_payment_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'backend_presentation_test.dart' show fixture;

const id = '10000000-0000-4000-8000-000000000001';
const request = PaymentRequest(
    id: id,
    vehicleId: '',
    stationId: '',
    amountPaise: 101,
    method: PaymentMethod.card);
Map<String, dynamic> receipt(
        {String status = 'created',
        int amount = 101,
        String key = 'rzp_test_fixture0001',
        String paymentId = id}) =>
    {
      'paymentId': paymentId,
      'orderId': 'order_fixture',
      'providerPaymentId': status == 'captured' ? 'pay_fixture' : null,
      'amountPaise': amount,
      'currency': 'INR',
      'method': 'card',
      'status': status,
      'keyId': key,
      'testOnly': true,
      'createdAt': '2026-12-22T12:00:00Z',
    };

class Driver implements RazorpayCheckoutDriver {
  final options = <Map<String, dynamic>>[];
  Future<RazorpayCallback> Function()? reply;
  @override
  Future<RazorpayCallback> open(Map<String, dynamic> value) async {
    options.add(value);
    if (reply != null) return await reply!();
    return const RazorpayCallback(
        paymentId: 'pay_fixture',
        orderId: 'order_fixture',
        signature: 'signed-by-provider');
  }

  @override
  void dispose() {}
}

void main() {
  test('native options contain exact server order and public test key only',
      () async {
    final driver = Driver(), calls = <Map<String, Object?>>[];
    final service = RazorpayPaymentService(
        driver: driver,
        invoke: (body) async {
          calls.add(body);
          return {
            'payment': receipt(
                status: body['action'] == 'verify' ? 'captured' : 'created')
          };
        });
    final result = await service.pay(request);
    expect(driver.options.single['order_id'], 'order_fixture');
    expect(driver.options.single['amount'], 101);
    expect(driver.options.single['currency'], 'INR');
    expect(driver.options.single['key'], 'rzp_test_fixture0001');
    expect(driver.options.single.containsKey('secret'), isFalse);
    expect(calls.map((c) => c['action']), ['create', 'verify']);
    expect(calls.first['method'], 'card');
    expect(result.succeeded, isTrue);
    expect(result.testOnly, isTrue);
    expect(result.request!.stationId, isEmpty);
  });
  test('native success cannot assert capture when server says authorized',
      () async {
    final service = RazorpayPaymentService(
        driver: Driver(),
        invoke: (body) async => {
              'payment': receipt(
                  status: body['action'] == 'verify' ? 'authorized' : 'created')
            });
    final result = await service.pay(request);
    expect(result.succeeded, isFalse);
    expect(result.pending, isTrue);
  });
  test('cancel asks backend to check status and preserves a late capture',
      () async {
    final driver = Driver()
      ..reply = () async => const RazorpayCallback(cancelled: true);
    final actions = <Object?>[];
    final service = RazorpayPaymentService(
        driver: driver,
        invoke: (body) async {
          actions.add(body['action']);
          return {
            'payment': receipt(
                status: body['action'] == 'cancel' ? 'captured' : 'created')
          };
        });
    expect((await service.pay(request)).succeeded, isTrue);
    expect(actions, ['create', 'cancel']);
  });
  test('network interruption preserves order for restore and native resumption',
      () async {
    var fail = true;
    final driver = Driver();
    final service = RazorpayPaymentService(
        driver: driver,
        invoke: (body) async {
          if (body['action'] == 'verify' && fail) {
            throw const PaymentFailure('Offline');
          }
          return {
            'payment': receipt(
                status: body['action'] == 'verify' ? 'captured' : 'created')
          };
        });
    await expectLater(service.pay(request), throwsA(isA<PaymentFailure>()));
    final restored = await service.restore();
    expect(restored!.paymentId, id);
    fail = false;
    expect((await service.resume(id)).succeeded, isTrue);
    expect(driver.options.map((o) => o['order_id']),
        ['order_fixture', 'order_fixture']);
  });
  test('restored amount is not silently changed or immediately opened',
      () async {
    final driver = Driver();
    final service = RazorpayPaymentService(
        driver: driver, invoke: (_) async => {'payment': receipt(amount: 201)});
    final result = await service.pay(request);
    expect(result.request!.amountPaise, 201);
    expect(driver.options, isEmpty);
  });
  test(
      'live keys, wrong currency, missing capture ID and malformed amounts fail closed',
      () async {
    for (final row in [
      receipt(key: 'rzp_live_fixture'),
      {...receipt(), 'currency': 'USD'},
      {...receipt(status: 'captured'), 'providerPaymentId': null},
      receipt(amount: 0),
      {...receipt(), 'testOnly': false}
    ]) {
      final driver = Driver();
      final service = RazorpayPaymentService(
          driver: driver, invoke: (_) async => {'payment': row});
      await expectLater(service.pay(request), throwsA(isA<PaymentFailure>()));
      expect(driver.options, isEmpty);
    }
  });
  test('receipt history does not replace the active native checkout context',
      () async {
    final result = Completer<RazorpayCallback>();
    final driver = Driver()..reply = () => result.future;
    final service = RazorpayPaymentService(
        driver: driver,
        invoke: (body) async => body['action'] == 'history'
            ? {
                'payments': [
                  receipt(
                      paymentId: '20000000-0000-4000-8000-000000000002',
                      amount: 200)
                ]
              }
            : {
                'payment': receipt(
                    status: body['action'] == 'verify' ? 'captured' : 'created')
              });
    final pending = service.pay(request);
    await Future<void>.delayed(Duration.zero);
    await service.history();
    result.complete(const RazorpayCallback(
        paymentId: 'pay_fixture',
        orderId: 'order_fixture',
        signature: 'provider-signature'));
    expect((await pending).request!.amountPaise, 101);
    expect(driver.options.single['order_id'], 'order_fixture');
  });
  testWidgets(
      'Razorpay test page supports cards without station context and never shows real-money transfer copy',
      (tester) async {
    final driver = Driver();
    final service = RazorpayPaymentService(
        driver: driver,
        invoke: (body) async {
          if (body['action'] == 'restore') return {'payment': null};
          if (body['action'] == 'history') return {'payments': []};
          return {
            'payment': receipt(
                status: body['action'] == 'verify' ? 'captured' : 'created',
                amount: 100)
          };
        });
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      backendViewProvider.overrideWithValue(AsyncData(fixture())),
      currentVehicleProvider.overrideWithValue(null),
      vehiclesProvider.overrideWith((ref) => Stream.value([])),
      displayStationsProvider.overrideWithValue([]),
      paymentServiceProvider.overrideWithValue(service),
    ], child: const MaterialApp(home: PayPage())));
    await tester.pumpAndSettle();
    expect(find.text('TEST MODE'), findsOneWidget);
    expect(find.textContaining('transfers real money'), findsNothing);
    expect(find.textContaining('ports 7100'), findsNothing);
    final pay = find.text('TEST PAY ₹1');
    await tester.scrollUntilVisible(pay, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(driver.options, hasLength(1));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(PayPage)));
    final state = container.read(fuelPaymentProvider);
    expect(state.status, PaymentStatus.testPaymentSucceeded);
    expect(state.transactionId, isNull);
    expect(state.points, 0);
    expect(tester.takeException(), isNull);
  });
}
