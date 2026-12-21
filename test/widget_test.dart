import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'demo_flow_scenario.dart';
import 'package:ev_stat/features/stations/station_map.dart';

void main() {
  testWidgets(
      'full demo: entry, payments, redeem, stamp, home stats, logout, route guard',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(overrides: [
      authInitializationProvider.overrideWith((ref) async => false),
      authStateProvider.overrideWith((ref) => Stream.value(null)),
      stationMapInitiallyVisibleProvider.overrideWithValue(false),
    ], child: const FuelPayApp()));
    await tester.pumpAndSettle();
    await exerciseDemoFlow(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
