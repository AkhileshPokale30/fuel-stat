import 'dart:async';
import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/core/config/router.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/auth/auth_repository.dart';
import 'package:ev_stat/main.dart';
import 'package:ev_stat/features/fuel/fuel_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements AuthUser {
  @override
  String get uid => 'test-member';
  @override
  String get displayName => 'Test Member';
  @override
  String get email => 'member@example.test';
}

class _GoogleAuth extends AuthRepository {
  _GoogleAuth(this.events);
  final StreamController<AuthUser?> events;
  @override
  Future<void> signInWithGoogle() async {
    events.add(_User());
  }
}

void main() {
  testWidgets(
      'Google success redirects from login, preserves identity; auth loss guards detail',
      (tester) async {
    final events = StreamController<AuthUser?>();
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.demo),
      authInitializationProvider.overrideWith((ref) async => true),
      authStateProvider.overrideWith((ref) => events.stream),
      authRepositoryProvider.overrideWithValue(_GoogleAuth(events)),
    ]);
    addTearDown(container.dispose);
    addTearDown(events.close);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const FuelPayApp()));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    events.add(null);
    await tester.pumpAndSettle();
    expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/login');
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/');
    expect(find.text('Good evening, Test'), findsOneWidget);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/');
    container.read(routerProvider).push('/station/hp');
    await tester.pumpAndSettle();
    container.read(fuelProvider.notifier).redeem('cashback');
    expect(container.read(fuelProvider).pointsBalance, 1950);
    events.add(null);
    await tester.pumpAndSettle();
    expect(container.read(fuelProvider).pointsBalance, 2450);
    expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/login');
    expect(find.text('Continue with Google'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('Supabase failure still allows debug demo entry', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      authInitializationProvider
          .overrideWith((ref) async => throw StateError('offline')),
      authStateProvider
          .overrideWith((ref) => Stream.error(StateError('offline'))),
    ], child: const FuelPayApp()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue as Demo User'));
    await tester.tap(find.text('Continue as Demo User'));
    await tester.pumpAndSettle();
    expect(find.text('18.4 L / 30 L'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
