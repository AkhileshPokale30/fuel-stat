import 'dart:async';

import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/domain/models.dart' as domain;
import 'package:ev_stat/backend/repositories/repositories.dart';
import 'package:ev_stat/features/auth/auth_gate.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/auth/auth_repository.dart';
import 'package:ev_stat/features/onboarding/walkthrough_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class _Repository extends AuthRepository {
  int saves = 0;
  bool fail = false;
  Completer<void>? pending;
  @override
  Future<void> completeWalkthrough({required String userId}) async {
    expect(userId, 'alice');
    saves++;
    if (fail) throw StateError('private backend error');
    await pending?.future;
  }
}

supabase.User _nativeUser({bool completed = false}) => supabase.User(
    id: 'alice',
    appMetadata: const {},
    userMetadata: {
      'full_name': 'Alice',
      'fuelpay_walkthrough_completed': completed
    },
    aud: 'authenticated',
    createdAt: '2026-10-05T00:00:00Z');

class _MetadataAuth extends Fake implements supabase.GoTrueClient {
  supabase.User? user = _nativeUser();
  Map<String, dynamic>? attributes;
  Completer<supabase.UserResponse>? pending;
  final events = StreamController<supabase.AuthState>.broadcast();
  @override
  supabase.User? get currentUser => user;
  @override
  supabase.Session? get currentSession => user == null
      ? null
      : supabase.Session(
          accessToken: 'test-only', tokenType: 'bearer', user: user!);
  @override
  Stream<supabase.AuthState> get onAuthStateChange => events.stream;
  @override
  Future<supabase.UserResponse> updateUser(supabase.UserAttributes data,
      {String? emailRedirectTo}) async {
    attributes = data.toJson();
    if (pending != null) return pending!.future;
    user = _nativeUser(completed: true);
    return supabase.UserResponse.fromJson(user!.toJson());
  }
}

BackendView _view() => BackendView(
    user: const domain.AppUser(
        id: 'alice', displayName: 'Alice', email: 'alice@example.test'),
    vehicles: const [],
    stations: const [],
    feed: const TransactionFeed([]),
    account: const domain.RewardAccount(
        userId: 'alice',
        availablePoints: 0,
        lifetimePoints: 0,
        currentTier: domain.RewardTier.bronze,
        stampsCompleted: 0),
    progress: null,
    passport: null,
    rewards: const [],
    date: DateTime.utc(2026, 10, 5));

Widget _app(_Repository repository,
        {bool completed = false, BackendMode mode = BackendMode.supabase}) =>
    ProviderScope(overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(
          AuthUser(uid: 'alice', walkthroughCompleted: completed))),
      authRepositoryProvider.overrideWithValue(repository),
      backendModeProvider.overrideWithValue(mode),
      backendViewProvider.overrideWithValue(AsyncData(_view())),
    ], child: const MaterialApp(home: AuthGate(child: Text('Account home'))));

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('account loading blocks the tour; changing accounts restarts it',
      (tester) async {
    final events = StreamController<AuthUser?>.broadcast();
    final state =
        StateProvider<AsyncValue<BackendView>>((ref) => const AsyncLoading());
    final container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => events.stream),
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      backendViewProvider.overrideWith((ref) => ref.watch(state)),
      authRepositoryProvider.overrideWithValue(_Repository()),
    ]);
    addTearDown(events.close);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AuthGate(child: Text('Account home')))));
    events.add(const AuthUser(uid: 'alice'));
    await tester.pump();
    expect(find.byType(WalkthroughPage), findsNothing);
    container.read(state.notifier).state = AsyncData(_view());
    await tester.pumpAndSettle();
    await _tap(tester, 'Next');
    expect(find.text('Log your refills'), findsOneWidget);
    events.add(const AuthUser(uid: 'bob'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Fuel Stat'), findsOneWidget);
    expect(find.text('Account home'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('completion updates only own walkthrough metadata and retains identity',
      () async {
    final auth = _MetadataAuth();
    addTearDown(auth.events.close);
    await AuthRepository(auth: auth).completeWalkthrough(userId: 'alice');
    expect(auth.attributes?['data'], {'fuelpay_walkthrough_completed': true});
    expect(auth.attributes?['email'], isNull);
    expect(auth.attributes?['password'], isNull);
    expect(AuthUser.fromSupabase(auth.user!).walkthroughCompleted, true);
    auth.user = null;
    auth.attributes = null;
    await expectLater(
        AuthRepository(auth: auth).completeWalkthrough(userId: 'alice'),
        throwsStateError);
    expect(auth.attributes, isNull);
  });
  test('late completion after sign-out cannot unlock another account',
      () async {
    final auth = _MetadataAuth()..pending = Completer<supabase.UserResponse>();
    addTearDown(auth.events.close);
    final save =
        AuthRepository(auth: auth).completeWalkthrough(userId: 'alice');
    final assertion = expectLater(save, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    auth.user = null;
    auth.pending!.complete(
        supabase.UserResponse.fromJson(_nativeUser(completed: true).toJson()));
    await assertion;
  });
  test('completion event is not filtered out as a same-user token refresh',
      () async {
    final auth = _MetadataAuth();
    addTearDown(auth.events.close);
    final statuses = <bool>[];
    final subscription = AuthRepository(auth: auth)
        .authStateChanges()
        .listen((u) => statuses.add(u!.walkthroughCompleted));
    addTearDown(subscription.cancel);
    auth.events.add(supabase.AuthState(
        supabase.AuthChangeEvent.initialSession, auth.currentSession));
    auth.user = _nativeUser(completed: true);
    auth.events.add(supabase.AuthState(
        supabase.AuthChangeEvent.userUpdated, auth.currentSession));
    await Future<void>.delayed(Duration.zero);
    expect(statuses, [false, true]);
  });
  test('metadata is a strict non-security completion preference', () {
    supabase.User native(Map<String, dynamic> data) => supabase.User(
        id: 'alice',
        appMetadata: const {},
        userMetadata: data,
        aud: 'authenticated',
        createdAt: '2026-10-05T00:00:00Z');
    expect(AuthUser.fromSupabase(native({})).walkthroughCompleted, false);
    expect(
        AuthUser.fromSupabase(native({'fuelpay_walkthrough_completed': true}))
            .walkthroughCompleted,
        true);
    expect(
        AuthUser.fromSupabase(native({'fuelpay_walkthrough_completed': 'true'}))
            .walkthroughCompleted,
        false);
  });

  testWidgets(
      'first user sees walkthrough only after account is ready; finish reveals home',
      (tester) async {
    final repository = _Repository();
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Fuel Stat'), findsOneWidget);
    expect(find.text('Account home'), findsNothing);
    expect(repository.saves, 0);
    await _tap(tester, 'Next');
    expect(find.text('Log your refills'), findsOneWidget);
    await _tap(tester, 'Back');
    expect(find.text('Welcome to Fuel Stat'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await _tap(tester, 'Next');
    }
    expect(find.text('Build your Fuel Passport'), findsOneWidget);
    await _tap(tester, 'Get started');
    expect(repository.saves, 1);
    expect(find.text('Account home'), findsOneWidget);
  });

  testWidgets('returning completed user and local demo bypass the tour',
      (tester) async {
    final repository = _Repository();
    await tester.pumpWidget(_app(repository, completed: true));
    await tester.pumpAndSettle();
    expect(find.text('Account home'), findsOneWidget);
    expect(find.byType(WalkthroughPage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app(repository, mode: BackendMode.demo));
    await tester.pumpAndSettle();
    expect(find.text('Account home'), findsOneWidget);
    expect(repository.saves, 0);
  });

  testWidgets('Skip explicitly saves completion and does not award anything',
      (tester) async {
    final repository = _Repository();
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await _tap(tester, 'Skip');
    expect(repository.saves, 1);
    expect(find.text('Account home'), findsOneWidget);
  });

  testWidgets('failed completion stays on the tour with safe retry',
      (tester) async {
    final repository = _Repository()..fail = true;
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await _tap(tester, 'Skip');
    expect(find.text('Account home'), findsNothing);
    expect(find.textContaining('Could not save your progress'), findsOneWidget);
    expect(find.textContaining('private backend error'), findsNothing);
    repository.fail = false;
    await _tap(tester, 'Skip');
    expect(repository.saves, 2);
    expect(find.text('Account home'), findsOneWidget);
  });

  testWidgets('small screens and large text scroll without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _Repository();
    await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith(
              (ref) => Stream.value(const AuthUser(uid: 'alice'))),
          authRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(
            home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(2)),
                child: WalkthroughPage(
                    userId: 'alice', child: Text('Account home'))))));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await _tap(tester, 'Next');
      expect(tester.takeException(), isNull);
    }
    await _tap(tester, 'Get started');
    expect(tester.takeException(), isNull);
  });
}
