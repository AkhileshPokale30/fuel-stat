import 'package:ev_stat/features/fuel/fuel_providers.dart';
import 'package:ev_stat/core/config/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared by host widget tests and the actual Android integration test.
Future<void> exerciseDemoFlow(WidgetTester tester) async {
  Future<void> tapText(String text) async {
    final matches = find.text(text);
    for (var i = 0; i < 35 && matches.evaluate().isEmpty; i++) {
      await tester.drag(
          find
              .byWidgetPredicate((widget) =>
                  widget is Scrollable && widget.axis == Axis.vertical)
              .last,
          const Offset(0, -240));
      await tester.pumpAndSettle();
    }
    final target = matches.first;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> tab(String text) async {
    await tester.tap(find
        .descendant(of: find.byType(NavigationBar), matching: find.text(text))
        .first);
    await tester.pumpAndSettle();
  }

  await tapText('Continue as Demo User');
  expect(find.text('Good evening, Arjun'), findsOneWidget);
  expect(find.text('18.4 L / 30 L'), findsOneWidget);
  final container =
      ProviderScope.containerOf(tester.element(find.byType(NavigationBar)));
  await tab('Stations');
  expect(find.text('IndianOil Indiranagar'), findsNothing);
  // Loyalty/payment simulation remains separate from real online pump discovery.
  await tab('Pay');
  expect(find.text('Pay'), findsWidgets);
  expect(find.text('IndianOil Indiranagar'), findsOneWidget);
  await tapText('PAY \u20b91,000');
  expect(container.read(fuelProvider).pointsBalance, 2575);
  await tester.drag(
      find
          .byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axis == Axis.vertical)
          .last,
      const Offset(0, 3000));
  await tester.pumpAndSettle();
  expect(find.text('REFILL VERIFIED'), findsOneWidget);
  expect(container.read(fuelProvider).pointsBalance, 2575);
  expect(container.read(fuelProvider).qualifyingLitres, closeTo(27.942, 0.001));
  await tab('Home');
  expect(find.text('27.94 L / 30 L'), findsOneWidget);
  await tab('Fuel Points');
  await tapText('REDEEM');
  await tester.tap(find.text('CANCEL'));
  await tester.pumpAndSettle();
  expect(container.read(fuelProvider).pointsBalance, 2575);
  await tapText('REDEEM');
  await tester.tap(find.text('CONFIRM REDEMPTION'));
  await tester.pumpAndSettle();
  expect(find.text('\u20b950 Fuel Cashback unlocked'), findsOneWidget);
  expect(container.read(fuelProvider).pointsBalance, 2075);
  await tester.tap(find.text('DONE'));
  await tester.pumpAndSettle();
  await tab('Pay');
  await tester.drag(
      find
          .byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axis == Axis.vertical)
          .last,
      const Offset(0, 3000));
  await tester.pumpAndSettle();
  await tapText('NEW PAYMENT');
  await tester.enterText(find.byKey(const Key('payment-amount')), '500');
  await tester.pumpAndSettle();
  await tapText('PAY \u20b9500');
  await tester.drag(
      find
          .byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axis == Axis.vertical)
          .last,
      const Offset(0, 3000));
  await tester.pumpAndSettle();
  expect(find.textContaining('Fuel Stamp Unlocked'), findsOneWidget);
  expect(container.read(fuelProvider).account.stampsCompleted, 8);
  await tab('Home');
  expect(find.text('MONTHLY TANK COMPLETE'), findsOneWidget);
  await tapText('OPEN FUEL PASSPORT');
  expect(find.text('8 / 12 STAMPS'), findsOneWidget);
  container.read(routerProvider).pop();
  await tester.pumpAndSettle();
  await tab('Profile');
  await tapText('LOG OUT');
  expect(find.text('Continue as Demo User'), findsOneWidget);
  expect(container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/login');
  container.read(routerProvider).go('/station/hp');
  await tester.pumpAndSettle();
  expect(find.text('Continue as Demo User'), findsOneWidget);
  expect(container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/login');
  container.read(routerProvider).go('/pay?station=hp');
  await tester.pumpAndSettle();
  expect(container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/login');
  await tapText('Continue as Demo User');
  expect(find.text('18.4 L / 30 L'), findsOneWidget);
  expect(container.read(fuelProvider).pointsBalance, 2450);
  expect(tester.takeException(), isNull);
}
