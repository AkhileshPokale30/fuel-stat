// Read-only live check of the same public-price reader used in the Android app.
import 'package:ev_stat/features/stations/city_price_source.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:http/http.dart' as http;
import 'dart:io';

Future<void> main() async {
  final client = http.Client();
  try {
    final reader = PublishedCityPriceSource(client);
    for (final fuel in FuelType.values) {
      final quote = await reader.fetch('Bengaluru', 'Karnataka', fuel);
      if (quote == null) {
        throw StateError('Published ${fuel.name} reference unavailable');
      }
      stdout.writeln(
          '${quote.city} ${fuel.name}: ${quote.price.toStringAsFixed(2)} INR/L; '
          'as of ${quote.asOf.toIso8601String().substring(0, 10)}; ${quote.sourceName}');
    }
  } finally {
    client.close();
  }
}
