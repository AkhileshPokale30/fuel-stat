import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../../backend/repositories/supabase_repositories.dart';
import '../../core/config/supabase_config.dart';
import 'payment_service.dart';

class RazorpayCallback {
  const RazorpayCallback(
      {this.paymentId, this.orderId, this.signature, this.cancelled = false});
  final String? paymentId, orderId, signature;
  final bool cancelled;
}

abstract interface class RazorpayCheckoutDriver {
  Future<RazorpayCallback> open(Map<String, dynamic> options);
  void dispose();
}

class RazorpaySdkDriver implements RazorpayCheckoutDriver {
  Razorpay? _sdk;
  Completer<RazorpayCallback>? _pending;
  String? _order;
  void _finish(RazorpayCallback value) {
    if (_pending?.isCompleted == false) _pending!.complete(value);
  }

  @override
  Future<RazorpayCallback> open(Map<String, dynamic> options) async {
    if (_pending != null) {
      throw const PaymentFailure('Checkout is already open.');
    }
    _order = options['order_id'] as String;
    _pending = Completer<RazorpayCallback>();
    runZonedGuarded(() {
      if (_sdk == null) {
        _sdk = Razorpay();
        _sdk!.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) {
          if (r.orderId == _order) {
            _finish(RazorpayCallback(
                paymentId: r.paymentId,
                orderId: r.orderId,
                signature: r.signature));
          }
        });
        _sdk!.on(
            Razorpay.EVENT_PAYMENT_ERROR,
            (PaymentFailureResponse r) => _finish(RazorpayCallback(
                cancelled: r.code == Razorpay.PAYMENT_CANCELLED)));
        _sdk!.on(Razorpay.EVENT_EXTERNAL_WALLET,
            (_) => _finish(const RazorpayCallback()));
      }
      _sdk!.open(options);
    }, (_, __) => _finish(const RazorpayCallback()));
    try {
      return await _pending!.future.timeout(const Duration(minutes: 10),
          onTimeout: () => const RazorpayCallback());
    } finally {
      _pending = null;
      _order = null;
    }
  }

  @override
  void dispose() {
    _finish(const RazorpayCallback());
    _sdk?.clear();
  }
}

typedef RazorpayEndpoint = Future<Map<String, dynamic>> Function(
    Map<String, Object?> body);

class RazorpayTestReceipt {
  const RazorpayTestReceipt(this.id, this.amountPaise, this.status,
      this.createdAt, this.providerPaymentId);
  final String id, status;
  final String? providerPaymentId;
  final int amountPaise;
  final DateTime createdAt;
}

/// Native checkout receives only the public test Key ID. All confirmation comes
/// from an authenticated server fetch; sandbox receipts never become fuel claims.
class RazorpayPaymentService implements CheckoutPaymentService {
  RazorpayPaymentService(
      {required this.invoke, required this.driver, this.supported = true});
  factory RazorpayPaymentService.hosted(
      SupabaseSession session, RazorpayCheckoutDriver driver) {
    return RazorpayPaymentService(
        driver: driver,
        supported: !kIsWeb &&
            [TargetPlatform.android, TargetPlatform.iOS]
                .contains(defaultTargetPlatform),
        invoke: (body) async {
          final uid = session.uid;
          final token =
              await supabaseAccessToken(session.auth, expectedUserId: uid);
          if (token == null) {
            throw const PaymentFailure('Sign in before checkout.');
          }
          try {
            final response = await session.db.functions
                .invoke('razorpay-payments', body: body, headers: {
              'Authorization': 'Bearer $token'
            }).timeout(const Duration(seconds: 45));
            session.uid; // Reject responses from a previous signed-in account.
            if (response.status != 200 || response.data is! Map) {
              throw const PaymentFailure('Payment service is unavailable.');
            }
            return Map<String, dynamic>.from(response.data as Map);
          } on PaymentFailure {
            rethrow;
          } catch (_) {
            throw const PaymentFailure(
                'Unable to confirm checkout. Check your connection and payment status before retrying.');
          }
        });
  }
  final RazorpayEndpoint invoke;
  final RazorpayCheckoutDriver driver;
  final bool supported;
  final _checkouts = <String, Map<String, dynamic>>{};
  @override
  bool get available => supported;
  @override
  bool get requiresFuelContext => false;

  PaymentResult? _decode(Map<String, dynamic> data) {
    final r = data['payment'];
    if (r == null) return null;
    if (r is! Map ||
        r['testOnly'] != true ||
        r['currency'] != 'INR' ||
        r['keyId'] is! String ||
        !RegExp(r'^rzp_test_[A-Za-z0-9]+$').hasMatch(r['keyId'] as String) ||
        r['paymentId'] is! String ||
        !RegExp(r'^[0-9a-f-]{36}$', caseSensitive: false)
            .hasMatch(r['paymentId'] as String) ||
        r['amountPaise'] is! int ||
        r['amountPaise'] < 100 ||
        r['amountPaise'] > 10000 ||
        ![
          'creating',
          'created',
          'authorized',
          'captured',
          'cancelled',
          'refunded'
        ].contains(r['status']) ||
        (r['orderId'] != null &&
            !RegExp(r'^order_[A-Za-z0-9]+$')
                .hasMatch(r['orderId'] as String)) ||
        (r['status'] == 'captured' &&
            (r['providerPaymentId'] is! String ||
                !RegExp(r'^pay_[A-Za-z0-9]+$')
                    .hasMatch(r['providerPaymentId'] as String)))) {
      throw const PaymentFailure(
          'Invalid payment confirmation. Please check status.');
    }
    if (_checkouts.length >= 40) _checkouts.remove(_checkouts.keys.first);
    _checkouts[r['paymentId'] as String] = Map<String, dynamic>.from(r);
    final pending = ['creating', 'created', 'authorized'].contains(r['status']);
    return PaymentResult(
        succeeded: r['status'] == 'captured',
        pending: pending,
        testOnly: true,
        provider: 'razorpay_test',
        paymentId: r['paymentId'] as String,
        providerReference: (r['providerPaymentId'] ?? r['orderId']) as String?,
        payeeName: 'Fuel Stat · Razorpay Test Mode',
        request: PaymentRequest(
            id: r['paymentId'] as String,
            vehicleId: '',
            stationId: '',
            amountPaise: r['amountPaise'] as int,
            method: PaymentMethod.values.firstWhere(
                (m) => m.name == r['method'],
                orElse: () => PaymentMethod.other)),
        message: switch (r['status']) {
          'captured' =>
            'Test payment verified by Razorpay. No real money, fuel or points were issued.',
          'authorized' =>
            'Payment is authorized. Waiting for Razorpay capture; check status.',
          'refunded' => 'A refund was recorded for this test payment.',
          'cancelled' => 'Test checkout closed. You can start another test.',
          'creating' =>
            'Your test order is being prepared. Check status before retrying.',
          _ =>
            'Your test checkout is saved. Continue checkout or check status.',
        });
  }

  Future<PaymentResult> _open(PaymentResult result) async {
    final checkout = _checkouts[result.paymentId];
    final order = checkout?['orderId'];
    if (!result.pending || order == null) return result;
    final reply = await driver.open({
      'key': checkout!['keyId'],
      'order_id': order,
      'amount': result.request!.amountPaise,
      'currency': 'INR',
      'name': 'Fuel Stat',
      'description': 'Fuel Stat sandbox checkout',
      'theme': {'color': '#0C5A4A'},
      'retry': {'enabled': true, 'max_count': 2},
    });
    if (reply.paymentId != null &&
        reply.orderId != null &&
        reply.signature != null) {
      return _decode(await invoke({
        'action': 'verify',
        'paymentId': result.paymentId,
        'providerPaymentId': reply.paymentId,
        'orderId': reply.orderId,
        'signature': reply.signature
      }))!;
    }
    // Cancellation closes an intent only after the backend checks for capture.
    return _decode(await invoke({
      'action': reply.cancelled ? 'cancel' : 'status',
      'paymentId': result.paymentId
    }))!;
  }

  @override
  Future<PaymentResult> pay(PaymentRequest request) async {
    if (!supported) {
      throw const PaymentFailure(
          'Razorpay checkout is available on Android and iOS.');
    }
    final result = _decode(await invoke({
      'action': 'create',
      'id': request.id,
      'amountPaise': request.amountPaise,
      'method': request.method.name,
      'purpose': 'fuel_test'
    }))!;
    if (result.request!.amountPaise != request.amountPaise) return result;
    return _open(result);
  }

  Future<PaymentResult> resume(String id) async => _open(await check(id));
  @override
  Future<PaymentResult?> restore() async =>
      _decode(await invoke({'action': 'restore'}));
  @override
  Future<PaymentResult> check(String paymentId) async =>
      _decode(await invoke({'action': 'status', 'paymentId': paymentId}))!;
  Future<List<RazorpayTestReceipt>> history() async {
    final response = await invoke({'action': 'history'});
    final rows = response['payments'];
    if (rows is! List) {
      throw const PaymentFailure('Receipt history is unavailable.');
    }
    return rows.map((r) {
      _decode({'payment': r});
      return RazorpayTestReceipt(
          r['paymentId'] as String,
          r['amountPaise'] as int,
          r['status'] as String,
          DateTime.parse(r['createdAt'] as String),
          r['providerPaymentId'] as String?);
    }).toList();
  }
}
