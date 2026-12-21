import 'dart:async';
import 'dart:ui' as ui;
import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/stations/city_fuel_reference.dart';
import 'package:ev_stat/features/stations/station_brand.dart';
import 'package:ev_stat/features/stations/station_detail_page.dart';
import 'package:ev_stat/features/stations/station_map.dart';
import 'package:ev_stat/features/stations/station_navigation.dart';
import 'package:ev_stat/features/stations/stations_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

FuelStation pump(String name,
        {String brand = 'Petrol pump',
        double? lat = 12.97,
        double? lon = 77.59,
        String? pin = 'ABC123',
        String area = 'Road, Bengaluru'}) =>
    FuelStation(
        id: name,
        name: name,
        brand: brand,
        area: area,
        distanceKm: 0,
        petrolPrice: 104.8,
        dieselPrice: 92.5,
        isPartner: false,
        rating: 0,
        source: StationSource.mappls,
        mapplsPin: pin,
        latitude: lat,
        longitude: lon);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recognised station companies use their own offline logo assets', () {
    final cases = {
      'Indian Oil Petrol Pump': 'io',
      'IOCL': 'io',
      'Bharat Petroleum Petrol Pump': 'bp',
      'Bharath Petroleum': 'bp',
      'BPCL': 'bp',
      'HP Petrol Bunk': 'hp',
      'HPCL': 'hp',
      'Hindustan Petroleum': 'hp',
      'Shell Bellandur': 'shell',
      'Nayara Energy': 'nayara',
      'Reliance Petroleum': 'reliance',
      'Jio-bp Mobility Station': 'jio-bp',
      'Jio BP Reliance': 'jio-bp'
    };
    for (final entry in cases.entries) {
      final station = pump(entry.key);
      expect(stationMarkerBrand(station).key, entry.value);
      expect(stationMarkerBrand(station).asset, isNotNull);
      expect(station.isPartner, isFalse);
    }
  });

  test('unknown, partial and ambiguous names do not acquire a company logo',
      () {
    for (final name in [
      'Shellfish Fuel Point',
      'Happy Fuel',
      'Private Service Station',
      'IndianOil Shell'
    ]) {
      expect(stationMarkerBrand(pump(name)).asset, isNull);
    }
    expect(stationMarkerBrand(pump('Dealer Service', brand: 'BPCL')).key, 'bp');
    expect(stationMarkerBrand(pump('Jio-bp', brand: 'Reliance')).key, 'jio-bp');
  });

  test('all seven bundled company logos decode without network access',
      () async {
    for (final brand in stationBrands) {
      final logo = await stationBrandImage(brand);
      expect(logo, isNotNull, reason: brand.name);
      expect(logo!.width, greaterThan(20));
      expect(logo.height, greaterThan(20));
    }
  });

  test('price pins contain logo pixels while keeping high-density output',
      () async {
    final bytes = await stationMarkerImage(
        pump('Indian Oil Petrol Pump'), FuelType.petrol,
        pixelRatio: 3);
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer
        .asUint8List();
    var orange = 0;
    for (var i = 0; i < pixels.length; i += 4) {
      if (pixels[i] > 200 &&
          pixels[i + 1] > 65 &&
          pixels[i + 1] < 170 &&
          pixels[i + 2] < 65) {
        orange++;
      }
    }
    expect(orange, greaterThan(20));
    expect(image.height, greaterThanOrEqualTo(120));
    image.dispose();
    codec.dispose();
  });

  test(
      'navigation targets the selected pump coordinates and delegates origin to Maps',
      () {
    final uris = stationNavigationUris(pump('Selected', lat: 12.95, lon: 77.62),
        preferAndroidApp: true);
    expect(uris.first.toString(), 'google.navigation:q=12.95,77.62&mode=d');
    expect(uris.last.host, 'www.google.com');
    expect(uris.last.queryParameters['destination'], '12.95,77.62');
    expect(uris.last.queryParameters['api'], '1');
    expect(uris.last.queryParameters['dir_action'], 'navigate');
    expect(uris.last.queryParameters.containsKey('origin'), isFalse);
  });

  test(
      'missing Google Maps falls back to a web route; launcher errors remain recoverable',
      () async {
    final opened = <Uri>[];
    final launcher = StationMapsLauncher(
        preferAndroidApp: true,
        launch: (uri) async {
          opened.add(uri);
          if (uri.scheme == 'google.navigation') {
            throw StateError('App missing');
          }
          return true;
        });
    expect(await launcher.open(pump('Station')), isTrue);
    expect(opened, hasLength(2));
    expect(opened.last.scheme, 'https');
    expect(
        await StationMapsLauncher(
            preferAndroidApp: true,
            launch: (_) async => false).open(pump('Station')),
        isFalse);
  });

  test(
      'PIN-only and address-only listings open Maps without invented coordinates',
      () {
    final pin = stationNavigationUris(pump('PIN place', lat: null, lon: null),
            preferAndroidApp: true)
        .single;
    expect(pin.toString(), 'https://mappls.com/ABC123');
    final byAddress = stationNavigationUris(
            pump('Pump A & B',
                lat: null, lon: null, pin: null, area: 'Road / lane, Pune'),
            preferAndroidApp: true)
        .single;
    expect(byAddress.queryParameters['destination'],
        'Pump A & B, Road / lane, Pune');
    expect(byAddress.host, 'www.google.com');
    expect(
        stationNavigationUris(
            pump('', lat: null, lon: null, pin: null, area: ''),
            preferAndroidApp: true),
        isEmpty);
  });

  testWidgets('tapping a map pump opens its company logo and Navigate button',
      (tester) async {
    final station =
        pump('Bharat Petroleum Petrol Pump', lat: 12.95, lon: 77.62);
    StationMapRequest? map;
    final launches = <Uri>[];
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      pricedStationDirectoryProvider.overrideWithValue([station]),
      stationMapBuilderProvider.overrideWithValue((request) {
        map = request;
        return const SizedBox.expand();
      }),
      stationMapsLauncherProvider.overrideWithValue(StationMapsLauncher(
          preferAndroidApp: false,
          launch: (uri) async {
            launches.add(uri);
            return true;
          })),
    ], child: const MaterialApp(home: StationsPage())));
    await tester.pumpAndSettle();
    map!.onSelect(station);
    await tester.pumpAndSettle();
    expect(find.byType(StationCompanyLogo), findsOneWidget);
    expect(find.text('BHARAT PETROLEUM'), findsOneWidget);
    await tester.ensureVisible(find.text('NAVIGATE'));
    await tester.tap(find.text('NAVIGATE'));
    await tester.pumpAndSettle();
    expect(launches.single.queryParameters['destination'], '12.95,77.62');
    expect(find.text('PAY FOR FUEL'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('station details also provide navigation for a non-partner pump',
      (tester) async {
    final station = pump('Shell Bengaluru');
    final opened = <Uri>[];
    await tester.pumpWidget(ProviderScope(overrides: [
      pricedStationDirectoryProvider.overrideWithValue([station]),
      displayStationsProvider.overrideWithValue([station]),
      stationMapsLauncherProvider.overrideWithValue(StationMapsLauncher(
          preferAndroidApp: false,
          launch: (uri) async {
            opened.add(uri);
            return true;
          })),
    ], child: MaterialApp(home: StationDetailPage(stationId: station.id))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('NAVIGATE'), 200,
        scrollable: find
            .byWidgetPredicate(
                (w) => w is Scrollable && w.axis == Axis.vertical)
            .last);
    await tester.tap(find.text('NAVIGATE'));
    await tester.pumpAndSettle();
    expect(opened.single.queryParameters['destination'], '12.97,77.59');
    expect(tester.takeException(), isNull);
  });

  testWidgets('navigation blocks duplicate taps and reports failure',
      (tester) async {
    final pending = Completer<bool>();
    var calls = 0;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          stationMapsLauncherProvider.overrideWithValue(StationMapsLauncher(
              preferAndroidApp: false,
              launch: (_) {
                calls++;
                return pending.future;
              })),
        ],
        child: MaterialApp(
            home:
                Scaffold(body: StationNavigateButton(station: pump('Pump'))))));
    await tester.tap(find.byType(StationNavigateButton));
    await tester.pump();
    await tester.tap(find.byType(StationNavigateButton));
    await tester.pump();
    expect(calls, 1);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('Could not open Maps. Please try again.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
