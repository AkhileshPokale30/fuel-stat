import 'package:uuid/uuid.dart';

enum PaymentMethod { upi, card, other }

enum PaymentStatus {
  ready,
  processing,
  awaitingPayment,
  testPaymentSucceeded,
  paymentSucceeded,
  verifyingFuelTransaction,
  verified,
  failed,
  rejected
}

class PaymentRequest {
  const PaymentRequest(
      {required this.id,
      required this.vehicleId,
      required this.stationId,
      required this.amountPaise,
      required this.method});
  final String id, vehicleId, stationId;
  final int amountPaise;
  final PaymentMethod method;
}

class PaymentResult {
  const PaymentResult(
      {required this.succeeded,
      required this.provider,
      this.paymentId,
      this.providerReference,
      this.pending = false,
      this.testOnly = false,
      this.checkoutUrl,
      this.payeeName,
      this.upiId,
      this.request,
      this.message});
  final bool succeeded;
  final bool pending, testOnly;
  final String provider;
  final String? paymentId, providerReference, message;
  final String? checkoutUrl, payeeName, upiId;
  final PaymentRequest? request;
}

abstract interface class PaymentService {
  bool get available;
  Future<PaymentResult> pay(PaymentRequest request);
}

abstract interface class CheckoutPaymentService implements PaymentService {
  bool get requiresFuelContext;
  Future<PaymentResult?> restore();
  Future<PaymentResult> check(String paymentId);
}

class PaymentFailure implements Exception {
  const PaymentFailure(this.message);
  final String message;
}

/// Local demo only. A successful payment never credits fuel or rewards itself.
class DemoPaymentService implements PaymentService {
  final Map<String, PaymentResult> _results = {};
  @override
  bool get available => true;
  @override
  Future<PaymentResult> pay(PaymentRequest request) async {
    if (request.vehicleId.isEmpty ||
        request.stationId.isEmpty ||
        request.amountPaise < 10000 ||
        request.amountPaise > 1000000) {
      throw ArgumentError('Invalid payment request');
    }
    return _results.putIfAbsent(
        request.id,
        () => PaymentResult(
            succeeded: true,
            provider: 'demo',
            paymentId: const Uuid().v4(),
            providerReference: 'demo-${request.id}'));
  }
}

/// Production fails closed until an authenticated provider/webhook is wired.
class PendingPaymentService implements PaymentService {
  @override
  bool get available => false;
  @override
  Future<PaymentResult> pay(PaymentRequest request) async =>
      const PaymentResult(
          succeeded: false,
          provider: 'pending',
          message: 'Fuel payments are coming soon. No payment has been taken.');
}
