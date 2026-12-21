import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'payment_service.dart';

class UpiTestReceiver {
  const UpiTestReceiver({required this.id, required this.name});
  factory UpiTestReceiver.fromEnvironment() => const UpiTestReceiver(
      id: String.fromEnvironment('UPI_TEST_RECEIVER_ID'),
      name: String.fromEnvironment('UPI_TEST_RECEIVER_NAME'));
  final String id, name;
  bool get isConfigured =>
      RegExp(r'^[a-zA-Z0-9.\-_]+@[a-zA-Z0-9.\-_]+$').hasMatch(id) &&
      name.trim().isNotEmpty;
}

/// A real UPI handoff on the phone. No browser, PC gateway or server callback
/// is needed to open the payment. Its outcome remains explicitly unverified.
class PhoneUpiPaymentService implements CheckoutPaymentService {
  PhoneUpiPaymentService(
      {required this.userId,
      required this.receiver,
      Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;
  final String userId;
  final UpiTestReceiver receiver;
  final Future<SharedPreferences> Function() _preferences;
  String get _key => 'upi-test-v1:$userId:${receiver.id}';
  @override
  bool get available => receiver.isConfigured;
  @override
  bool get requiresFuelContext => false;

  PaymentResult _result(PaymentRequest request) {
    final amount =
        '${request.amountPaise ~/ 100}.${(request.amountPaise % 100).toString().padLeft(2, '0')}';
    final fields = {
      'pa': receiver.id,
      'pn': receiver.name,
      'am': amount,
      'cu': 'INR',
      'tn': 'Fuel Stat test'
    };
    final query = fields.entries
        .map((e) =>
            '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
        .join('&');
    return PaymentResult(
        succeeded: false,
        pending: true,
        testOnly: true,
        provider: 'phone-upi-test',
        paymentId: request.id,
        checkoutUrl: Uri(scheme: 'upi', host: 'pay', query: query).toString(),
        payeeName: receiver.name,
        upiId: receiver.id,
        request: request,
        message:
            'Approve the payment in your UPI app. Check your bank or UPI app for the result; automatic bank confirmation is not connected.');
  }

  @override
  Future<PaymentResult> pay(PaymentRequest request) async {
    if (!available ||
        request.method != PaymentMethod.upi ||
        request.amountPaise < 100 ||
        request.amountPaise > 10000) {
      throw const PaymentFailure('Choose a UPI test amount from ₹1 to ₹100.');
    }
    final existing = await restore();
    if (existing != null) return existing;
    final prefs = await _preferences();
    final saved = await prefs.setString(
        _key,
        jsonEncode({
          'id': request.id,
          'amountPaise': request.amountPaise,
          'vehicleId': request.vehicleId,
          'stationId': request.stationId
        }));
    if (!saved) {
      throw const PaymentFailure('Unable to save this test. Please try again.');
    }
    return _result(request);
  }

  @override
  Future<PaymentResult?> restore() async {
    final raw = (await _preferences()).getString(_key);
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final amount = data['amountPaise'] as int;
      if (amount < 100 || amount > 10000 || (data['id'] as String).isEmpty) {
        throw const FormatException();
      }
      return _result(PaymentRequest(
          id: data['id'] as String,
          vehicleId: data['vehicleId'] as String,
          stationId: data['stationId'] as String,
          amountPaise: amount,
          method: PaymentMethod.upi));
    } catch (_) {
      throw const PaymentFailure(
          'Unable to restore the previous test. Check your UPI history before starting another.');
    }
  }

  @override
  Future<PaymentResult> check(String paymentId) async {
    final saved = await restore();
    if (saved?.paymentId != paymentId) {
      throw const PaymentFailure(
          'This test is no longer active. Check your UPI history.');
    }
    return saved!;
  }

  /// Clearing the local test is never a statement that money was received.
  Future<void> closeTest() async {
    if (!await (await _preferences()).remove(_key)) {
      throw const PaymentFailure(
          'Unable to close this test. Please try again.');
    }
  }
}
