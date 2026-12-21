import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/fuel/demo_fuel_repository.dart';
import '../features/fuel/fuel_providers.dart';
import 'backend_providers.dart';
import 'domain/models.dart';

bool _inMonth(DateTime? date, DateTime month) {
  if (date == null) return false;
  final india = date.toUtc().add(const Duration(hours: 5, minutes: 30));
  return india.year == month.year && india.month == month.month;
}

final monthlyPointsEarnedProvider = Provider<AsyncValue<int>>((ref) {
  if (ref.watch(backendModeProvider) == BackendMode.demo) {
    return AsyncData(ref.watch(fuelProvider).monthlyPoints);
  }
  final month = ref.watch(programDateProvider);
  return ref.watch(rewardLedgerProvider).whenData((ledger) => ledger
      .where((e) =>
          const [
            LedgerEntryType.fuelEarn,
            LedgerEntryType.missionBonus,
            LedgerEntryType.bonus
          ].contains(e.type) &&
          e.points > 0 &&
          _inMonth(e.createdAt, month))
      .fold(0, (sum, e) => sum + e.points));
});

/// Real savings need fulfilled fuel rewards, never a pending redemption or an
/// estimated cash value for points. Unknown catalogue values remain unavailable.
final monthlySavingsPaiseProvider = Provider<AsyncValue<int?>>((ref) {
  if (ref.watch(backendModeProvider) == BackendMode.demo) {
    return const AsyncData(DemoFuelRepository.savingsThisMonth * 100);
  }
  final month = ref.watch(programDateProvider);
  final requests = ref.watch(redemptionsProvider);
  final rewards = ref.watch(rewardCatalogueProvider);
  if (requests.hasError) {
    return AsyncError(requests.error!, requests.stackTrace!);
  }
  if (rewards.hasError) return AsyncError(rewards.error!, rewards.stackTrace!);
  if (requests.isLoading || rewards.isLoading) return const AsyncLoading();
  var savings = 0;
  for (final request in requests.requireValue) {
    if (request.status != RedemptionStatus.fulfilled ||
        !_inMonth(request.redeemedAt, month)) {
      continue;
    }
    final reward =
        rewards.requireValue.where((r) => r.id == request.rewardId).firstOrNull;
    if (reward == null) return const AsyncData(null);
    if (const ['fuelVoucher', 'fuelCashback', 'cashback']
        .contains(reward.type)) {
      if (reward.valuePaise == null) return const AsyncData(null);
      savings += reward.valuePaise!;
    }
  }
  return AsyncData(savings);
});
