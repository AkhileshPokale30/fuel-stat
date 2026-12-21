import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mappls_gl/mappls_gl.dart';

import '../../backend/presentation_adapter.dart';
import '../fuel/fuel_models.dart';

class StationSearchArea {
  const StationSearchArea(this.latitude, this.longitude,
      {this.radiusMetres = 10000,
      this.label = 'Selected area',
      this.recenter = true})
      : mapplsPin = null;
  const StationSearchArea.pin(this.mapplsPin,
      {this.radiusMetres = 10000,
      this.label = 'Selected area',
      this.recenter = true})
      : latitude = double.nan,
        longitude = double.nan;
  final double latitude, longitude;
  final String? mapplsPin;
  final int radiusMetres;
  final String label;
  final bool recenter;
}

class StationDiscoveryPage {
  const StationDiscoveryPage(this.stations,
      {this.hasMore = false, this.totalHits});
  final List<FuelStation> stations;
  final bool hasMore;
  final int? totalHits;
}

class StationDiscoveryFailure implements Exception {
  const StationDiscoveryFailure(this.message);
  final String message;
}

abstract class StationDiscoveryRepository {
  Future<StationDiscoveryPage> nearby(StationSearchArea area, int page);
  Future<StationSearchArea> findArea(String query);
}

/// Uses the installed SDK/licence. No embedded REST secrets or substitute data.
class MapplsStationDiscovery implements StationDiscoveryRepository {
  MapplsStationDiscovery(
      {this.enabled = const bool.fromEnvironment('MAPPLS_ENABLED'),
      Future<NearbyResponse?> Function(MapplsNearby)? nearbyCall})
      : _nearbyCall = nearbyCall ?? ((request) => request.callNearby());
  final bool enabled;
  final Future<NearbyResponse?> Function(MapplsNearby) _nearbyCall;
  void _checkPlatform() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || !enabled) {
      throw const StationDiscoveryFailure(
          'Live pump search is available in the Mappls-enabled Android app.');
    }
  }

  @override
  Future<StationDiscoveryPage> nearby(StationSearchArea area, int page) async {
    _checkPlatform();
    final response = await _nearbyCall(MapplsNearby(
            keyword: 'TRNPMP',
            location: area.mapplsPin == null
                ? LatLng(area.latitude, area.longitude)
                : null,
            mapplsPin: area.mapplsPin,
            radius: area.radiusMetres.clamp(500, 10000),
            page: page,
            itemCount: 20,
            sortBy: 'dist:asc'))
        .timeout(const Duration(seconds: 25));
    if (response == null) {
      throw const StationDiscoveryFailure(
          'Mappls did not return pump data. Please retry.');
    }
    final primary = stationDiscoveryPage(response, page);
    if (page != 1) return primary;
    // Brand-name indexes can contain pumps missing from the general category.
    // Keep the primary pagination cursor; supplementary results never inflate it.
    final extra = await Future.wait(['Nayara', 'Essar'].map((brand) async {
      try {
        final result = await _nearbyCall(MapplsNearby(
                keyword: '$brand petrol pump',
                location: area.mapplsPin == null
                    ? LatLng(area.latitude, area.longitude)
                    : null,
                mapplsPin: area.mapplsPin,
                radius: area.radiusMetres.clamp(500, 10000),
                page: 1,
                itemCount: 20,
                sortBy: 'dist:asc'))
            .timeout(const Duration(seconds: 12));
        if (result == null) return <FuelStation>[];
        return stationDiscoveryPage(result, 1)
            .stations
            .where((s) =>
                RegExp(r'\b(nayara|essar)\b', caseSensitive: false)
                    .hasMatch(s.name) &&
                (!s.hasCoordinates ||
                    area.mapplsPin != null ||
                    Geolocator.distanceBetween(area.latitude, area.longitude,
                            s.latitude!, s.longitude!) <=
                        area.radiusMetres))
            .toList();
      } catch (_) {
        return <FuelStation>[];
      }
    }));
    return StationDiscoveryPage(
        {
          for (final station in [
            ...primary.stations,
            ...extra.expand((s) => s)
          ])
            station.id: station,
        }.values.toList(),
        hasMore: primary.hasMore,
        totalHits: primary.totalHits);
  }

  Future<FuelStation?> stationFromPin(String pin) async {
    _checkPlatform();
    if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(pin.toUpperCase())) return null;
    final detail = await MapplsPlaceDetail(mapplsPin: pin.toUpperCase())
        .callPlaceDetail()
        .timeout(const Duration(seconds: 20));
    return detail == null ? null : stationFromPlaceDetail(detail, pin);
  }

  @override
  Future<StationSearchArea> findArea(String query) async {
    _checkPlatform();
    final response = await MapplsGeoCoding(address: query.trim(), itemCount: 1)
        .callGeocoding()
        .timeout(const Duration(seconds: 25));
    final places = response?.results;
    if (places != null) {
      for (final place in places) {
        final lat = place.latitude, lon = place.longitude;
        if (validStationCoordinates(lat, lon)) {
          return StationSearchArea(lat!, lon!, label: query.trim());
        }
        final pin = place.mapplsPin?.toUpperCase();
        if (pin != null && RegExp(r'^[A-Z0-9]{6}$').hasMatch(pin)) {
          return StationSearchArea.pin(pin, label: query.trim());
        }
      }
    }
    throw const StationDiscoveryFailure(
        'That area could not be located. Try a city, locality or PIN code.');
  }
}

FuelStation? stationFromPlaceDetail(
    PlaceDetailResponse detail, String requestedPin) {
  final pin = detail.mapplsPin?.trim().toUpperCase();
  final name = detail.placeName?.trim() ?? '';
  if (pin != requestedPin.toUpperCase() ||
      !RegExp(r'^[A-Z0-9]{6}$').hasMatch(pin ?? '') ||
      !(detail.type == 'TRNPMP' ||
          detail.richInfo?['categoryCode'] == 'TRNPMP' ||
          RegExp(r'\b(petrol|filling|fuel)\s+(pump|station|centre|center)|\bpetrol\b|\bfuel station\b',
                  caseSensitive: false)
              .hasMatch(name))) {
    return null;
  }
  final coordinates =
      validStationCoordinates(detail.latitude, detail.longitude);
  return FuelStation(
      id: 'mappls:$pin',
      name: name.isEmpty ? 'Petrol pump' : name,
      brand: 'Petrol pump',
      area: detail.address ?? '',
      distanceKm: 0,
      petrolPrice: 0,
      dieselPrice: 0,
      isPartner: false,
      rating: 0,
      source: StationSource.mappls,
      mapplsPin: pin,
      city: detail.city,
      regionState: detail.state,
      latitude: coordinates ? detail.latitude : null,
      longitude: coordinates ? detail.longitude : null);
}

final stationPlaceLookupProvider =
    Provider<Future<FuelStation?> Function(String)>(
        (ref) => MapplsStationDiscovery().stationFromPin);

bool validStationCoordinates(double? lat, double? lon) =>
    lat != null &&
    lon != null &&
    lat.isFinite &&
    lon.isFinite &&
    lat.abs() <= 90 &&
    lon.abs() <= 180 &&
    !(lat == 0 && lon == 0);

StationDiscoveryPage stationDiscoveryPage(NearbyResponse response, int page) {
  final stations = <String, FuelStation>{};
  for (final result in response.suggestedLocations ?? <NearbyResult>[]) {
    final pin = result.mapplsPin?.trim().toUpperCase();
    if (pin == null || !RegExp(r'^[A-Z0-9]{6}$').hasMatch(pin)) continue;
    final primary = validStationCoordinates(result.latitude, result.longitude);
    final entrance =
        validStationCoordinates(result.entryLatitude, result.entryLongitude);
    stations[pin] = FuelStation(
        id: 'mappls:$pin',
        name: result.placeName?.trim().isNotEmpty == true
            ? result.placeName!.trim()
            : 'Petrol pump',
        brand: 'Petrol pump',
        area: result.placeAddress ?? '',
        distanceKm: (result.distance ?? 0) / 1000,
        // Nearby identifies places; it supplies no verified per-pump fuel prices.
        petrolPrice: 0,
        dieselPrice: 0,
        isPartner: false,
        rating: 0,
        source: StationSource.mappls,
        mapplsPin: pin,
        openingHours: result.hourOfOperation,
        city: result.addressTokens?.city,
        regionState: result.addressTokens?.state,
        latitude: primary
            ? result.latitude
            : entrance
                ? result.entryLatitude
                : null,
        longitude: primary
            ? result.longitude
            : entrance
                ? result.entryLongitude
                : null);
  }
  final info = response.pageInfo;
  final count = response.suggestedLocations?.length ?? 0;
  final more = info?.totalPages != null
      ? page < info!.totalPages!
      : info?.totalHits != null
          ? page * (info?.pageSize ?? 20) < info!.totalHits!
          : count >= 20;
  return StationDiscoveryPage(stations.values.toList(),
      hasMore: more && count > 0, totalHits: info?.totalHits);
}

final stationDiscoveryRepositoryProvider =
    Provider<StationDiscoveryRepository>((ref) => MapplsStationDiscovery());

class StationDiscoveryState {
  const StationDiscoveryState(
      {this.stations = const [],
      this.area,
      this.loading = false,
      this.loadingMore = false,
      this.hasMore = false,
      this.page = 0,
      this.totalHits,
      this.error,
      this.searchLabel});
  final List<FuelStation> stations;
  final StationSearchArea? area;
  final bool loading, loadingMore, hasMore;
  final int page;
  final int? totalHits;
  final String? error, searchLabel;
}

class StationDiscoveryController extends StateNotifier<StationDiscoveryState> {
  StationDiscoveryController(this.repository)
      : super(const StationDiscoveryState());
  final StationDiscoveryRepository repository;
  int _generation = 0;
  final _selectedPlaces = <String, FuelStation>{};
  Set<String> _lastPageIds = {};

  bool _current(int generation) => mounted && generation == _generation;

  void rememberStation(FuelStation station) {
    if (!mounted ||
        station.source != StationSource.mappls ||
        station.mapplsPin == null) {
      return;
    }
    _selectedPlaces[station.id] = station;
    state = StationDiscoveryState(
        stations: {
          for (final item in state.stations) item.id: item,
          station.id: station,
        }.values.toList(),
        area: state.area,
        loading: state.loading,
        loadingMore: state.loadingMore,
        hasMore: state.hasMore,
        page: state.page,
        totalHits: state.totalHits,
        error: state.error,
        searchLabel: state.searchLabel);
  }

  Future<void> searchArea(StationSearchArea area) async {
    final generation = ++_generation;
    _selectedPlaces.clear();
    _lastPageIds = {};
    state = StationDiscoveryState(area: area, loading: true);
    await _fetch(area, 1, generation);
  }

  Future<void> searchPlace(String query) async {
    if (query.trim().isEmpty) return;
    final generation = ++_generation;
    _selectedPlaces.clear();
    _lastPageIds = {};
    state = StationDiscoveryState(loading: true, searchLabel: query.trim());
    try {
      final area = await repository.findArea(query);
      if (!_current(generation)) return;
      state = StationDiscoveryState(area: area, loading: true);
      await _fetch(area, 1, generation);
    } catch (error) {
      if (_current(generation)) {
        state = StationDiscoveryState(
            searchLabel: query.trim(), error: _message(error));
      }
    }
  }

  Future<void> retry() => state.area != null
      ? searchArea(state.area!)
      : searchPlace(state.searchLabel ?? '');

  Future<void> loadMore() async {
    if (state.loading ||
        state.loadingMore ||
        !state.hasMore ||
        state.area == null) {
      return;
    }
    final old = state;
    state = StationDiscoveryState(
        stations: old.stations,
        area: old.area,
        page: old.page,
        totalHits: old.totalHits,
        hasMore: true,
        loadingMore: true);
    await _fetch(old.area!, old.page + 1, _generation);
  }

  Future<void> _fetch(StationSearchArea area, int page, int generation) async {
    try {
      final result = await repository.nearby(area, page);
      if (!_current(generation)) return;
      final pageIds = result.stations.map((s) => s.id).toSet();
      final repeated = page > 1 && setEquals(pageIds, _lastPageIds);
      final merged = <String, FuelStation>{
        if (page > 1)
          for (final station in state.stations) station.id: station,
        for (final station in result.stations) station.id: station,
        ..._selectedPlaces,
      };
      state = StationDiscoveryState(
          stations: merged.values.toList(),
          area: area,
          page: page,
          totalHits: result.totalHits,
          hasMore: result.hasMore && result.stations.isNotEmpty && !repeated);
      _lastPageIds = pageIds;
    } catch (error) {
      if (!_current(generation)) return;
      final old = state;
      state = StationDiscoveryState(
          stations: old.stations,
          area: area,
          page: old.page,
          totalHits: old.totalHits,
          hasMore: page > 1 && old.hasMore,
          error: _message(error));
    }
  }

  String _message(Object error) {
    if (error is StationDiscoveryFailure) return error.message;
    if (error is PlatformException && ['401', '403'].contains(error.code)) {
      return 'Mappls has not allowed pump search for this app. Check its Nearby API access.';
    }
    if (error is PlatformException && error.code == '429') {
      return 'Pump search is temporarily limited. Please try again shortly.';
    }
    return 'Petrol pumps could not be loaded. Check your connection and retry.';
  }
}

final stationDiscoveryProvider = StateNotifierProvider.autoDispose<
        StationDiscoveryController, StationDiscoveryState>(
    (ref) => StationDiscoveryController(
        ref.watch(stationDiscoveryRepositoryProvider)));

/// Only an explicit Mappls PIN link may attach catalogue prices/partner status.
/// Provider "partnersFlag", brand names and proximity never grant eligibility.
List<FuelStation> mergeStationDirectory(
    List<FuelStation> catalogue, List<FuelStation> discovered) {
  final real = catalogue.where((s) => s.source != StationSource.demo).toList();
  final linked = <String, FuelStation>{
    for (final station in real)
      if (station.mapplsPin?.isNotEmpty == true)
        station.mapplsPin!.toUpperCase(): station,
  };
  final merged = <FuelStation>[];
  final replaced = <String>{};
  for (final place in discovered) {
    final partner = linked[place.mapplsPin?.toUpperCase()];
    if (partner == null) {
      merged.add(place);
      continue;
    }
    replaced.add(partner.id);
    merged.add(FuelStation(
        id: partner.id,
        name: place.name,
        brand: partner.brand,
        area: place.area,
        distanceKm: place.distanceKm,
        petrolPrice: partner.petrolPrice,
        dieselPrice: partner.dieselPrice,
        isPartner: partner.isPartner,
        rating: 0,
        source: StationSource.mappls,
        mapplsPin: place.mapplsPin,
        openingHours: place.openingHours,
        city: place.city,
        regionState: place.regionState,
        latitude: place.latitude,
        longitude: place.longitude));
  }
  return [...merged, ...real.where((s) => !replaced.contains(s.id))];
}

final stationDirectoryProvider = Provider.autoDispose<List<FuelStation>>((ref) {
  final discovery = ref.watch(stationDiscoveryProvider);
  final area = discovery.area;
  final pins = discovery.stations
      .map((s) => s.mapplsPin?.toUpperCase())
      .whereType<String>()
      .toSet();
  final catalogue = ref
      .watch(displayStationsProvider)
      .where((station) =>
          area == null ||
          pins.contains(station.mapplsPin?.toUpperCase()) ||
          (validStationCoordinates(area.latitude, area.longitude) &&
              station.hasCoordinates &&
              Geolocator.distanceBetween(area.latitude, area.longitude,
                      station.latitude!, station.longitude!) <=
                  area.radiusMetres))
      .toList();
  return mergeStationDirectory(catalogue, discovery.stations);
});
