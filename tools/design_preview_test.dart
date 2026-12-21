// Run: flutter test tools/design_preview_test.dart --concurrency=1
// Writes local demo previews to build/design-preview; never contacts a backend.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ev_stat/features/stations/station_map.dart';

void main() {
  testWidgets('mobile design previews and reward/payment sections',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
        key: boundaryKey,
        child: ProviderScope(overrides: [
          authInitializationProvider.overrideWith((ref) async => false),
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          stationMapInitiallyVisibleProvider.overrideWithValue(false),
        ], child: const FuelPayApp())));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue as Demo User'));
    await tester.tap(find.text('Continue as Demo User'));
    await tester.pumpAndSettle();

    Future<void> capture(String name) async {
      expect(tester.takeException(), isNull);
      final boundary = boundaryKey.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final rendered = await boundary.toImage(pixelRatio: 2);
        final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/design-preview/$name.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        rendered.dispose();
      });
    }

    Future<void> tab(String label) async {
      await tester.tap(find
          .descendant(
              of: find.byType(NavigationBar), matching: find.text(label))
          .first);
      await tester.pumpAndSettle();
    }

    await capture('home');
    await tab('Fuel Points');
    await capture('rewards');
    await tester.tap(find.text('Offers'));
    await tester.pumpAndSettle();
    expect(find.text('More good stops, coming soon.'), findsOneWidget);
    await capture('offers');
    await tester.ensureVisible(find.text('Stamps'));
    await tester.tap(find.text('Stamps'));
    await tester.pumpAndSettle();
    expect(find.text('VIEW UPGRADE PATH'), findsOneWidget);
    await capture('stamps');
    await tab('Stations');
    await capture('stations');
    await tab('Pay');
    await capture('pay');
    await tester.tap(find.text('Membership'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('payment-amount')), findsNothing);
    await capture('membership');
    await tab('Profile');
    await capture('profile');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
