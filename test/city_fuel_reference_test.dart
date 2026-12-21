import 'dart:convert';
import 'dart:ui' as ui;
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/stations/city_fuel_reference.dart';
import 'package:ev_stat/features/stations/city_price_source.dart';
import 'package:ev_stat/features/stations/station_discovery.dart';
import 'package:ev_stat/features/stations/station_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mappls_gl/mappls_gl.dart' show MapplsStyle;

final _today = DateTime.utc(2026, 12, 21, 8);
final _source = Uri.parse(
    'https://www.hindustantimes.com/fuel-prices/petrol-city-bangalore');
String page(
        {String city = 'bangalore',
        String state = 'karnataka',
        String fuel = 'petrol',
        String date = '2026-12-21',
        Object price = '103.45',
        String? pageCity,
        String from = 'city'}) =>
    '<script id="__NEXT_DATA__" type="application/json">${jsonEncode({
          'props': {
            'pageProps': {
              'fuelType': fuel, 'area': pageCity ?? city, 'from': from,
              'currentDayData': [
                {
                  'city': city,
                  'state': state,
                  'displayName': city,
                  'price': price,
                  'date': date
                }
              ],
              // A neighbouring city's or historical price must never be a fallback.
              'areaRes': [
                {'city': 'pune', 'price': '100.00', 'date': date}
              ]
            }
          }
        })}</script>';

const _pump = FuelStation(
    id: 'mappls:ABC123',
    name: 'Indian Oil Petrol Pump',
    brand: 'Petrol pump',
    area: 'Hosur Road, Bommanahalli, Bengaluru, Karnataka, 560068',
    distanceKm: 0,
    petrolPrice: 0,
    dieselPrice: 0,
    isPartner: false,
    rating: 0,
    source: StationSource.mappls,
    mapplsPin: 'ABC123',
    latitude: 12.97,
    longitude: 77.59);

CityFuelReference quote(FuelType fuel, {double price = 103.45}) =>
    CityFuelReference(
        city: 'Bangalore',
        regionState: 'Karnataka',
        fuelType: fuel,
        price: price,
        asOf: DateTime.utc(2026, 12, 21),
        sourceUrl: _source.toString());

class FakeCityPrices implements CityPriceSource {
  final calls = <(String, String, FuelType)>[];
  @override
  Future<CityFuelReference?> fetch(
      String city, String state, FuelType fuel) async {
    calls.add((city, state, fuel));
    return quote(fuel);
  }
}

void main() {
  test('reference parser checks city, state, fuel, date and provenance', () {
    final result = parsePublishedCityPrice(page(),
        city: 'Bengaluru',
        regionState: 'Karnataka',
        fuel: FuelType.petrol,
        source: _source,
        now: _today);
    expect(result!.price, 103.45);
    expect(result.asOf, DateTime.utc(2026, 12, 21));
    expect(result.sourceUrl, _source.toString());
    expect(result.sourceName, 'Hindustan Times');
  });

  test(
      'wrong cities, states, fuels and state-level pages cannot populate a pump',
      () {
    for (final html in [
      page(city: 'pune'),
      page(state: 'maharashtra'),
      page(fuel: 'diesel'),
      page(pageCity: 'pune'),
      page(from: 'state')
    ]) {
      expect(
          parsePublishedCityPrice(html,
              city: 'bangalore',
              regionState: 'karnataka',
              fuel: FuelType.petrol,
              source: _source,
              now: _today),
          isNull);
    }
  });

  test('old, future, invalid and implausible values do not become prices', () {
    for (final html in [
      page(date: '2026-12-17'),
      page(date: '2026-12-22'),
      page(date: '2026-02-31'),
      page(price: 'NaN'),
      page(price: 0),
      page(price: 999),
      '<html>Price unavailable, please sign in</html>'
    ]) {
      expect(
          parsePublishedCityPrice(html,
              city: 'bangalore',
              regionState: 'karnataka',
              fuel: FuelType.petrol,
              source: _source,
              now: _today),
          isNull);
    }
  });

  test(
      'the source date remains explicit, including previous-day and India-midnight quotes',
      () {
    final result = parsePublishedCityPrice(page(date: '2026-12-20'),
        city: 'bangalore',
        regionState: 'karnataka',
        fuel: FuelType.petrol,
        source: _source,
        now: _today);
    expect(result!.asOf.day, 20);
    expect(cityReferenceDescription(result), contains('2026-12-20'));
    expect(
        parsePublishedCityPrice(page(),
            city: 'bangalore',
            regionState: 'karnataka',
            fuel: FuelType.petrol,
            source: _source,
            now: DateTime.utc(2026, 12, 20, 20)),
        isNotNull);
  });

  test(
      'same-city requests are deduplicated/cached, then refreshed after expiry',
      () async {
    var calls = 0;
    var now = _today;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.host, 'www.hindustantimes.com');
      expect(request.url.query,
          isEmpty); // No coordinates, pump IDs or credentials.
      expect(request.url.path, '/fuel-prices/petrol-city-bangalore');
      return http.Response(page(), 200);
    });
    addTearDown(client.close);
    final reader = PublishedCityPriceSource(client, now: () => now);
    final results = await Future.wait(List.generate(
        20, (_) => reader.fetch('Bengaluru', 'Karnataka', FuelType.petrol)));
    expect(calls, 1);
    expect(results.every((q) => q?.price == 103.45), isTrue);
    await reader.fetch('Bangalore', 'Karnataka', FuelType.petrol);
    expect(calls, 1);
    now = now.add(const Duration(hours: 2));
    await reader.fetch('Bangalore', 'Karnataka', FuelType.petrol);
    expect(calls, 2);
  });

  test(
      'HTTP errors never supply a quote and can recover after the retry cache expires',
      () async {
    var calls = 0;
    var now = _today;
    final client = MockClient((_) async => ++calls == 1
        ? http.Response('Forbidden', 403)
        : http.Response(page(), 200));
    addTearDown(client.close);
    final reader = PublishedCityPriceSource(client, now: () => now);
    expect(
        await reader.fetch('Bengaluru', 'Karnataka', FuelType.petrol), isNull);
    now = now.add(const Duration(minutes: 3));
    expect(await reader.fetch('Bengaluru', 'Karnataka', FuelType.petrol),
        isNotNull);
    expect(calls, 2);
  });

  test(
      'city is resolved from the real address without treating a landmark as a city',
      () {
    expect(stationReferenceCity(_pump),
        (city: 'bangalore', regionState: 'karnataka'));
    const unknown = FuelStation(
        id: 'unknown',
        name: 'Pump',
        brand: 'Pump',
        area: 'Landmark Road, 560068',
        distanceKm: 0,
        petrolPrice: 0,
        dieselPrice: 0,
        isPartner: false,
        rating: 0);
    expect(stationReferenceCity(unknown), isNull);
  });

  test(
      'city reference enriches display only; it cannot price a payment or grant partner status',
      () async {
    final fake = FakeCityPrices();
    final container = ProviderContainer(overrides: [
      stationDirectoryProvider.overrideWithValue(const [_pump]),
      displayStationsProvider.overrideWithValue(const [_pump]),
      cityPriceSourceProvider.overrideWithValue(fake),
    ]);
    addTearDown(container.dispose);
    final sub = container.listen(pricedStationDirectoryProvider, (_, __) {});
    addTearDown(sub.close);
    container.read(pricedStationDirectoryProvider);
    await container.read(cityFuelReferenceProvider((
      city: 'bangalore',
      regionState: 'karnataka',
      fuel: FuelType.petrol
    )).future);
    await container.read(cityFuelReferenceProvider((
      city: 'bangalore',
      regionState: 'karnataka',
      fuel: FuelType.diesel
    )).future);
    final station = container.read(pricedStationDirectoryProvider).single;
    expect(stationPriceLabel(station, FuelType.petrol), '≈₹103.45');
    expect(stationPriceValue(station, FuelType.diesel), '≈₹103.45');
    expect(
        station.priceFor(FuelType.petrol), 0); // Business price remains absent.
    expect(station.isPartner, isFalse);
    expect(fake.calls, hasLength(2));
    expect(
        container
            .read(displayStationsProvider)
            .any((s) => s.petrolReference != null),
        isFalse);
  });

  test('a supplied pump price overrides the city reference', () {
    final reference = quote(FuelType.petrol);
    final station = FuelStation(
        id: 'partner',
        name: 'Partner',
        brand: 'Brand',
        area: '',
        distanceKm: 0,
        petrolPrice: 107.25,
        dieselPrice: 0,
        isPartner: true,
        rating: 0,
        petrolReference: reference);
    expect(stationPriceLabel(station, FuelType.petrol), '₹107.25');
    expect(stationUsesCityReference(station, FuelType.petrol), isFalse);
    expect(station.priceFor(FuelType.petrol), 107.25);
  });

  test(
      'price-marker rasters retain readable logical height at high phone density',
      () async {
    final station = _pump.withReferences(quote(FuelType.petrol), null);
    final small = await ui.instantiateImageCodec(
        await stationMarkerImage(station, FuelType.petrol, pixelRatio: 1));
    final large = await ui.instantiateImageCodec(
        await stationMarkerImage(station, FuelType.petrol, pixelRatio: 3));
    final a = (await small.getNextFrame()).image,
        b = (await large.getNextFrame()).image;
    expect(a.height, greaterThanOrEqualTo(48));
    expect(b.height, a.height * 3);
    expect((b.width - a.width * 3).abs(), lessThanOrEqualTo(2));
    expect(stationMarkerBrand(station).key, 'io');
    a.dispose();
    b.dispose();
    small.dispose();
    large.dispose();
  });

  test(
      'night styling uses only an offered night style and keeps a day-only app usable',
      () {
    expect(
        stationNightStyle([MapplsStyle(name: 'standard', displayName: 'Day')]),
        isNull);
    expect(
        stationNightStyle(
            [MapplsStyle(name: 'licensed-night', displayName: 'Night')]),
        'licensed-night');
  });
}
