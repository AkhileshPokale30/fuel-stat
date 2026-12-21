import 'dart:async';

import 'package:ev_stat/backend/backend_gate.dart';
import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/domain/models.dart' as domain;
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/backend/repositories/supabase_repositories.dart';
import 'package:ev_stat/backend/repositories/repositories.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart' as ui;
import 'package:ev_stat/features/fuel/fuel_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;
import 'package:ev_stat/features/auth/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements AuthUser {
  _User(this.id);
  final String id;
  @override
  String get uid => id;
}

class _NativeUser extends Fake implements supabase.User {
  _NativeUser(this.id);
  @override
  final String id;
}

class _Auth extends Fake implements supabase.GoTrueClient {
  supabase.User? user;
  @override
  supabase.Session? get currentSession => user == null
      ? null
      : supabase.Session(
          accessToken: 'test-only', tokenType: 'bearer', user: user!);
}

class _SilentUserRepository extends Fake implements UserRepository {
  _SilentUserRepository(this.stream);
  final Stream<domain.AppUser?> stream;
  @override
  Stream<domain.AppUser?> watchCurrentUser() => stream;
}

BackendView fixture({
  domain.TransactionStatus status = domain.TransactionStatus.pending,
  bool cached = false,
  Set<String> queued = const {},
  String? verificationMethod,
}) =>
    BackendView(
      user: const domain.AppUser(
          id: 'alice', displayName: 'Alice', email: 'alice@example.test'),
      vehicles: const [],
      stations: const [],
      feed: TransactionFeed([
        domain.FuelTransaction(
            id: 'transaction',
            userId: 'alice',
            vehicleId: 'vehicle',
            stationId: 'station',
            fuelType: domain.FuelType.petrol,
            amountPaise: 100000,
            quantityMl: 10000,
            pricePerLitrePaise: 10000,
            status: status,
            pointsEarned: 100,
            verificationMethod: verificationMethod,
            createdAt: DateTime.utc(2026, 10, 2),
            verifiedAt: status == domain.TransactionStatus.verified
                ? DateTime.utc(2026, 10, 2)
                : null),
      ], pendingWriteIds: queued, isFromCache: cached),
      account: const domain.RewardAccount(
          userId: 'alice',
          availablePoints: 0,
          lifetimePoints: 0,
          currentTier: domain.RewardTier.bronze,
          stampsCompleted: 0),
      progress: null,
      passport: null,
      rewards: const [],
      date: DateTime.utc(2026, 10, 2),
    );

void main() {
  test('development verification is explicitly labeled; rejection stays safe',
      () {
    final development = BackendFuelSnapshot(fixture(
        status: domain.TransactionStatus.verified,
        verificationMethod: 'development_structural'));
    expect(development.transactions.single.statusMessage,
        'DEVELOPMENT VERIFICATION · not proof of a fuel purchase');
    expect(development.transactions.single.pointsEarned, 100);
    final rejected =
        BackendFuelSnapshot(fixture(status: domain.TransactionStatus.rejected));
    expect(rejected.transactions.single.statusLabel,
        'Refill could not be verified.');
    expect(rejected.transactions.single.statusMessage, isNull);
  });
  test('pending records grant no points, mission completion, or demo stamps',
      () {
    final snapshot = BackendFuelSnapshot(fixture());
    expect(snapshot.transactions.single.verified, false);
    expect(snapshot.transactions.single.pointsEarned, 0);
    expect(snapshot.transactions.single.statusLabel, 'Verifying refill…');
    expect(snapshot.pointsBalance, 0);
    expect(snapshot.monthlyPoints, 0);
    expect(snapshot.octoberComplete, false);
    expect(snapshot.stampAwarded, false);
    expect(snapshot.annualRewardUnlocked, false);
    expect(snapshot.account.stampsCompleted, 0);
    expect(snapshot.passport.where((month) => month.completed), isEmpty);
    expect(snapshot.totalLitres, 0);
  });
  test('cache metadata and queued writes are distinct from server verification',
      () {
    final cached = BackendFuelSnapshot(
        fixture(status: domain.TransactionStatus.verified, cached: true));
    expect(cached.transactions.single.verified, true);
    expect(cached.transactions.single.statusLabel, 'Verified · cached');
    final queued = BackendFuelSnapshot(fixture(
        status: domain.TransactionStatus.verified, queued: {'transaction'}));
    expect(queued.transactions.single.verified, false);
    expect(queued.transactions.single.pointsEarned, 0);
    expect(queued.transactions.single.statusLabel, 'Pending · waiting to sync');
    for (final status in [
      domain.TransactionStatus.rejected,
      domain.TransactionStatus.reversed
    ]) {
      final snapshot = BackendFuelSnapshot(fixture(status: status));
      expect(snapshot.transactions.single.verified, false);
      expect(snapshot.transactions.single.pointsEarned, 0);
      expect(snapshot.monthlyPoints, 0);
    }
  });
  test('a repository session rejects absent or changed Supabase identity', () {
    final auth = _Auth()..user = _NativeUser('alice');
    final client =
        supabase.SupabaseClient('https://test.invalid', 'sb_publishable_test');
    addTearDown(client.dispose);
    final session = SupabaseSession(client, auth, 'alice');
    expect(session.uid, 'alice');
    auth.user = _NativeUser('bob');
    expect(() => session.uid, throwsStateError);
    auth.user = null;
    expect(() => session.uid, throwsStateError);
  });
  test(
      'real-mode legacy controller cannot verify, redeem or reset real records',
      () {
    final view = fixture();
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      backendViewProvider.overrideWithValue(AsyncData(view)),
      authStateProvider.overrideWith((ref) => Stream.value(_User('alice'))),
    ]);
    addTearDown(container.dispose);
    final controller = container.read(fuelProvider.notifier);
    expect(
        () => controller.refill(
            stationId: 'station', fuelType: ui.FuelType.petrol, amount: 1000),
        throwsStateError);
    expect(() => controller.redeem('reward'), throwsStateError);
    controller.reset();
    expect(container.read(fuelProvider).transactions.single.id, 'transaction');
    expect(container.read(fuelProvider).pointsBalance, 0);
  });
  testWidgets(
      'backend error shows safe retry state and hides protected content',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          backendModeProvider.overrideWithValue(BackendMode.supabase),
          backendViewProvider.overrideWithValue(AsyncError(
              StateError('private Supabase details'), StackTrace.current)),
        ],
        child: const MaterialApp(
            home: BackendGate(child: Text('protected data')))));
    expect(find.text('TRY AGAIN'), findsOneWidget);
    expect(find.text('SIGN OUT'), findsOneWidget);
    expect(find.text('protected data'), findsNothing);
    expect(find.textContaining('private Supabase details'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
  testWidgets('backend loading/data transition and empty-account state',
      (tester) async {
    final state =
        StateProvider<AsyncValue<BackendView>>((ref) => const AsyncLoading());
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      backendViewProvider.overrideWith((ref) => ref.watch(state)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
            home: BackendGate(child: Text('account ready')))));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('account ready'), findsNothing);
    container.read(state.notifier).state = AsyncData(fixture());
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('account ready'), findsOneWidget);
  });
  testWidgets('a silent initial backend listener times out into retry',
      (tester) async {
    final source = StreamController<domain.AppUser?>();
    final container = ProviderContainer(overrides: [
      ensureUserProvider.overrideWith((ref) async {}),
      userRepositoryProvider
          .overrideWithValue(_SilentUserRepository(source.stream)),
    ]);
    addTearDown(container.dispose);
    addTearDown(source.close);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Consumer(builder: (context, ref, _) {
        return ref.watch(appUserProvider).when(
              loading: () => const CircularProgressIndicator(),
              error: (_, __) => const Text('retry'),
              data: (_) => const Text('ready'),
            );
      })),
    ));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    expect(find.text('retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
  testWidgets('unexpected closed listener does not leave infinite loading',
      (tester) async {
    final container = ProviderContainer(overrides: [
      ensureUserProvider.overrideWith((ref) async {}),
      userRepositoryProvider
          .overrideWithValue(_SilentUserRepository(const Stream.empty())),
    ]);
    addTearDown(container.dispose);
    final subscription = container.listen(appUserProvider, (_, __) {});
    addTearDown(subscription.close);
    await tester.pump();
    expect(container.read(appUserProvider).hasError, true);
  });
}
