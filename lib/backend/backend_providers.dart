import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../core/config/supabase_config.dart';
import '../features/auth/auth_providers.dart';
import 'domain/models.dart';
import 'repositories/repositories.dart';
import 'repositories/supabase_repositories.dart';

enum BackendMode { demo, supabase }

BackendMode backendModeFromEnvironment(String value) => switch (value) {
      'demo' => BackendMode.demo,
      'supabase' => BackendMode.supabase,
      _ => throw StateError('Unsupported BACKEND_MODE'),
    };

/// Real accounts now use Supabase Auth and Supabase data only.
final backendModeProvider = Provider<BackendMode>((ref) {
  if (ref.watch(demoSessionProvider)) return BackendMode.demo;
  return backendModeFromEnvironment(
      const String.fromEnvironment('BACKEND_MODE', defaultValue: 'supabase'));
});

final backendAccountLabelProvider =
    Provider<String>((ref) => switch (ref.watch(backendModeProvider)) {
          BackendMode.demo => 'DEMO PROGRAM',
          BackendMode.supabase => 'FUEL STAT ACCOUNT',
        });

final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  final uid =
      ref.watch(authStateProvider.select((state) => state.valueOrNull?.uid));
  if (uid == null) throw StateError('Sign in before using the backend');
  final client = SupabaseBootstrap.clientForUser(uid);
  final auth = SupabaseBootstrap.client.auth;
  final tokens = auth.onAuthStateChange.listen((event) async {
    if (event.session?.user.id != uid) return;
    try {
      final token = await supabaseAccessToken(auth, expectedUserId: uid);
      if (token != null && auth.currentSession?.user.id == uid) {
        await client.realtime.setAuth(token);
      }
    } catch (_) {
      // Identity guards fail safely without logging credentials.
    }
  }, onError: (Object _) {});
  ref.onDispose(() {
    unawaited(tokens.cancel());
    unawaited(client.dispose());
  });
  return client;
});
final supabaseSessionProvider = Provider<SupabaseSession>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) throw StateError('Sign in before using the backend');
  return SupabaseSession(ref.watch(supabaseClientProvider),
      SupabaseBootstrap.client.auth, user.uid);
});

final userRepositoryProvider = Provider<UserRepository>(
    (ref) => SupabaseUserRepository(ref.watch(supabaseSessionProvider)));
final vehicleRepositoryProvider = Provider<VehicleRepository>(
    (ref) => SupabaseVehicleRepository(ref.watch(supabaseSessionProvider)));
final stationRepositoryProvider = Provider<StationRepository>(
    (ref) => SupabaseStationRepository(ref.watch(supabaseSessionProvider)));
final fuelTransactionRepositoryProvider = Provider<FuelTransactionRepository>(
    (ref) =>
        SupabaseFuelTransactionRepository(ref.watch(supabaseSessionProvider)));
final rewardsRepositoryProvider = Provider<RewardsRepository>(
    (ref) => SupabaseRewardsRepository(ref.watch(supabaseSessionProvider)));
final passportRepositoryProvider = Provider<PassportRepository>(
    (ref) => SupabasePassportRepository(ref.watch(supabaseSessionProvider)));
final redemptionServiceProvider = Provider<RedemptionService>(
    (ref) => SupabaseRedemptionService(ref.watch(supabaseSessionProvider)));

/// Retain an unacknowledged intent across screen navigation/network retries.
/// Switching identity/mode discards it; it never mutates authoritative balances.
final redemptionRequestIdsProvider = Provider<Map<String, String>>((ref) {
  ref.watch(authStateProvider.select((state) => state.valueOrNull?.uid));
  ref.watch(backendModeProvider);
  return {};
});

final ensureUserProvider = FutureProvider.autoDispose<void>((ref) async {
  try {
    await ref.watch(userRepositoryProvider).ensureCurrentUser();
  } catch (error, stack) {
    if (kDebugMode) debugPrint('Profile bootstrap failed: $error\n$stack');
    rethrow;
  }
});

/// A silent initial connection cannot leave an infinite spinner. Later listener
/// silence is normal; preserve the authenticated polling/Realtime listeners.
Stream<T> _bounded<T>(Stream<T> source) => Stream<T>.multi((controller) {
      var receivedEvent = false;
      late final StreamSubscription<T> subscription;
      final timer = Timer(const Duration(seconds: 15), () {
        subscription.cancel();
        controller
            .addError(TimeoutException('Backend initial response timed out'));
        controller.close();
      });
      subscription = source.listen((event) {
        receivedEvent = true;
        timer.cancel();
        controller.add(event);
      }, onError: (Object error, StackTrace stack) {
        receivedEvent = true;
        timer.cancel();
        if (kDebugMode) debugPrint('Backend listener failed: $error\n$stack');
        controller.addError(error, stack);
      }, onDone: () {
        timer.cancel();
        if (!receivedEvent) {
          controller.addError(StateError('Backend stream closed without data'));
        }
        controller.close();
      });
      controller.onCancel = () {
        timer.cancel();
        subscription.cancel();
      };
    });

final appUserProvider = StreamProvider.autoDispose<AppUser?>((ref) async* {
  final repository = ref.watch(userRepositoryProvider);
  await ref.watch(ensureUserProvider.future);
  yield* _bounded(repository.watchCurrentUser());
});
final vehiclesProvider =
    StreamProvider.autoDispose<List<Vehicle>>((ref) async* {
  final repository = ref.watch(vehicleRepositoryProvider);
  await ref.watch(ensureUserProvider.future);
  yield* _bounded(repository.getVehicles());
});
final stationsProvider =
    StreamProvider.autoDispose<List<FuelStation>>((ref) async* {
  yield* _bounded(ref.watch(stationRepositoryProvider).getStations());
});
final transactionFeedProvider =
    StreamProvider.autoDispose<TransactionFeed>((ref) async* {
  yield* _bounded(
      ref.watch(fuelTransactionRepositoryProvider).getTransactions());
});
final rewardAccountProvider =
    StreamProvider.autoDispose<RewardAccount?>((ref) async* {
  final repository = ref.watch(rewardsRepositoryProvider);
  await ref.watch(ensureUserProvider.future);
  yield* _bounded(repository.watchAccount());
});
final rewardCatalogueProvider =
    StreamProvider.autoDispose<List<Reward>>((ref) async* {
  yield* _bounded(ref.watch(rewardsRepositoryProvider).getRewards());
});
final rewardLedgerProvider =
    StreamProvider.autoDispose<List<RewardLedgerEntry>>((ref) async* {
  yield* _bounded(ref.watch(rewardsRepositoryProvider).watchLedger());
});
final redemptionsProvider =
    StreamProvider.autoDispose<List<RewardRedemption>>((ref) async* {
  yield* _bounded(ref.watch(rewardsRepositoryProvider).getRedemptions());
});

/// India program calendar. Dependency injection allows deterministic tests.
final programDateProvider = Provider<DateTime>((ref) {
  final date =
      DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  final midnight = DateTime.utc(date.year, date.month, date.day + 1);
  final timer = Timer(midnight.difference(date), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return date;
});
final monthlyProgressProvider =
    StreamProvider.autoDispose<MonthlyProgress?>((ref) async* {
  final date = ref.watch(programDateProvider);
  yield* _bounded(ref
      .watch(passportRepositoryProvider)
      .watchMonthlyProgress(date.year, date.month));
});
final passportProvider =
    StreamProvider.autoDispose<FuelPassport?>((ref) async* {
  yield* _bounded(ref
      .watch(passportRepositoryProvider)
      .watchPassport(ref.watch(programDateProvider).year));
});

/// Fully typed aggregate for the presentation adapter, not a persistent model.
class BackendView {
  const BackendView({
    required this.user,
    required this.vehicles,
    required this.stations,
    required this.feed,
    required this.account,
    required this.progress,
    required this.passport,
    required this.rewards,
    required this.date,
  });
  final AppUser user;
  final List<Vehicle> vehicles;
  final List<FuelStation> stations;
  final TransactionFeed feed;
  final RewardAccount account;
  final MonthlyProgress? progress;
  final FuelPassport? passport;
  final List<Reward> rewards;
  final DateTime date;
}

final backendViewProvider =
    Provider.autoDispose<AsyncValue<BackendView>>((ref) {
  final user = ref.watch(appUserProvider);
  final vehicles = ref.watch(vehiclesProvider);
  final stations = ref.watch(stationsProvider);
  final feed = ref.watch(transactionFeedProvider);
  final account = ref.watch(rewardAccountProvider);
  final progress = ref.watch(monthlyProgressProvider);
  final passport = ref.watch(passportProvider);
  final rewards = ref.watch(rewardCatalogueProvider);
  final values = <AsyncValue<Object?>>[
    user,
    vehicles,
    stations,
    feed,
    account,
    progress,
    passport,
    rewards,
  ];
  for (final value in values) {
    if (value.hasError) return AsyncError(value.error!, value.stackTrace!);
  }
  if (values.any((value) => value.isLoading)) return const AsyncLoading();
  if (user.valueOrNull == null || account.valueOrNull == null) {
    return AsyncError(
        StateError('Missing profile or reward account'), StackTrace.current);
  }
  return AsyncData(BackendView(
    user: user.requireValue!,
    vehicles: vehicles.requireValue,
    stations: stations.requireValue,
    feed: feed.requireValue,
    account: account.requireValue!,
    progress: progress.requireValue,
    passport: passport.requireValue,
    rewards: rewards.requireValue,
    date: ref.watch(programDateProvider),
  ));
});

void retryBackend(WidgetRef ref) {
  ref.invalidate(ensureUserProvider);
  ref.invalidate(appUserProvider);
  ref.invalidate(vehiclesProvider);
  ref.invalidate(stationsProvider);
  ref.invalidate(transactionFeedProvider);
  ref.invalidate(rewardAccountProvider);
  ref.invalidate(monthlyProgressProvider);
  ref.invalidate(passportProvider);
  ref.invalidate(rewardCatalogueProvider);
}
