// Public price-source probe; no device GPS, accounts or credentials are used.
// dart run tools/shell_price_probe.dart
import 'dart:io';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/stations/shell_price_source.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final client = http.Client();
  try {
    final source = ShellPriceSource(client);
    for (final fuel in FuelType.values) {
      final quote = await source.fetch('Bengaluru', 'Karnataka', fuel);
      if (quote == null) {
        throw StateError('Shell published reference unavailable');
      }
      stdout.writeln(
          'Shell Bengaluru ${fuel.name}: INR ${quote.price.toStringAsFixed(2)}/L; '
          'published effective ${quote.asOf.toIso8601String().substring(0, 10)}; '
          'indicative, not verified today.');
    }
  } finally {
    client.close();
  }
}
