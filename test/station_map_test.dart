import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/stations/station_location.dart';
import 'package:ev_stat/features/stations/station_map.dart';
import 'package:ev_stat/features/stations/stations_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:mappls_gl/mappls_gl.dart' show MapplsMap;

const _partner = FuelStation(
    id: 'partner',
    name: 'Test Partner',
    brand: 'Test',
    area: 'East',
    distanceKm: 0,
    petrolPrice: 104.8,
    dieselPrice: 92.5,
    isPartner: true,
    rating: 0,
    latitude: 12.97,
    longitude: 77.59);
const _standard = FuelStation(
    id: 'standard',
    name: 'Other Station',
    brand: 'Other',
    area: 'West',
    distanceKm: 0,
    petrolPrice: 110,
    dieselPrice: 95,
    isPartner: false,
    rating: 0,
    latitude: 12.95,
    longitude: 77.62);
const _unmapped = FuelStation(
    id: 'unmapped',
    name: 'Unmapped Partner',
    brand: 'Test',
    area: 'North',
    distanceKm: 0,
    petrolPrice: 105,
    dieselPrice: 93,
    isPartner: true,
    rating: 0);

void main() {
  testWidgets(
      'unverified licence leaves list available without native SDK startup',
      (tester) async {
    var listOpened = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StationMapCanvas(
      enabled: false,
      request: StationMapRequest(
          stations: const [_partner],
          fuelType: FuelType.petrol,
          onSelect: (_) {},
          onShowList: () => listOpened = true),
    ))));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 26));
    expect(find.byType(MapplsMap), findsNothing);
    await tester.tap(find.text('View station list'));
    expect(listOpened, isTrue);
    expect(tester.takeException(), isNull);
  });

  test(
      'map data preserves longitude/latitude order and excludes unmapped records',
      () {
    final data = stationMapGeoJson(
        const [_partner, _standard, _unmapped], FuelType.diesel);
    final features = data['features'] as List;
    expect(features, hasLength(2));
    expect(features.first['geometry']['coordinates'], [77.59, 12.97]);
    expect(features.first['properties']['station_id'], 'partner');
    expect(features.first['properties']['label'], '₹92.50');
    expect(
        stationMapGeoJson(const [_partner], FuelType.petrol)['features'][0]
            ['properties']['label'],
        '₹104.80');
  });

  test('unavailable prices have no invented rupee value on map pins', () {
    const noPrice = FuelStation(
        id: 'no-price',
        name: 'No price',
        brand: '',
        area: '',
        distanceKm: 0,
        petrolPrice: 0,
        dieselPrice: double.nan,
        isPartner: false,
        rating: 0);
    expect(stationPriceLabel(noPrice, FuelType.petrol), 'Petrol pump');
    expect(stationPriceLabel(noPrice, FuelType.diesel), 'Petrol pump');
    expect(stationPriceValue(noPrice, FuelType.petrol), 'Not available');
  });

  testWidgets('map filters, price selection and fallback preserve the search',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    StationMapRequest? request;
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      displayStationsProvider
          .overrideWithValue(const [_partner, _standard, _unmapped]),
      stationMapBuilderProvider.overrideWithValue((value) {
        request = value;
        return Center(
            child: TextButton(
                onPressed: value.onShowList,
                child: const Text('Simulate map unavailable: use list')));
      }),
    ], child: const MaterialApp(home: StationsPage())));
    await tester.pumpAndSettle();
    expect(request!.stations, hasLength(3));
    await tester.ensureVisible(find.text('Partners'));
    await tester.tap(find.text('Partners'));
    await tester.pumpAndSettle();
    expect(request!.stations.map((s) => s.id), ['partner', 'unmapped']);
    await tester.ensureVisible(find.text('Diesel'));
    await tester.tap(find.text('Diesel'));
    await tester.pumpAndSettle();
    expect(request!.fuelType, FuelType.diesel);
    await tester.ensureVisible(find.text('All pumps'));
    await tester.tap(find.text('All pumps'));
    await tester.pumpAndSettle();
    expect(request!.stations, hasLength(3));
    await tester.enterText(find.byKey(const Key('map-station-search')), 'West');
    await tester.pumpAndSettle();
    expect(request!.stations.single.id, 'standard');
    await tester.tap(find.text('Simulate map unavailable: use list'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'West');
    await tester.scrollUntilVisible(find.text('Other Station'), 150,
        scrollable: find
            .byWidgetPredicate(
                (w) => w is Scrollable && w.axis == Axis.vertical)
            .last);
    expect(find.text('Other Station'), findsOneWidget);
    expect(find.text('Test Partner'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('map pin opens station sheet and pays only the selected partner',
      (tester) async {
    StationMapRequest? request;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const StationsPage()),
      GoRoute(
          path: '/pay',
          builder: (_, state) => Scaffold(
              body: Text(
                  'Pay station: ${state.uri.queryParameters['station']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      displayStationsProvider.overrideWithValue(const [_partner, _standard]),
      stationMapBuilderProvider.overrideWithValue((value) {
        request = value;
        return const SizedBox.expand();
      }),
    ], child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    request!.onSelect(_standard);
    await tester.pumpAndSettle();
    expect(find.text('PAY FOR FUEL'), findsNothing);
    expect(find.text('Other Station'), findsOneWidget);
    Navigator.of(tester.element(find.text('Other Station'))).pop();
    await tester.pumpAndSettle();
    request!.onSelect(_partner);
    await tester.pumpAndSettle();
    expect(find.text('₹104.80'), findsOneWidget);
    expect(find.text('₹92.50'), findsOneWidget);
    await tester.ensureVisible(find.text('PAY FOR FUEL'));
    await tester.tap(find.text('PAY FOR FUEL'));
    await tester.pumpAndSettle();
    expect(find.text('Pay station: partner'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('location starts only on request and reaches the map as one fix',
      (tester) async {
    StationMapRequest? request;
    var calls = 0;
    final position = Position(
        latitude: 12.97,
        longitude: 77.59,
        timestamp: DateTime(2026, 12, 21),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0);
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      displayStationsProvider.overrideWithValue(const [_partner]),
      stationLocationProvider.overrideWithValue(() async {
        calls++;
        return position;
      }),
      stationMapBuilderProvider.overrideWithValue((value) {
        request = value;
        return const SizedBox.expand();
      }),
    ], child: const MaterialApp(home: StationsPage())));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(request!.position, isNull);
    await tester.tap(find.byTooltip('Use my location'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(request!.position, same(position));
    expect(find.text('Using your current location'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden Stations tab does not initialise a native map',
      (tester) async {
    var maps = 0;
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      displayStationsProvider.overrideWithValue(const [_partner]),
      stationMapBuilderProvider.overrideWithValue((request) {
        maps++;
        return const SizedBox.expand();
      }),
    ], child: const MaterialApp(home: StationsPage(active: false))));
    await tester.pumpAndSettle();
    expect(maps, 0);
  });
}
