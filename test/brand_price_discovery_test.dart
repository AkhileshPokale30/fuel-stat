import 'dart:async';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/stations/city_fuel_reference.dart';
import 'package:ev_stat/features/stations/city_price_source.dart';
import 'package:ev_stat/features/stations/official_price_sources.dart';
import 'package:ev_stat/features/stations/shell_price_source.dart';
import 'package:ev_stat/features/stations/station_discovery.dart';
import 'package:ev_stat/features/stations/station_map.dart';
import 'package:ev_stat/features/stations/stations_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mappls_gl/mappls_gl.dart';

final now = DateTime.utc(2026, 12, 21, 8);
const asset = 'https://www.shell.in/prices/version-1/india-price-update.xlsx';
FuelStation pump(String name, {String pin = 'ABC123'}) => FuelStation(
    id: 'mappls:$pin',
    name: name,
    brand: 'Petrol pump',
    area: 'Bengaluru, Karnataka',
    distanceKm: 0,
    petrolPrice: 0,
    dieselPrice: 0,
    isPartner: false,
    rating: 0,
    source: StationSource.mappls,
    mapplsPin: pin,
    city: 'Bengaluru',
    regionState: 'Karnataka',
    latitude: 12.97,
    longitude: 77.59);

List<int> workbook(
    {String effective = '26 May 2026',
    String petrolHeader = 'ULP',
    String petrolPrice = '127.87'}) {
  final zip = Archive();
  void part(String name, String value) =>
      zip.addFile(ArchiveFile.bytes(name, utf8.encode(value)));
  part('docProps/core.xml',
      '<core><description>Prices are effective from $effective</description></core>');
  // Deliberately reordered columns, with the premium price first.
  part('xl/sharedStrings.xml',
      '<sst><si><t>City</t></si><si><t>SVPM</t></si><si><t>HSD</t></si><si><t>$petrolHeader</t></si><si><t>Bangalore</t></si></sst>');
  part(
      'xl/worksheets/sheet1.xml',
      '<worksheet><sheetData><row>'
          '<c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c><c r="D1" t="s"><v>3</v></c></row><row>'
          '<c r="A2" t="s"><v>4</v></c><c r="B2"><v>137.87</v></c><c r="C2"><v>131.54</v></c><c r="D2"><v>$petrolPrice</v></c></row>'
          '</sheetData></worksheet>');
  return ZipEncoder().encode(zip);
}

class GeneralPrices implements CityPriceSource {
  int calls = 0;
  @override
  Future<CityFuelReference?> fetch(
      String city, String regionState, FuelType fuel) async {
    calls++;
    return CityFuelReference(
        city: city,
        regionState: regionState,
        fuelType: fuel,
        price: 110.93,
        asOf: now,
        sourceUrl: 'https://www.hindustantimes.com/');
  }
}

class PendingDiscovery implements StationDiscoveryRepository {
  final result = Completer<StationDiscoveryPage>();
  @override
  Future<StationDiscoveryPage> nearby(StationSearchArea area, int page) =>
      result.future;
  @override
  Future<StationSearchArea> findArea(String query) async =>
      const StationSearchArea(12.97, 77.59);
}

void main() {
  test(
      'Shell workbook reads regular grades by header, preserving brand and old effective date',
      () {
    final book = parseShellPriceWorkbook(workbook(), now: now);
    final petrol = book['bangalore']![FuelType.petrol]!;
    expect(petrol.price, 127.87);
    expect(book['bangalore']![FuelType.diesel]!.price, 131.54);
    expect(petrol.asOf, DateTime.utc(2026, 5, 26));
    expect(petrol.brandKey, 'shell');
    expect(petrol.grade, contains('ULP'));
    expect(cityReferenceDescription(petrol),
        contains('not a verified price today'));
    expect(cityReferenceDescription(petrol), contains('2026-05-26'));
  });

  test(
      'future, impossible, ancient, missing-grade and malformed workbooks fail closed',
      () {
    for (final bytes in [
      workbook(effective: '22 December 2026'),
      workbook(effective: '31 February 2026'),
      workbook(effective: '20 December 2024'),
      workbook(petrolHeader: 'SVPD'),
      utf8.encode('not a workbook')
    ]) {
      expect(parseShellPriceWorkbook(bytes, now: now), isEmpty);
    }
    expect(
        parseShellPriceWorkbook(workbook(petrolPrice: 'NaN'),
                now: now)['bangalore']!
            .containsKey(FuelType.petrol),
        isFalse);
  });

  test('only a unique HTTPS workbook on the official Shell host is accepted',
      () {
    expect(
        shellWorkbookUri({
          'links': [
            {'value': asset}
          ]
        }).toString(),
        asset);
    for (final link in [
      'http://www.shell.in/a/india-price-update.xlsx',
      'https://www.shell.in.evil.example/a/india-price-update.xlsx',
      'https://user@www.shell.in/a/india-price-update.xlsx'
    ]) {
      expect(
          shellWorkbookUri({
            'links': [link]
          }),
          isNull);
    }
    expect(
        shellWorkbookUri([asset, asset.replaceFirst('version-1', 'version-2')]),
        isNull);
  });

  test(
      'Shell requests deduplicate across fuels and reject another state or missing city',
      () async {
    final calls = <Uri>[];
    final client = MockClient((request) async {
      calls.add(request.url);
      return request.url.toString() == shellPriceModel
          ? http.Response(
              jsonEncode({
                'links': [
                  {'value': asset}
                ]
              }),
              200)
          : http.Response.bytes(workbook(), 200);
    });
    addTearDown(client.close);
    final source = ShellPriceSource(client, now: () => now);
    final quotes = await Future.wait(FuelType.values
        .map((fuel) => source.fetch('Bengaluru', 'Karnataka', fuel)));
    expect(quotes.every((q) => q != null), isTrue);
    expect(calls, [Uri.parse(shellPriceModel), Uri.parse(asset)]);
    expect(
        await source.fetch('Bangalore', 'Tamil Nadu', FuelType.petrol), isNull);
    expect(
        await source.fetch('Other city', 'Karnataka', FuelType.petrol), isNull);
    expect(calls.every((u) => u.query.isEmpty), isTrue);
  });

  test(
      'Shell failures stay unavailable and retry after the short failure cache',
      () async {
    var clock = now, fail = true, calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (fail) return http.Response('Unavailable', 503);
      return request.url.toString() == shellPriceModel
          ? http.Response(jsonEncode({'url': asset}), 200)
          : http.Response.bytes(workbook(), 200);
    });
    addTearDown(client.close);
    final source = ShellPriceSource(client, now: () => clock);
    expect(
        await source.fetch('Bangalore', 'Karnataka', FuelType.petrol), isNull);
    expect(
        await source.fetch('Bangalore', 'Karnataka', FuelType.diesel), isNull);
    expect(calls, 1);
    fail = false;
    clock = now.add(const Duration(minutes: 3));
    expect(
        (await source.fetch('Bangalore', 'Karnataka', FuelType.petrol))!.price,
        127.87);
  });

  test(
      'generic city prices never appear as private-brand or unknown-brand prices',
      () {
    final quote = CityFuelReference(
        city: 'Bangalore',
        regionState: 'Karnataka',
        fuelType: FuelType.petrol,
        price: 110.93,
        asOf: now,
        sourceUrl: 'https://example.com');
    for (final name in [
      'Shell Petrol Pump',
      'Nayara Petrol Pump',
      'Essar Petrol Pump',
      'Jio-bp Petrol Pump',
      'Reliance Petrol Pump',
      'Unknown Petrol Pump'
    ]) {
      final station = pump(name).withReferences(quote, null);
      expect(stationPriceValue(station, FuelType.petrol), 'Not available');
      expect(stationUsesCityReference(station, FuelType.petrol), isFalse);
    }
    expect(
        stationPriceValue(
            pump('Indian Oil Petrol Pump').withReferences(quote, null),
            FuelType.petrol),
        '≈₹110.93');
    final shellQuote = parseShellPriceWorkbook(workbook(),
        now: now)['bangalore']![FuelType.petrol]!;
    expect(
        stationPriceValue(
            pump('Shell Petrol Pump').withReferences(shellQuote, null),
            FuelType.petrol),
        '≈₹127.87');
    expect(
        stationPriceValue(
            pump('Bharat Petroleum Petrol Pump')
                .withReferences(shellQuote, null),
            FuelType.petrol),
        'Not available');
  });

  test(
      'directory fetches Shell separately and does not request generic references for Nayara',
      () async {
    final general = GeneralPrices();
    final client = MockClient((request) async =>
        request.url.toString() == shellPriceModel
            ? http.Response(jsonEncode({'url': asset}), 200)
            : http.Response.bytes(workbook(), 200));
    addTearDown(client.close);
    final container = ProviderContainer(overrides: [
      stationDirectoryProvider.overrideWithValue([
        pump('Nayara Petrol Pump'),
        pump('Shell Petrol Pump', pin: 'DEF456')
      ]),
      cityPriceSourceProvider.overrideWithValue(general),
      shellPriceSourceProvider
          .overrideWithValue(ShellPriceSource(client, now: () => now)),
    ]);
    addTearDown(container.dispose);
    final sub = container.listen(pricedStationDirectoryProvider, (_, __) {});
    addTearDown(sub.close);
    await container.read(shellFuelReferenceProvider((
      city: 'bangalore',
      regionState: 'karnataka',
      fuel: FuelType.petrol
    )).future);
    final directory = container.read(pricedStationDirectoryProvider);
    expect(general.calls, 0);
    expect(directory.first.petrolReference, isNull);
    expect(directory.last.petrolReference!.price, 127.87);
    expect(directory.last.petrolPrice,
        0); // No display quote becomes a payment price.
  });

  test('Nayara and legacy Essar names get the Nayara logo and official source',
      () {
    for (final name in ['Nayara Petrol Pump', 'Essar Petrol Pump']) {
      expect(stationMarkerBrand(pump(name)).key, 'nayara');
      expect(stationCanUseGeneralCityPrice(pump(name)), isFalse);
    }
    expect(officialPricePages['nayara'], contains('nayaraenergy.com'));
  });

  test(
      'brand search supplements category results, deduplicates and retains the category cursor',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final queries = <MapplsNearby>[];
    final repo = MapplsStationDiscovery(
        enabled: true,
        nearbyCall: (query) async {
          queries.add(query);
          return NearbyResponse.fromMap({
            'suggestedLocations': [
              {
                'mapplsPin': query.keyword == 'TRNPMP' ? 'ABC123' : 'DEF456',
                'placeName': query.keyword == 'TRNPMP'
                    ? 'Indian Oil Petrol Pump'
                    : 'Nayara Petrol Pump',
                'latitude': 12.97,
                'longitude': 77.59
              }
            ],
            'pageInfo': {
              'totalPages': query.keyword == 'TRNPMP' ? 3 : 1,
              'totalHits': query.keyword == 'TRNPMP' ? 50 : 1
            }
          });
        });
    final page = await repo.nearby(const StationSearchArea(12.97, 77.59), 1);
    expect(page.stations, hasLength(2));
    expect(page.hasMore, isTrue);
    expect(page.totalHits, 50);
    expect(queries.map((q) => q.keyword),
        containsAll(['TRNPMP', 'Nayara petrol pump', 'Essar petrol pump']));
    await repo.nearby(const StationSearchArea(12.97, 77.59), 2);
    expect(queries, hasLength(4));
    expect(queries.last.keyword, 'TRNPMP');
    expect(
        page.stations.every((s) => !s.isPartner && s.petrolPrice == 0), isTrue);
  });

  test('base-map place detail must identify a pump and match the tapped PIN',
      () {
    PlaceDetailResponse detail(String name, String pin) =>
        PlaceDetailResponse.fromMap({
          'mapplsPin': pin,
          'placeName': name,
          'type': 'POI',
          'latitude': 12.97,
          'longitude': 77.59,
          'address': 'Electronic City, Bengaluru, Karnataka',
          'city': 'Bengaluru',
          'state': 'Karnataka'
        });
    final station = stationFromPlaceDetail(
        detail('Nayara Petrol Pump', 'ABC123'), 'ABC123')!;
    expect(station.name, 'Nayara Petrol Pump');
    expect(station.isPartner, isFalse);
    expect(station.petrolPrice, 0);
    expect(stationFromPlaceDetail(detail('Nayara office', 'ABC123'), 'ABC123'),
        isNull);
    expect(
        stationFromPlaceDetail(
            detail('Nayara Petrol Pump', 'DEF456'), 'ABC123'),
        isNull);
  });

  test(
      'a tapped pump survives the pending area response and resets on a new area',
      () async {
    final repository = PendingDiscovery();
    final controller = StationDiscoveryController(repository);
    addTearDown(controller.dispose);
    final pending =
        controller.searchArea(const StationSearchArea(12.97, 77.59));
    controller.rememberStation(pump('Nayara Petrol Pump'));
    repository.result.complete(
        StationDiscoveryPage([pump('Indian Oil Petrol Pump', pin: 'DEF456')]));
    await pending;
    expect(controller.state.stations, hasLength(2));
    await controller.searchArea(const StationSearchArea(13.1, 77.6));
    expect(controller.state.stations, hasLength(1));
  });

  testWidgets(
      'unlisted base-map Nayara tap adds the real pump and opens navigation',
      (tester) async {
    StationMapRequest? map;
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      stationPlaceLookupProvider.overrideWithValue(
          (pin) async => pump('Nayara Petrol Pump', pin: pin)),
      stationMapBuilderProvider.overrideWithValue((request) {
        map = request;
        return const SizedBox.expand();
      }),
    ], child: const MaterialApp(home: StationsPage())));
    await tester.pumpAndSettle();
    final pending = map!.onUnlistedPlace!('ABC123');
    await tester.pumpAndSettle();
    expect(find.text('Nayara Petrol Pump'), findsOneWidget);
    expect(find.text('NAVIGATE'), findsOneWidget);
    expect(find.text('Check Nayara Energy official prices'), findsOneWidget);
    expect(find.text('PAY FOR FUEL'), findsNothing);
    expect(
        ProviderScope.containerOf(tester.element(find.byType(StationsPage)))
            .read(stationDiscoveryProvider)
            .stations
            .single
            .mapplsPin,
        'ABC123');
    Navigator.of(tester.element(find.text('Nayara Petrol Pump'))).pop();
    await tester.pumpAndSettle();
    await pending;
    expect(tester.takeException(), isNull);
  });
}
