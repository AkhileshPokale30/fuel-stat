import 'dart:async';

import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/backend/repositories/supabase_repositories.dart';
import 'package:ev_stat/backend/domain/models.dart' as domain;
import 'package:ev_stat/features/fuel/demo_fuel_repository.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/stations/station_discovery.dart';
import 'package:ev_stat/features/stations/station_map.dart';
import 'package:ev_stat/features/stations/stations_page.dart';
import 'package:ev_stat/features/navigation/app_shell.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mappls_gl/mappls_gl.dart' show NearbyResponse;

FuelStation pump(String pin, {bool partner = false, double price = 0}) =>
    FuelStation(
        id: 'mappls:$pin',
        name: 'Pump $pin',
        brand: 'Pump',
        area: 'Test area',
        distanceKm: 0,
        petrolPrice: price,
        dieselPrice: 0,
        isPartner: partner,
        rating: 0,
        source: StationSource.mappls,
        mapplsPin: pin,
        latitude: 12.97,
        longitude: 77.59);

class FakeDiscovery implements StationDiscoveryRepository {
  final requests = <(StationSearchArea, int)>[];
  Future<StationDiscoveryPage> Function(StationSearchArea, int)? answer;
  String? query;
  @override
  Future<StationDiscoveryPage> nearby(StationSearchArea area, int page) async {
    requests.add((area, page));
    return answer == null
        ? StationDiscoveryPage([pump('ABC123')])
        : await answer!(area, page);
  }

  @override
  Future<StationSearchArea> findArea(String text) async {
    query = text;
    return StationSearchArea(12.97, 77.59, label: text);
  }
}

void main() {
  testWidgets('phone map fills the app body beneath floating navigation',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      stationMapBuilderProvider.overrideWithValue(
          (request) => const SizedBox.expand(key: Key('app-map-canvas'))),
    ], child: const MaterialApp(home: AppShellPage(initialIndex: 1))));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('app-map-canvas'))).height,
        greaterThan(800));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
      'provider POIs stay real places without fabricated prices or partner status',
      () {
    final response = NearbyResponse.fromMap({
      'suggestedLocations': [
        {
          'mapplsPin': 'abc123',
          'placeName': 'Actual Pump',
          'placeAddress': 'Actual Road',
          'latitude': 12.97,
          'longitude': 77.59,
          'distance': 340,
          'hourOfOperation': '24 hours'
        },
        {
          'mapplsPin': 'abc123',
          'placeName': 'Actual Pump',
          'placeAddress': 'Actual Road',
          'latitude': 12.97,
          'longitude': 77.59,
          'distance': 340
        },
        {'mapplsPin': 'DEF456', 'placeName': 'PIN-only Pump'},
        {'mapplsPin': 'bad/id', 'placeName': 'Invalid place'},
      ],
      'pageInfo': {
        'pageCount': 1,
        'totalPages': 3,
        'totalHits': 45,
        'pageSize': 20
      },
    });
    final page = stationDiscoveryPage(response, 1);
    expect(page.stations, hasLength(2));
    expect(page.stations.first.name, 'Actual Pump');
    expect(page.stations.first.distanceKm, 0.34);
    expect(
        page.stations.every(
            (s) => !s.isPartner && s.petrolPrice == 0 && s.dieselPrice == 0),
        isTrue);
    expect(page.stations.last.hasCoordinates, isFalse);
    expect(page.stations.last.mapplsPin, 'DEF456');
    expect(page.hasMore, isTrue);
    expect(page.totalHits, 45);
    expect(stationPriceValue(page.stations.first, FuelType.petrol),
        'Not available');
  });

  test('invalid geometry uses a real entrance, never a made-up location', () {
    final response = NearbyResponse.fromMap({
      'suggestedLocations': [
        {
          'mapplsPin': 'ABC123',
          'latitude': 0.0,
          'longitude': 0.0,
          'entryLatitude': 12.98,
          'entryLongitude': 77.60
        },
        {'mapplsPin': 'DEF456', 'latitude': 100.0, 'longitude': 300.0},
      ]
    });
    final places = stationDiscoveryPage(response, 1).stations;
    expect(places.first.latitude, 12.98);
    expect(places.last.hasCoordinates, isFalse);
  });

  test('empty online results do not become sample pumps', () {
    final result = stationDiscoveryPage(
        NearbyResponse.fromMap({'suggestedLocations': []}), 1);
    expect(result.stations, isEmpty);
    expect(result.hasMore, isFalse);
    expect(mergeStationDirectory(DemoFuelRepository.stations, result.stations),
        isEmpty);
  });

  test(
      'an explicit PIN join alone attaches catalogue price and payment identity',
      () {
    const linked = FuelStation(
        id: 'backend-uuid',
        name: 'Partner business',
        brand: 'Partner',
        area: 'Address',
        distanceKm: 0,
        petrolPrice: 102.5,
        dieselPrice: 91.4,
        isPartner: true,
        rating: 0,
        mapplsPin: 'abc123');
    const unrelated = FuelStation(
        id: 'another-uuid',
        name: 'Pump DEF456',
        brand: 'Pump',
        area: 'Test area',
        distanceKm: 0,
        petrolPrice: 105,
        dieselPrice: 92,
        isPartner: true,
        rating: 0,
        latitude: 12.97,
        longitude: 77.59);
    final directory = mergeStationDirectory(
        [linked, unrelated, ...DemoFuelRepository.stations],
        [pump('ABC123'), pump('DEF456')]);
    expect(directory, hasLength(3));
    expect(directory.first.id, 'backend-uuid');
    expect(directory.first.petrolPrice, 102.5);
    expect(directory.first.isPartner, isTrue);
    expect(directory[1].isPartner, isFalse);
    expect(directory[1].petrolPrice, 0);
    expect(directory.any((s) => s.source == StationSource.demo), isFalse);
  });

  test(
      'optional Mappls link survives the database adapter and old rows remain compatible',
      () {
    final values = supabaseDomainRow({
      'id': 'station',
      'name': 'Pump',
      'brand': 'Brand',
      'address': 'Address',
      'latitude': 12.97,
      'longitude': 77.59,
      'is_partner': true,
      'petrol_price_paise': 10480,
      'diesel_price_paise': 9250,
      'active': true,
      'mappls_pin': 'ABC123'
    });
    expect(stationForDisplay(domain.FuelStation.fromMap(values)).mapplsPin,
        'ABC123');
    values.remove('mapplsPin');
    expect(domain.FuelStation.fromMap(values).mapplsPin, isNull);
  });

  test(
      'pagination deduplicates and stops when a provider repeats the same page',
      () async {
    final fake = FakeDiscovery()
      ..answer = (_, page) async => StationDiscoveryPage(
          page == 1 ? [pump('ABC123')] : [pump('ABC123'), pump('DEF456')],
          hasMore: true);
    final controller = StationDiscoveryController(fake);
    addTearDown(controller.dispose);
    await controller.searchArea(const StationSearchArea(12.97, 77.59));
    await controller.loadMore();
    expect(controller.state.stations, hasLength(2));
    await controller.loadMore();
    expect(controller.state.hasMore, isFalse);
    expect(fake.requests.map((r) => r.$2), [1, 2, 3]);
  });

  test(
      'failed pagination keeps earlier real records and retries the failed page',
      () async {
    var fail = true;
    final fake = FakeDiscovery()
      ..answer = (_, page) async {
        if (page == 2 && fail) throw const StationDiscoveryFailure('Offline');
        return StationDiscoveryPage([pump(page == 1 ? 'ABC123' : 'DEF456')],
            hasMore: page == 1);
      };
    final controller = StationDiscoveryController(fake);
    addTearDown(controller.dispose);
    await controller.searchArea(const StationSearchArea(12.97, 77.59));
    await controller.loadMore();
    expect(controller.state.stations.single.mapplsPin, 'ABC123');
    expect(controller.state.error, 'Offline');
    fail = false;
    await controller.loadMore();
    expect(controller.state.stations, hasLength(2));
    expect(fake.requests.map((r) => r.$2), [1, 2, 2]);
  });

  test('a slow earlier area request cannot replace a newer area', () async {
    final first = Completer<StationDiscoveryPage>();
    final fake = FakeDiscovery()
      ..answer = (area, _) => area.latitude == 1
          ? first.future
          : Future.value(StationDiscoveryPage([pump('DEF456')]));
    final controller = StationDiscoveryController(fake);
    addTearDown(controller.dispose);
    final pending = controller.searchArea(const StationSearchArea(1, 1));
    await controller.searchArea(const StationSearchArea(2, 2));
    first.complete(StationDiscoveryPage([pump('ABC123')]));
    await pending;
    expect(controller.state.stations.single.mapplsPin, 'DEF456');
    expect(controller.state.area!.latitude, 2);
  });

  test('disposing during a request safely ignores its response', () async {
    final result = Completer<StationDiscoveryPage>();
    final fake = FakeDiscovery()..answer = (_, __) => result.future;
    final controller = StationDiscoveryController(fake);
    final pending =
        controller.searchArea(const StationSearchArea(12.97, 77.59));
    controller.dispose();
    result.complete(StationDiscoveryPage([pump('ABC123')]));
    await pending;
  });

  testWidgets(
      'demo session has no sample pump pins; city search fetches online results',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeDiscovery();
    StationMapRequest? map;
    await tester.pumpWidget(ProviderScope(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      displayStationsProvider.overrideWithValue(DemoFuelRepository.stations),
      stationDiscoveryRepositoryProvider.overrideWithValue(fake),
      stationMapBuilderProvider.overrideWithValue((request) {
        map = request;
        return const SizedBox.expand(key: Key('full-map-canvas'));
      }),
    ], child: const MaterialApp(home: StationsPage())));
    await tester.pumpAndSettle();
    expect(map!.stations, isEmpty);
    expect(tester.getSize(find.byKey(const Key('full-map-canvas'))),
        tester.getSize(find.byType(Scaffold).first));
    await tester.tap(find.text('Search an area'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Pune');
    await tester.tap(find.text('Find pumps'));
    await tester.pumpAndSettle();
    expect(fake.query, 'Pune');
    expect(fake.requests, hasLength(1));
    expect(map!.stations.single.mapplsPin, 'ABC123');
    expect(map!.searchArea!.label, 'Pune');
    expect(map!.stations.single.isPartner, isFalse);
    map!.onSelect(map!.stations.single);
    await tester.pumpAndSettle();
    expect(find.text('PAY FOR FUEL'), findsNothing);
    expect(find.text('Not available'), findsNWidgets(2));
    expect(find.textContaining('₹0.00'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
