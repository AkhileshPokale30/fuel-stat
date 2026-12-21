import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../fuel/fuel_models.dart';
import 'city_price_source.dart';
import 'station_discovery.dart';
import 'station_brand.dart';
import 'official_price_sources.dart';
import 'shell_price_source.dart';

final cityPriceSourceProvider = Provider<CityPriceSource>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return PublishedCityPriceSource(client);
});

typedef CityPriceKey = ({String city, String regionState, FuelType fuel});
final shellPriceSourceProvider = Provider<ShellPriceSource>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return ShellPriceSource(client);
});
final shellFuelReferenceProvider = FutureProvider.autoDispose
    .family<CityFuelReference?, CityPriceKey>((ref, key) {
  final timer = Timer(const Duration(minutes: 30), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return ref
      .watch(shellPriceSourceProvider)
      .fetch(key.city, key.regionState, key.fuel);
});
final cityFuelReferenceProvider = FutureProvider.autoDispose
    .family<CityFuelReference?, CityPriceKey>((ref, key) {
  final timer = Timer(const Duration(minutes: 30), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return ref
      .watch(cityPriceSourceProvider)
      .fetch(key.city, key.regionState, key.fuel);
});

/// Mappls address tokens are preferred. The address fallback accepts a city only
/// immediately before a recognised Indian state, never an arbitrary landmark.
({String city, String regionState})? stationReferenceCity(FuelStation station) {
  final city = station.city?.trim(), state = station.regionState?.trim();
  if (city?.isNotEmpty == true && state?.isNotEmpty == true) {
    return (
      city: normalizeFuelCity(city!),
      regionState: normalizeFuelState(state!)
    );
  }
  const states = {
    'andhra-pradesh',
    'arunachal-pradesh',
    'assam',
    'bihar',
    'chhattisgarh',
    'goa',
    'gujarat',
    'haryana',
    'himachal-pradesh',
    'jharkhand',
    'karnataka',
    'kerala',
    'madhya-pradesh',
    'maharashtra',
    'manipur',
    'meghalaya',
    'mizoram',
    'nagaland',
    'odisha',
    'punjab',
    'rajasthan',
    'sikkim',
    'tamil-nadu',
    'telangana',
    'tripura',
    'uttar-pradesh',
    'uttarakhand',
    'west-bengal',
    'delhi',
    'jammu-and-kashmir',
    'ladakh',
    'puducherry',
    'chandigarh',
    'andaman-and-nicobar-islands',
    'dadra-and-nagar-haveli-and-daman-and-diu',
    'lakshadweep'
  };
  final parts = station.area.split(',').map((s) => s.trim()).toList();
  for (var i = parts.length - 1; i > 0; i--) {
    final candidateState =
        normalizeFuelState(parts[i].replaceAll(RegExp(r'\b\d{6}\b'), ''));
    if (!states.contains(candidateState)) continue;
    final candidateCity =
        normalizeFuelCity(city?.isNotEmpty == true ? city! : parts[i - 1]);
    if (candidateCity.isNotEmpty && !RegExp(r'^\d+$').hasMatch(candidateCity)) {
      return (city: candidateCity, regionState: candidateState);
    }
  }
  return null;
}

final pricedStationDirectoryProvider =
    Provider.autoDispose<List<FuelStation>>((ref) {
  return ref.watch(stationDirectoryProvider).map((station) {
    final city = stationReferenceCity(station);
    if (city == null) return station;
    final shell = stationMarkerBrand(station).key == 'shell';
    if (!shell && !stationCanUseGeneralCityPrice(station)) {
      return station.withReferences(null, null);
    }
    CityFuelReference? reference(FuelType fuel) {
      final key = (city: city.city, regionState: city.regionState, fuel: fuel);
      return shell
          ? ref.watch(shellFuelReferenceProvider(key)).valueOrNull
          : ref.watch(cityFuelReferenceProvider(key)).valueOrNull;
    }

    return station.withReferences(
        station.petrolPrice.isFinite && station.petrolPrice > 0
            ? null
            : reference(FuelType.petrol),
        station.dieselPrice.isFinite && station.dieselPrice > 0
            ? null
            : reference(FuelType.diesel));
  }).toList();
});
