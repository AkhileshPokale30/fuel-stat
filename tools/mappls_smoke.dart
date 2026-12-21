// Android-only map smoke entry. No backend requests, sign-in or real transactions.
// Build with flutter build apk --debug -t tools/mappls_smoke.dart.
// Uses the same package/certificate/licence and map code as the normal app.
import 'package:ev_stat/core/config/router.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/main.dart';
import 'package:ev_stat/features/stations/station_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer(overrides: [
    authInitializationProvider.overrideWith((ref) async => false),
    authStateProvider.overrideWith((ref) => Stream.value(null)),
    demoSessionProvider.overrideWith((ref) => true),
    stationMapBuilderProvider.overrideWithValue(
        (request) => StationMapCanvas(request: request, enabled: true)),
  ]);
  container.read(routerProvider).go('/stations');
  runApp(UncontrolledProviderScope(
      container: container, child: const FuelPayApp()));
}
