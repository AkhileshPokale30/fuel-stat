import 'dart:async';
import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/domain/models.dart' as domain;
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/backend/repositories/repositories.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/fuel/demo_fuel_repository.dart';
import 'package:ev_stat/features/fuel/fuel_providers.dart';
import 'package:ev_stat/features/payments/pay_page.dart';
import 'package:ev_stat/features/payments/payment_controller.dart';
import 'package:ev_stat/features/payments/payment_service.dart';
import 'package:ev_stat/features/navigation/app_shell.dart';
import 'package:ev_stat/features/fuel/fuel_widgets.dart';
import 'package:ev_stat/backend/vehicle_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'backend_presentation_test.dart' show fixture;

class _ControlledPayment implements PaymentService {
  final pending = Completer<PaymentResult>();
  int calls = 0;
  @override
  bool get available => true;
  @override
  Future<PaymentResult> pay(PaymentRequest request) {
    calls++;
    return pending.future;
  }
}

class _CheckoutPayment implements CheckoutPaymentService {
  @override
  bool get requiresFuelContext => false;
  PaymentResult? restored;
  int creates = 0;
  bool failCheck = false;
  PaymentResult result = const PaymentResult(
      succeeded: false,
      pending: true,
      testOnly: true,
      provider: 'youpi',
      paymentId: 'saved-test-payment',
      checkoutUrl: 'https://pay.example.com/checkout/session',
      payeeName: 'Test Payee',
      upiId: 'tester@bank');
  @override
  bool get available => true;
  @override
  Future<PaymentResult> pay(PaymentRequest request) async {
    creates++;
    return result;
  }

  @override
  Future<PaymentResult?> restore() async => restored;
  @override
  Future<PaymentResult> check(String id) async {
    if (failCheck) throw StateError('offline');
    return result;
  }
}

class _Transactions implements FuelTransactionRepository {
  int writes = 0;
  bool fail = false;
  FuelTransactionInput? input;
  @override
  String newTransactionId() => 'fuel-request';
  @override
  Stream<TransactionFeed> getTransactions() =>
      Stream.value(const TransactionFeed([]));
  @override
  Future<void> createTransaction(
      String requestId, FuelTransactionInput input) async {
    writes++;
    this.input = input;
    if (fail) throw StateError('Network timeout');
  }
}

class _DuplicateVehicle extends Fake implements VehicleRepository {
  @override
  Future<String> createVehicle(
      {required String nickname,
      required String registrationNumber,
      required String vehicleType,
      required domain.FuelType fuelType,
      String? make,
      String? model,
      int? modelYear}) async {
    throw const VehicleSaveFailure(
        'Your account already has a vehicle. Open Vehicle Profile to edit or replace it.');
  }
}

void main() {
  test(
      'YouPI pending checkout blocks duplicate charges and success never credits demo fuel',
      () async {
    final service = _CheckoutPayment();
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      paymentServiceProvider.overrideWithValue(service),
    ]);
    addTearDown(container.dispose);
    final before = container.read(fuelProvider);
    final controller = container.read(fuelPaymentProvider.notifier);
    Future<void> pay() => controller.pay(
        vehicle: DemoFuelRepository.vehicle,
        station: DemoFuelRepository.stations.first,
        amountPaise: 100,
        method: PaymentMethod.upi);
    await pay();
    expect(container.read(fuelPaymentProvider).status,
        PaymentStatus.awaitingPayment);
    controller.reset();
    await pay();
    expect(service.creates, 1);
    service.failCheck = true;
    await controller.checkCheckout();
    expect(container.read(fuelPaymentProvider).pendingCheckout, isTrue);
    expect(container.read(fuelPaymentProvider).status,
        PaymentStatus.awaitingPayment);
    service.failCheck = false;
    service.result = const PaymentResult(
        succeeded: true,
        testOnly: true,
        provider: 'youpi',
        paymentId: 'saved-test-payment');
    await controller.checkCheckout();
    expect(container.read(fuelPaymentProvider).status,
        PaymentStatus.testPaymentSucceeded);
    await controller.retrySubmission();
    expect(container.read(fuelProvider).transactions.length,
        before.transactions.length);
    expect(container.read(fuelProvider).pointsBalance, before.pointsBalance);
    expect(
        container.read(fuelProvider).qualifyingLitres, before.qualifyingLitres);
  });
  test('YouPI restores a saved checkout without creating a new payment',
      () async {
    final service = _CheckoutPayment();
    service.restored = service.result;
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      paymentServiceProvider.overrideWithValue(service),
    ]);
    addTearDown(container.dispose);
    await container.read(fuelPaymentProvider.notifier).restoreCheckout();
    expect(container.read(fuelPaymentProvider).status,
        PaymentStatus.awaitingPayment);
    expect(container.read(fuelPaymentProvider).result!.paymentId,
        'saved-test-payment');
    expect(service.creates, 0);
  });
  testWidgets(
      'YouPI checkout shows real-money notice, small default and UPI only',
      (tester) async {
    final service = _CheckoutPayment();
    final opened = <Uri>[];
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      backendViewProvider.overrideWithValue(AsyncData(fixture())),
      currentVehicleProvider.overrideWithValue(null),
      vehiclesProvider.overrideWith((ref) => Stream.value([])),
      displayStationsProvider.overrideWithValue([]),
      paymentServiceProvider.overrideWithValue(service),
      checkoutLauncherProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return true;
      }),
    ], child: const MaterialApp(home: PayPage())));
    await tester.pumpAndSettle();
    expect(find.textContaining('transfers real money'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const Key('payment-amount')), 250,
        scrollable: find.byType(Scrollable).first);
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('payment-amount')))
            .controller!
            .text,
        '1');
    expect(find.text('Card'), findsNothing);
    expect(find.text('Estimated Fuel Points'), findsNothing);
    final pay = find.text('TEST PAY ₹1');
    await tester.scrollUntilVisible(pay, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(opened.map((uri) => uri.toString()),
        ['https://pay.example.com/checkout/session']);
    await tester.scrollUntilVisible(find.text('CONTINUE UPI CHECKOUT'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('CONTINUE UPI CHECKOUT'));
    await tester.pumpAndSettle();
    expect(opened.length, 2);
    await tester.scrollUntilVisible(find.text('OPEN UPI CHECKOUT'), -250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('OPEN UPI CHECKOUT'), findsOneWidget);
    expect(find.text('CHECK PAYMENT STATUS'), findsOneWidget);
    expect(find.text('UPI: tester@bank'), findsOneWidget);
    expect(service.creates, 1);
  });
  testWidgets(
      'real account banner explains fuel rewards without claiming account verification is needed',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          backendModeProvider.overrideWithValue(BackendMode.supabase),
          backendViewProvider.overrideWithValue(AsyncData(fixture())),
        ],
        child: const MaterialApp(
            home: FuelPage(title: 'Fuel Stat', children: []))));
    expect(
        find.text('Fuel Points from verified fuel payments'), findsOneWidget);
    expect(find.textContaining('VERIFICATION REQUIRED'), findsNothing);
    expect(find.textContaining('SUPABASE ACCOUNT'), findsNothing);
  });
  testWidgets('vehicle form shows the actionable duplicate error',
      (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      currentVehicleProvider.overrideWithValue(null),
      vehicleRepositoryProvider.overrideWithValue(_DuplicateVehicle()),
    ], child: const MaterialApp(home: VehicleEditor())));
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nickname'), 'My Car');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Registration number'), 'TEST-01');
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already has a vehicle'), findsOneWidget);
    expect(find.textContaining('Check your connection'), findsNothing);
  });
  testWidgets('Pay tab survives the account gate being refreshed',
      (tester) async {
    final hide = StateProvider<bool>((ref) => false);
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Consumer(
                builder: (context, ref, _) => ref.watch(hide)
                    ? const SizedBox.shrink()
                    : const AppShellPage()))));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Pay')));
    await tester.pumpAndSettle();
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2);
    container.read(hide.notifier).state = true;
    await tester.pump();
    container.read(hide.notifier).state = false;
    await tester.pumpAndSettle();
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2);
  });
  test(
      'demo controller emits payment then verification and ignores double taps',
      () async {
    final service = _ControlledPayment();
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      paymentServiceProvider.overrideWithValue(service),
    ]);
    addTearDown(container.dispose);
    final observed = <PaymentStatus>[];
    container.listen(fuelPaymentProvider, (_, next) {
      observed.add(next.status);
      if (next.status == PaymentStatus.paymentSucceeded) {
        expect(container.read(fuelProvider).pointsBalance, 2450);
        expect(container.read(fuelProvider).transactions.length, 4);
      }
    });
    final controller = container.read(fuelPaymentProvider.notifier);
    final task = controller.pay(
        vehicle: DemoFuelRepository.vehicle,
        station: DemoFuelRepository.stations.first,
        amountPaise: 100000,
        method: PaymentMethod.upi);
    await controller.pay(
        vehicle: DemoFuelRepository.vehicle,
        station: DemoFuelRepository.stations.first,
        amountPaise: 100000,
        method: PaymentMethod.upi);
    expect(service.calls, 1);
    expect(container.read(fuelProvider).pointsBalance, 2450);
    service.pending.complete(const PaymentResult(
        succeeded: true, provider: 'demo', paymentId: 'payment'));
    await task;
    expect(observed, [
      PaymentStatus.processing,
      PaymentStatus.paymentSucceeded,
      PaymentStatus.verifyingFuelTransaction,
      PaymentStatus.verified
    ]);
    expect(container.read(fuelProvider).pointsBalance, 2575);
  });
  test(
      'real payment success submits a linked pending claim; only server feed confirms verification',
      () async {
    final service = _ControlledPayment();
    final repo = _Transactions()..fail = true;
    final feed = StreamController<TransactionFeed>.broadcast();
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      backendViewProvider.overrideWithValue(AsyncData(fixture())),
      paymentServiceProvider.overrideWithValue(service),
      fuelTransactionRepositoryProvider.overrideWithValue(repo),
      transactionFeedProvider.overrideWith((ref) => feed.stream),
    ]);
    addTearDown(container.dispose);
    addTearDown(feed.close);
    final controller = container.read(fuelPaymentProvider.notifier);
    final task = controller.pay(
        vehicle: DemoFuelRepository.vehicle,
        station: DemoFuelRepository.stations.first,
        amountPaise: 100000,
        method: PaymentMethod.upi);
    service.pending.complete(const PaymentResult(
        succeeded: true, provider: 'test', paymentId: 'trusted-payment'));
    await task;
    expect(container.read(fuelPaymentProvider).status, PaymentStatus.failed);
    expect(container.read(fuelProvider).pointsBalance, 0);
    repo.fail = false;
    await controller.retrySubmission();
    expect(service.calls, 1);
    expect(repo.writes, 2);
    expect(repo.input!.paymentId, 'trusted-payment');
    expect(container.read(fuelPaymentProvider).status,
        PaymentStatus.verifyingFuelTransaction);
    expect(container.read(fuelProvider).qualifyingLitres, 0);
    final verified = domain.FuelTransaction(
        id: 'fuel-request',
        userId: 'alice',
        vehicleId: 'creta',
        stationId: 'indianoil',
        fuelType: domain.FuelType.petrol,
        amountPaise: 100000,
        quantityMl: 9542,
        pricePerLitrePaise: 10480,
        status: domain.TransactionStatus.verified,
        pointsEarned: 125);
    feed.add(
        TransactionFeed([verified], pendingWriteIds: const {'fuel-request'}));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(fuelPaymentProvider).status,
        PaymentStatus.verifyingFuelTransaction);
    feed.add(TransactionFeed([verified]));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(fuelPaymentProvider).status, PaymentStatus.verified);
    expect(container.read(fuelPaymentProvider).points, 125);
    // The screen/controller does not write an account balance even after a feed event.
    expect(container.read(fuelProvider).pointsBalance, 0);
  });
  testWidgets(
      'no vehicle blocks Pay, add form returns to Pay with one automatic vehicle',
      (tester) async {
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      fuelRepositoryProvider
          .overrideWithValue(DemoFuelRepository(initialVehicle: null)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: PayPage())));
    expect(find.text('Add your vehicle before making a fuel payment.'),
        findsOneWidget);
    expect(find.byKey(const Key('payment-amount')), findsNothing);
    await tester.tap(find.text('ADD VEHICLE'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nickname'), 'My Car');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Registration number'),
        'KA 03 AB 1234');
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(find.text('Vehicle Profile'), findsOneWidget);
    expect(find.text('ADD VEHICLE'), findsNothing);
    expect(find.text('EDIT VEHICLE'), findsOneWidget);
    expect(container.read(currentVehicleProvider)!.nickname, 'My Car');
  });
}
