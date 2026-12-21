import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/domain/models.dart';
import 'package:ev_stat/backend/monthly_stats.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Home earning totals read the ledger in the India program month',
      () async {
    final entries = [
      RewardLedgerEntry(
          id: 'earn',
          userId: 'alice',
          type: LedgerEntryType.fuelEarn,
          points: 125,
          reason: 'Refill',
          createdAt: DateTime.utc(2026, 9, 30, 18, 30)),
      RewardLedgerEntry(
          id: 'redeem',
          userId: 'alice',
          type: LedgerEntryType.rewardRedeem,
          points: -500,
          reason: 'Redeem',
          createdAt: DateTime.utc(2026, 10, 1)),
      RewardLedgerEntry(
          id: 'old',
          userId: 'alice',
          type: LedgerEntryType.fuelEarn,
          points: 100,
          reason: 'Old refill',
          createdAt: DateTime.utc(2026, 9, 30, 18, 29)),
    ];
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      programDateProvider.overrideWithValue(DateTime.utc(2026, 10, 6)),
      rewardLedgerProvider.overrideWith((ref) => Stream.value(entries)),
    ]);
    addTearDown(container.dispose);
    final listener = container.listen(monthlyPointsEarnedProvider, (_, __) {});
    addTearDown(listener.close);
    await container.read(rewardLedgerProvider.future);
    expect(container.read(monthlyPointsEarnedProvider).requireValue, 125);
  });
  test('Home savings count fulfilled fuel rewards and exclude pending requests',
      () async {
    final date = DateTime.utc(2026, 10, 1);
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      programDateProvider.overrideWithValue(DateTime.utc(2026, 10, 6)),
      rewardCatalogueProvider.overrideWith((ref) => Stream.value(const [
            Reward(
                id: 'fuel',
                title: 'Fuel voucher',
                description: '',
                pointsCost: 500,
                type: 'fuelVoucher',
                valuePaise: 5000,
                active: true),
          ])),
      redemptionsProvider.overrideWith((ref) => Stream.value([
            RewardRedemption(
                id: 'done',
                userId: 'alice',
                rewardId: 'fuel',
                pointsSpent: 500,
                status: RedemptionStatus.fulfilled,
                redeemedAt: date),
            RewardRedemption(
                id: 'pending',
                userId: 'alice',
                rewardId: 'fuel',
                pointsSpent: 500,
                status: RedemptionStatus.pending,
                createdAt: date),
          ])),
    ]);
    addTearDown(container.dispose);
    final listener = container.listen(monthlySavingsPaiseProvider, (_, __) {});
    addTearDown(listener.close);
    await Future.wait([
      container.read(redemptionsProvider.future),
      container.read(rewardCatalogueProvider.future)
    ]);
    expect(container.read(monthlySavingsPaiseProvider).requireValue, 5000);
  });
}
