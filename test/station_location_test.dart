import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/stations/station_location.dart';
import 'package:ev_stat/features/stations/stations_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ev_stat/features/stations/station_map.dart';

const _station = FuelStation(
    id: 'station',
    name: 'Test partner',
    brand: 'Test',
    area: 'Test area',
    distanceKm: 0,
    petrolPrice: 100,
    dieselPrice: 90,
    isPartner: true,
    rating: 0,
    latitude: 12.97,
    longitude: 77.59);

void main() {
  for (final denied in [false, true]) {
    testWidgets(
        denied
            ? 'denied location keeps station browsing available'
            : 'location is requested only on tap and computes real distance',
        (tester) async {
      var requests = 0;
      await tester.pumpWidget(ProviderScope(overrides: [
        backendModeProvider.overrideWithValue(BackendMode.demo),
        stationMapInitiallyVisibleProvider.overrideWithValue(false),
        displayStationsProvider.overrideWithValue(const [_station]),
        stationLocationProvider.overrideWithValue(() async {
          requests++;
          if (denied) {
            throw const StationLocationFailure('Location was not shared.');
          }
          return Position(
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
        }),
      ], child: const MaterialApp(home: StationsPage())));
      await tester.pumpAndSettle();
      expect(requests, 0);
      await tester.tap(find.text('Use my location'));
      await tester.pumpAndSettle();
      expect(requests, 1);
      if (denied) {
        expect(find.text('Location was not shared.'), findsOneWidget);
      } else {
        expect(find.text('Using your current location'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('0.0 km from you'), 180,
            scrollable: find
                .byWidgetPredicate((widget) =>
                    widget is Scrollable && widget.axis == Axis.vertical)
                .last);
        expect(find.text('0.0 km from you'), findsOneWidget);
      }
      await tester.scrollUntilVisible(find.text('Test partner'), 120,
          scrollable: find
              .byWidgetPredicate((widget) =>
                  widget is Scrollable && widget.axis == Axis.vertical)
              .last);
      expect(find.text('Test partner'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('invalid and absent station coordinates are never treated as locations',
      () {
    expect(_station.hasCoordinates, isTrue);
    const invalid = FuelStation(
        id: 'invalid',
        name: 'Invalid',
        brand: 'Test',
        area: '',
        distanceKm: 0,
        petrolPrice: 100,
        dieselPrice: 90,
        isPartner: false,
        rating: 0,
        latitude: 120,
        longitude: 77);
    expect(invalid.hasCoordinates, isFalse);
  });
}
