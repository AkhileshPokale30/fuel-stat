import 'package:flutter_test/flutter_test.dart';
import 'package:ev_stat/backend/repositories/redemption_support.dart';

void main() {
  test('cryptographic request IDs satisfy server format and are distinct', () {
    final ids = List.generate(50, (_) => newRedemptionRequestId());
    expect(ids.toSet().length, 50);
    for (final id in ids) {
      expect(RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(id), true);
    }
  });
}
