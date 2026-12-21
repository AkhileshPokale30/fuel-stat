import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/domain/models.dart' as domain;
import 'package:ev_stat/backend/presentation_adapter.dart';
import 'package:ev_stat/backend/repositories/redemption_support.dart';
import 'package:ev_stat/backend/repositories/repositories.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/fuel/fuel_providers.dart';
import 'package:ev_stat/features/rewards/reward_models.dart';
import 'package:ev_stat/features/wallet/wallet_page.dart';
import 'package:ev_stat/features/auth/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements AuthUser {
  @override
  String get uid => 'alice';
}

class _Service implements RedemptionService {
  final requests = <String>[];
  void Function()? onFirst;
  bool failFirst = false;
  @override
  Future<String> redeem(
      {required String rewardId, required String requestId}) async {
    expect(rewardId, 'voucher');
    requests.add(requestId);
    if (requests.length == 1) {
      onFirst?.call();
      if (failFirst) {
        throw const RedemptionFailure(
            'Unable to confirm. Retry the same request.');
      }
    }
    return 'server-redemption-id';
  }
}

BackendView view(int points) => BackendView(
      user: const domain.AppUser(
          id: 'alice', displayName: 'Alice', email: 'alice@example.test'),
      vehicles: const [],
      stations: const [],
      feed: const TransactionFeed([]),
      account: domain.RewardAccount(
          userId: 'alice',
          availablePoints: points,
          lifetimePoints: 100,
          currentTier: domain.RewardTier.bronze,
          stampsCompleted: 0),
      progress: null,
      passport: null,
      rewards: const [],
      date: DateTime.utc(2026, 10, 3),
    );

void main() {
  for (final mode in [BackendMode.supabase]) {
    for (final lostResponse in [false, true]) {
      testWidgets(
          lostResponse
              ? '${mode.name}: lost response retries same ID even after streamed balance falls below cost'
              : '${mode.name}: successful server response does not locally debit the authoritative balance',
          (tester) async {
        tester.view.physicalSize = const Size(900, 1500);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final state = StateProvider<BackendView>((ref) => view(100));
        final service = _Service()..failFirst = lostResponse;
        final container = ProviderContainer(overrides: [
          backendModeProvider.overrideWithValue(mode),
          authStateProvider.overrideWith((ref) => Stream.value(_User())),
          backendViewProvider
              .overrideWith((ref) => AsyncData(ref.watch(state))),
          displayRewardsProvider.overrideWithValue(
              const [FuelReward('voucher', 'Test voucher', 75)]),
          redemptionsProvider.overrideWith((ref) => Stream.value(const [])),
          redemptionServiceProvider.overrideWithValue(service),
        ]);
        addTearDown(container.dispose);
        service.onFirst = lostResponse
            ? () => container.read(state.notifier).state = view(25)
            : null;
        await tester.pumpWidget(UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: WalletPage())));
        await tester.pumpAndSettle();
        await tester.tap(find.text('REDEEM'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('CONFIRM REDEMPTION'));
        await tester.pumpAndSettle();
        if (lostResponse) {
          expect(container.read(fuelProvider).pointsBalance, 25);
          expect(find.text('RETRY REQUEST'), findsOneWidget);
          await tester.tap(find.text('RETRY REQUEST'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('CONFIRM REDEMPTION'));
          await tester.pumpAndSettle();
          expect(service.requests.length, 2);
          expect(service.requests[0], service.requests[1]);
        }
        expect(find.text('Redemption request submitted'), findsOneWidget);
        expect(container.read(fuelProvider).pointsBalance,
            lostResponse ? 25 : 100);
        expect(container.read(redemptionRequestIdsProvider), isEmpty);
        await tester.tap(find.text('DONE'));
        await tester.pumpAndSettle();
      });
    }
  }
}
