import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../fuel/fuel_models.dart';

String normalizeFuelCity(String value) {
  final slug = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  return const {
        'bengaluru': 'bangalore',
        'bengaluru-urban': 'bangalore',
        'bangalore-urban': 'bangalore',
        'mumbai': 'mumbai-city',
        'delhi': 'new-delhi',
        'gurugram': 'gurgaon',
        'mysuru': 'mysore',
        'mangaluru': 'mangalore',
        'puducherry': 'pondicherry',
        'tiruchirappalli': 'trichy',
        'kochi': 'ernakulam',
        'thiruvananthapuram': 'trivandrum',
        'belagavi': 'belgaum',
      }[slug] ??
      slug;
}

String normalizeFuelState(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z]+'), '-')
    .replaceAll(RegExp(r'^-|-$'), '');

abstract class CityPriceSource {
  Future<CityFuelReference?> fetch(
      String city, String regionState, FuelType fuel);
}

/// Reads only public city/fuel/date/price facts from the publisher's structured
/// page data. No account, API key, location coordinates or station IDs are sent.
/// A failed/mismatched/stale response produces no quote, never a substitute rate.
class PublishedCityPriceSource implements CityPriceSource {
  PublishedCityPriceSource(this.client, {DateTime Function()? now})
      : now = now ?? DateTime.now;
  final http.Client client;
  final DateTime Function() now;
  final _cache = <String, (DateTime, CityFuelReference?)>{};
  final _pending = <String, Future<CityFuelReference?>>{};

  @override
  Future<CityFuelReference?> fetch(
      String city, String regionState, FuelType fuel) {
    final slug = normalizeFuelCity(city),
        state = normalizeFuelState(regionState);
    if (slug.isEmpty ||
        state.isEmpty ||
        !RegExp(r'^[a-z][a-z-]{1,70}$').hasMatch(slug)) {
      return Future.value(null);
    }
    final key = '$slug|$state|${fuel.name}';
    final cached = _cache[key];
    if (cached != null &&
        now().isBefore(cached.$1) &&
        (cached.$2 == null || _recent(cached.$2!.asOf, now()))) {
      return Future.value(cached.$2);
    }
    return _pending.putIfAbsent(
        key,
        () => Future<CityFuelReference?>(() async {
              CityFuelReference? value;
              try {
                final uri = Uri.https('www.hindustantimes.com',
                    '/fuel-prices/${fuel.name}-city-$slug');
                final request = http.Request('GET', uri);
                final response = await client
                    .send(request)
                    .timeout(const Duration(seconds: 15));
                if (response.statusCode == 200) {
                  final chunks = <int>[];
                  await for (final chunk
                      in response.stream.timeout(const Duration(seconds: 15))) {
                    if (chunks.length + chunk.length > 4000000) {
                      throw const FormatException('Page too large');
                    }
                    chunks.addAll(chunk);
                  }
                  value = parsePublishedCityPrice(utf8.decode(chunks),
                      city: slug,
                      regionState: state,
                      fuel: fuel,
                      source: uri,
                      now: now());
                } else {
                  // Consume the response without using an error page as price data.
                  await response.stream
                      .drain<void>()
                      .timeout(const Duration(seconds: 10));
                }
              } catch (_) {
                value = null;
              }
              if (_cache.length >= 80) _cache.remove(_cache.keys.first);
              _cache[key] = (
                now().add(value == null
                    ? const Duration(minutes: 2)
                    : const Duration(hours: 1)),
                value
              );
              _pending.remove(key);
              return value;
            }));
  }
}

DateTime _indiaDay(DateTime now) {
  final india = now.toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime.utc(india.year, india.month, india.day);
}

bool _recent(DateTime date, DateTime now) {
  final age = _indiaDay(now).difference(date).inDays;
  return age >= 0 && age <= 2;
}

CityFuelReference? parsePublishedCityPrice(String html,
    {required String city,
    required String regionState,
    required FuelType fuel,
    required Uri source,
    required DateTime now}) {
  try {
    final script = RegExp(
            r'<script\b[^>]*\bid=["\x27]__NEXT_DATA__["\x27][^>]*>([\s\S]*?)</script>',
            caseSensitive: false)
        .firstMatch(html)
        ?.group(1);
    if (script == null) return null;
    final root = jsonDecode(script) as Map<String, dynamic>;
    final page = root['props']['pageProps'] as Map<String, dynamic>;
    if (page['fuelType'] != fuel.name ||
        page['from'] != 'city' ||
        normalizeFuelCity(page['area'] as String) != normalizeFuelCity(city)) {
      return null;
    }
    final rows = page['currentDayData'] as List;
    for (final row in rows.whereType<Map>()) {
      if (normalizeFuelCity(row['city'] as String) != normalizeFuelCity(city) ||
          normalizeFuelState(row['state'] as String) !=
              normalizeFuelState(regionState)) {
        continue;
      }
      final price = double.tryParse('${row['price']}');
      final rawDate = row['date'] as String;
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(rawDate)) continue;
      final date = DateTime.parse('${rawDate}T00:00:00Z');
      if (date.toIso8601String().substring(0, 10) != rawDate ||
          !_recent(date, now) ||
          price == null ||
          !price.isFinite ||
          price < 10 ||
          price > 500) {
        continue;
      }
      return CityFuelReference(
          city: row['displayName'] as String? ?? city,
          regionState: row['state'] as String,
          fuelType: fuel,
          price: price,
          asOf: date,
          sourceUrl: source.toString());
    }
  } catch (_) {
    return null;
  }
  return null;
}
