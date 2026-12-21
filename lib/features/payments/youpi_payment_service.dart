import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../backend/repositories/supabase_repositories.dart';
import '../../core/config/supabase_config.dart';
import 'payment_service.dart';

/// Credentials and payment confirmation remain in the Supabase Edge Functions.
/// This personal-account experiment never submits a fuel/reward claim.
class YoupiPaymentService implements CheckoutPaymentService {
  YoupiPaymentService(this.session, {this.localFunctions, this.localBridge});
  final SupabaseSession session;
  final FunctionsClient? localFunctions;
  final Uri? localBridge;
  @override
  bool get available => true;
  @override
  bool get requiresFuelContext => localBridge == null;

  String get _connectionMessage => localBridge == null
      ? 'Unable to reach YouPI. Check your connection and try again.'
      : 'Cannot reach the local gateway. Connect your phone to the PC with USB debugging and forward ports 7100 and 7000, then retry.';

  Future<PaymentResult?> _invoke(Map<String, Object?> body) async {
    final uid = session.uid;
    final token = await supabaseAccessToken(session.auth, expectedUserId: uid);
    if (token == null) throw StateError('Sign in before paying');
    late final FunctionResponse response;
    try {
      response = await (localFunctions ?? session.db.functions)
          .invoke('youpi-payments', body: body, headers: {
        'Authorization': 'Bearer $token'
      }).timeout(Duration(seconds: localBridge == null ? 40 : 15));
    } on FunctionException catch (error) {
      final details = error.details;
      if (error.status == 401) {
        throw const PaymentFailure(
            'Your session expired. Sign in again before paying.');
      }
      if (error.status == 403) {
        throw const PaymentFailure(
            'Sign in with the email enabled for this payment test.');
      }
      if (details is Map && details['error'] is String) {
        throw PaymentFailure(details['error'] as String);
      }
      throw PaymentFailure(_connectionMessage);
    } catch (_) {
      throw PaymentFailure(_connectionMessage);
    }
    session.uid;
    final data = response.data;
    if (response.status != 200 || data is! Map) {
      throw StateError('Payment service unavailable');
    }
    final row = data['payment'];
    if (row == null) return null;
    if (row is! Map || row['testOnly'] != true || row['paymentId'] is! String) {
      throw StateError('Invalid payment response');
    }
    final status = row['status'];
    if (!['created', 'processing', 'succeeded', 'failed'].contains(status)) {
      throw StateError('Invalid payment status');
    }
    var checkout = row['checkoutUrl'] as String?;
    if (checkout != null) {
      final uri = Uri.tryParse(checkout);
      if (uri == null ||
          (uri.scheme != 'https' &&
              !(kDebugMode &&
                  localBridge != null &&
                  uri.scheme == 'http' &&
                  ['localhost', '127.0.0.1'].contains(uri.host))) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          !uri.path.startsWith('/checkout/')) {
        throw StateError('Invalid checkout URL');
      }
      if (kDebugMode && localBridge != null && uri.scheme == 'http') {
        checkout = uri.replace(host: localBridge!.host).toString();
      }
    }
    return PaymentResult(
        succeeded: status == 'succeeded',
        pending: status == 'created' || status == 'processing',
        testOnly: true,
        provider: 'youpi',
        paymentId: row['paymentId'] as String,
        providerReference: (row['utr'] ?? row['providerReference']) as String?,
        checkoutUrl: checkout,
        payeeName: row['payeeName'] as String?,
        upiId: row['upiId'] as String?,
        request: PaymentRequest(
            id: row['paymentId'] as String,
            vehicleId: row['vehicleId'] as String,
            stationId: row['stationId'] as String,
            amountPaise: row['amountPaise'] as int,
            method: PaymentMethod.upi),
        message: status == 'succeeded'
            ? 'Test payment confirmed by the gateway. No fuel or rewards were added.'
            : status == 'failed'
                ? 'Checkout ended without a confirmed payment. Check your bank before retrying.'
                : 'Complete UPI checkout, then check payment status here. A bank alert may take time.');
  }

  @override
  Future<PaymentResult> pay(PaymentRequest request) async {
    if (request.method != PaymentMethod.upi) {
      throw ArgumentError('YouPI test checkout supports UPI only');
    }
    return (await _invoke({
      'action': 'create',
      'id': request.id,
      'vehicleId': request.vehicleId,
      'stationId': request.stationId,
      'amountPaise': request.amountPaise,
      'method': 'upi'
    }))!;
  }

  @override
  Future<PaymentResult?> restore() => _invoke({'action': 'restore'});

  @override
  Future<PaymentResult> check(String paymentId) async =>
      (await _invoke({'action': 'status', 'paymentId': paymentId}))!;
}
