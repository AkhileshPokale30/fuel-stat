import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionsClient;
import 'package:uuid/uuid.dart';

import '../../backend/backend_providers.dart';
import '../../backend/domain/models.dart' as domain;
import '../../backend/repositories/repositories.dart';
import '../../backend/domain/reward_policy.dart';
import '../auth/auth_providers.dart';
import '../fuel/fuel_models.dart';
import '../fuel/fuel_providers.dart';
import 'payment_service.dart';
import 'youpi_payment_service.dart';
import 'phone_upi_payment_service.dart';
import 'razorpay_payment_service.dart';

final paymentServiceProvider = Provider<PaymentService>((ref) {
  if (ref.watch(backendModeProvider) == BackendMode.demo) {
    return DemoPaymentService();
  }
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return PendingPaymentService();
  if (const bool.fromEnvironment('RAZORPAY_ENABLED')) {
    final driver = RazorpaySdkDriver();
    ref.onDispose(driver.dispose);
    return RazorpayPaymentService.hosted(
        ref.watch(supabaseSessionProvider), driver);
  }
  final receiver = UpiTestReceiver.fromEnvironment();
  if (receiver.isConfigured) {
    return PhoneUpiPaymentService(userId: user.uid, receiver: receiver);
  }
  const localUrl = String.fromEnvironment('YOUPI_LOCAL_BRIDGE_URL');
  if (kDebugMode && localUrl.isNotEmpty) {
    final uri = Uri.parse(localUrl);
    if (uri.scheme != 'http' ||
        !['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host) ||
        uri.port != 7100 ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw StateError('The debug YouPI bridge must use loopback port 7100');
    }
    final functions = FunctionsClient(uri.origin, {});
    ref.onDispose(functions.dispose);
    return YoupiPaymentService(ref.watch(supabaseSessionProvider),
        localFunctions: functions, localBridge: uri);
  }
  return YoupiPaymentService(ref.watch(supabaseSessionProvider));
});

class FuelPaymentState {
  const FuelPaymentState(
      {this.status = PaymentStatus.ready,
      this.message,
      this.request,
      this.result,
      this.transactionId,
      this.points = 0,
      this.quantityMl = 0});
  final PaymentStatus status;
  final String? message, transactionId;
  final PaymentRequest? request;
  final PaymentResult? result;
  final int points, quantityMl;
  bool get pendingCheckout => result?.pending == true;
  bool get locked => busy || pendingCheckout;
  bool get busy => const [
        PaymentStatus.processing,
        PaymentStatus.paymentSucceeded,
        PaymentStatus.verifyingFuelTransaction
      ].contains(status);
}

final fuelPaymentProvider =
    StateNotifierProvider<FuelPaymentController, FuelPaymentState>((ref) {
  final demo = ref.watch(backendModeProvider) == BackendMode.demo;
  ref.watch(authStateProvider.select((s) => s.valueOrNull?.uid));
  final controller =
      FuelPaymentController(ref, ref.watch(paymentServiceProvider), demo);
  if (!demo) {
    ref.listen(transactionFeedProvider, (_, feed) {
      final id = controller.transactionId;
      if (id == null || feed.valueOrNull?.isFromCache == true) return;
      final transactions =
          feed.valueOrNull?.transactions.where((t) => t.id == id);
      if (transactions == null || transactions.isEmpty) return;
      final t = transactions.single;
      if (feed.requireValue.pendingWriteIds.contains(id)) return;
      if (t.status == domain.TransactionStatus.verified) {
        controller.confirmVerified(t.pointsEarned, t.quantityMl);
      } else if (t.status == domain.TransactionStatus.rejected ||
          t.status == domain.TransactionStatus.reversed) {
        controller.reject();
      }
    });
  }
  return controller;
});

/// Payment orchestration writes only pending transaction claims. Reward, tank,
/// mission and passport state arrives through the repositories after verification.
class FuelPaymentController extends StateNotifier<FuelPaymentState> {
  FuelPaymentController(this.ref, this.service, this.demo)
      : super(const FuelPaymentState());
  final Ref ref;
  final PaymentService service;
  final bool demo;
  FuelType? _fuel;
  int? _price;
  String? get transactionId => state.transactionId;
  void _status(PaymentStatus status,
      {String? message, int? points, int? quantityMl}) {
    if (!mounted) return;
    state = FuelPaymentState(
        status: status,
        message: message,
        request: state.request,
        result: state.result,
        transactionId: state.transactionId,
        points: points ?? state.points,
        quantityMl: quantityMl ?? state.quantityMl);
  }

  void confirmVerified(int points, int ml) =>
      _status(PaymentStatus.verified, points: points, quantityMl: ml);
  void reject() => _status(PaymentStatus.rejected,
      message:
          'Fuel transaction rejected. Contact support with your payment reference.');
  void reset() {
    if (state.locked ||
        state.result?.succeeded == true &&
            state.status == PaymentStatus.failed) {
      return;
    }
    state = const FuelPaymentState();
  }

  Future<void> pay(
      {Vehicle? vehicle,
      FuelStation? station,
      required int amountPaise,
      required PaymentMethod method}) async {
    if (state.locked) return;
    final standalone = service is CheckoutPaymentService &&
        !(service as CheckoutPaymentService).requiresFuelContext;
    if (!standalone && (vehicle == null || station?.isPartner != true)) {
      _status(PaymentStatus.failed,
          message: 'Select a vehicle and partner station before paying.');
      return;
    }
    final request = PaymentRequest(
        id: const Uuid().v4(),
        vehicleId: vehicle?.id ?? '',
        stationId: station?.id ?? '',
        amountPaise: amountPaise,
        method: method);
    if (service is CheckoutPaymentService) {
      if (amountPaise < 100 ||
          amountPaise > 10000 ||
          (method != PaymentMethod.upi && service is! RazorpayPaymentService)) {
        throw ArgumentError(
            'Test payments support UPI amounts from ₹1 to ₹100');
      }
    } else {
      _fuel = vehicle!.fuelType;
      _price = (station!.priceFor(vehicle.fuelType) * 100).round();
      final input = FuelTransactionInput(
          vehicleId: vehicle.id,
          stationId: station.id,
          fuelType: domain.FuelType.values.byName(vehicle.fuelType.name),
          amountPaise: amountPaise,
          quantityMl: FuelUnits.quantityForAmount(amountPaise, _price!),
          pricePerLitrePaise: _price!);
      input.validate();
    }
    state =
        FuelPaymentState(status: PaymentStatus.processing, request: request);
    try {
      final result = await service.pay(request);
      if (!mounted) return;
      if (result.testOnly) {
        _receiveCheckout(result);
        return;
      }
      if (!result.succeeded || result.paymentId == null) {
        state = FuelPaymentState(
            status: PaymentStatus.failed,
            request: request,
            result: result,
            message:
                result.message ?? 'Payment failed. No rewards were awarded.');
        return;
      }
      state = FuelPaymentState(
          status: PaymentStatus.paymentSucceeded,
          request: request,
          result: result,
          transactionId: demo
              ? request.id
              : ref.read(fuelTransactionRepositoryProvider).newTransactionId());
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
      await _submit();
    } catch (error) {
      _status(PaymentStatus.failed,
          message: error is PaymentFailure
              ? error.message
              : state.result?.succeeded == true
                  ? 'Payment succeeded. Retry fuel submission; you will not be charged again.'
                  : 'Unable to confirm payment. Check your provider before trying again.');
    }
  }

  void _receiveCheckout(PaymentResult result) {
    if (!mounted) return;
    state = FuelPaymentState(
        status: result.pending
            ? PaymentStatus.awaitingPayment
            : result.succeeded
                ? PaymentStatus.testPaymentSucceeded
                : PaymentStatus.failed,
        request: result.request ?? state.request,
        result: result,
        message: result.message);
  }

  Future<void> restoreCheckout() async {
    final checkout = service;
    if (checkout is! CheckoutPaymentService ||
        state.status != PaymentStatus.ready) {
      return;
    }
    _status(PaymentStatus.processing);
    try {
      final result = await checkout.restore();
      if (!mounted) return;
      if (result == null) {
        state = const FuelPaymentState();
      } else {
        _receiveCheckout(result);
      }
    } catch (error) {
      _status(PaymentStatus.failed,
          message: error is PaymentFailure
              ? error.message
              : 'Test checkout is unavailable. Check your connection and retry.');
    }
  }

  Future<void> checkCheckout() async {
    final checkout = service;
    final id = state.result?.paymentId;
    if (checkout is! CheckoutPaymentService || id == null || state.busy) return;
    _status(PaymentStatus.processing);
    try {
      final result = await checkout.check(id);
      _receiveCheckout(result);
    } catch (_) {
      _status(PaymentStatus.awaitingPayment,
          message:
              'Unable to check payment yet. Your checkout is saved; check again before starting another payment.');
    }
  }

  Future<void> resumeRazorpayCheckout() async {
    final checkout = service;
    final id = state.result?.paymentId;
    if (checkout is! RazorpayPaymentService || id == null || state.busy) return;
    _status(PaymentStatus.processing);
    try {
      _receiveCheckout(await checkout.resume(id));
    } catch (_) {
      _status(PaymentStatus.awaitingPayment,
          message: 'Checkout is saved. Check status before retrying.');
    }
  }

  Future<void> closePhoneTest() async {
    final phone = service;
    if (phone is! PhoneUpiPaymentService || state.busy) return;
    try {
      await phone.closeTest();
      if (mounted) state = const FuelPaymentState();
    } catch (error) {
      _status(PaymentStatus.awaitingPayment,
          message: error is PaymentFailure
              ? error.message
              : 'Unable to close this test. Please try again.');
    }
  }

  Future<void> retrySubmission() async {
    if (state.busy ||
        state.result?.succeeded != true ||
        state.result?.testOnly == true) {
      return;
    }
    try {
      await _submit();
    } catch (_) {
      _status(PaymentStatus.failed,
          message:
              'Could not confirm fuel submission. Retry with the same payment reference.');
    }
  }

  Future<void> _submit() async {
    if (state.result?.testOnly == true) return;
    final request = state.request!;
    final payment = state.result!;
    _status(PaymentStatus.verifyingFuelTransaction);
    if (demo) {
      ref.read(fuelProvider.notifier).submitPayment(
          requestId: state.transactionId!,
          paymentId: payment.paymentId!,
          stationId: request.stationId,
          fuelType: _fuel!,
          amountPaise: request.amountPaise);
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
      final t =
          ref.read(fuelProvider.notifier).verifyPayment(state.transactionId!);
      confirmVerified(t.pointsEarned, (t.litres * 1000).round());
    } else {
      await ref.read(fuelTransactionRepositoryProvider).createTransaction(
          state.transactionId!,
          FuelTransactionInput(
              vehicleId: request.vehicleId,
              stationId: request.stationId,
              fuelType: domain.FuelType.values.byName(_fuel!.name),
              amountPaise: request.amountPaise,
              quantityMl:
                  FuelUnits.quantityForAmount(request.amountPaise, _price!),
              pricePerLitrePaise: _price!,
              paymentId: payment.paymentId));
    }
  }
}
