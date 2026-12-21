import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

class StationLocationFailure implements Exception {
  const StationLocationFailure(this.message);
  final String message;
}

// Shared only in memory while the station screens are mounted, including the
// expanded map route. No location is written to an account or local storage.
final stationCurrentPositionProvider =
    StateProvider.autoDispose<Position?>((ref) => null);

/// One foreground fix, requested only when the member taps the location button.
/// No coordinates are persisted or uploaded.
final stationLocationProvider = Provider<Future<Position> Function()>((ref) {
  return () async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const StationLocationFailure(
          'Location is switched off. Enable it on your device, then try again.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const StationLocationFailure(
          'Location access is blocked. Allow Fuel Stat in your device settings, or browse the station list.');
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw const StationLocationFailure(
          'Location was not shared. You can still search the station list.');
    }
    return Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)));
  };
});
