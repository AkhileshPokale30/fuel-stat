// Isolated Android diagnostic using a public Bengaluru map centre, not GPS.
// No sign-in, backend requests, payments or provider response bodies are logged.
// flutter build apk --debug -t tools/mappls_live_probe.dart --target-platform android-x64 --dart-define=MAPPLS_ENABLED=true
import 'package:ev_stat/features/stations/station_discovery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(
      home: Scaffold(
          body: Center(child: Text('Checking online petrol pump search…')))));
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    try {
      final result = await MapplsStationDiscovery()
          .nearby(const StationSearchArea(12.9716, 77.5946), 1);
      debugPrint('FuelStat live probe: ${result.stations.length} online pumps; '
          '${result.stations.where((s) => s.hasCoordinates).length} with coordinates; more=${result.hasMore}');
    } on PlatformException catch (error) {
      debugPrint('FuelStat live probe: provider error code ${error.code}');
    } catch (error) {
      debugPrint('FuelStat live probe: ${error.runtimeType}');
    }
  });
}
