import 'dart:math';

class RedemptionFailure implements Exception {
  const RedemptionFailure(this.message);
  final String message;
}

String newRedemptionRequestId() {
  final random = Random.secure();
  return List.generate(
      24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
