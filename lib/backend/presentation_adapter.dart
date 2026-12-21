import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/fuel/demo_fuel_repository.dart';
import '../features/fuel/fuel_models.dart' as ui;
import '../features/fuel/fuel_providers.dart';
import '../features/rewards/reward_models.dart' as ui;
import 'backend_providers.dart';
import 'domain/models.dart' as domain;
import 'domain/reward_policy.dart';

final currentVehicleProvider = Provider<ui.Vehicle?>((ref) {
  if (ref.watch(backendModeProvider) == BackendMode.demo) {
    return ref.watch(fuelProvider).vehicle;
  }
  final vehicles = ref.watch(vehiclesProvider).valueOrNull;
  if (vehicles == null || vehicles.isEmpty) return null;
  final v = vehicles.single;
  return ui.Vehicle(
      id: v.id,
      nickname: v.nickname,
      registrationNumber: v.registrationNumber,
      vehicleType: v.vehicleType,
      fuelType: ui.FuelType.values.byName(v.fuelType.name),
      make: v.make,
      model: v.model,
      modelYear: v.modelYear);
});

ui.FuelStation stationForDisplay(domain.FuelStation station) => ui.FuelStation(
      id: station.id,
      name: station.name,
      brand: station.brand,
      area: station.address,
      distanceKm: 0,
      rating: 0,
      petrolPrice: FuelUnits.rupeesForDisplay(station.petrolPricePaise),
      dieselPrice: FuelUnits.rupeesForDisplay(station.dieselPricePaise),
      isPartner: station.isPartner,
      mapplsPin: station.mapplsPin,
      latitude: station.latitude,
      longitude: station.longitude,
    );

final displayStationsProvider = Provider<List<ui.FuelStation>>((ref) {
  if (ref.watch(backendModeProvider) == BackendMode.demo) {
    return DemoFuelRepository.stations;
  }
  return ref
          .watch(stationsProvider)
          .valueOrNull
          ?.map(stationForDisplay)
          .toList() ??
      const [];
});
final displayRewardsProvider = Provider<List<ui.FuelReward>>((ref) {
  if (ref.watch(backendModeProvider) == BackendMode.demo) {
    return DemoFuelRepository.rewards;
  }
  return ref
          .watch(rewardCatalogueProvider)
          .valueOrNull
          ?.map((r) => ui.FuelReward(r.id, r.title, r.pointsCost))
          .toList() ??
      const [];
});

/// Display-only compatibility adapter. No calculations here write a backend.
/// Backend reward/progress/passport documents, not client estimates, supply
/// awarded totals, mission flags, and completed stamps.
class BackendFuelSnapshot extends FuelSnapshot {
  BackendFuelSnapshot(this.view)
      : super(
          vehicle: null,
          transactions: view.feed.transactions.map((transaction) {
            final station =
                view.stations.where((s) => s.id == transaction.stationId);
            return ui.FuelTransaction(
              id: transaction.id,
              stationId: transaction.stationId,
              stationName:
                  station.isEmpty ? transaction.stationId : station.first.name,
              vehicleId: transaction.vehicleId,
              fuelType: ui.FuelType.values.byName(transaction.fuelType.name),
              amount: FuelUnits.rupeesForDisplay(transaction.amountPaise),
              litres: FuelUnits.litresForDisplay(transaction.quantityMl),
              pricePerLitre:
                  FuelUnits.rupeesForDisplay(transaction.pricePerLitrePaise),
              timestamp: transaction.createdAt ?? view.date,
              pointsEarned:
                  transaction.status == domain.TransactionStatus.verified &&
                          !view.feed.pendingWriteIds.contains(transaction.id)
                      ? transaction.pointsEarned
                      : 0,
              verified:
                  transaction.status == domain.TransactionStatus.verified &&
                      !view.feed.pendingWriteIds.contains(transaction.id),
              isPartner: station.isNotEmpty && station.first.isPartner,
              statusLabel: view.feed.pendingWriteIds.contains(transaction.id)
                  ? 'Pending · waiting to sync'
                  : transaction.status == domain.TransactionStatus.verified &&
                          view.feed.isFromCache
                      ? 'Verified · cached'
                      : switch (transaction.status) {
                          domain.TransactionStatus.pending =>
                            'Verifying refill…',
                          domain.TransactionStatus.verified => 'Verified',
                          domain.TransactionStatus.rejected =>
                            'Refill could not be verified.',
                          domain.TransactionStatus.reversed =>
                            'Refill reversed',
                        },
              statusMessage: transaction.verificationMethod ==
                      'development_structural'
                  ? 'DEVELOPMENT VERIFICATION · not proof of a fuel purchase'
                  : null,
            );
          }).toList(),
          pointsBalance: view.account.availablePoints,
          lifetimePoints: view.account.lifetimePoints,
        );
  final BackendView view;
  @override
  bool get isDemo => false;
  @override
  String get programMonth => const [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ][view.date.month - 1];
  @override
  bool get stampAwarded => view.progress?.stampAwarded ?? false;
  @override
  bool get annualRewardUnlocked => view.passport?.annualRewardUnlocked ?? false;
  @override
  double get monthlySpend =>
      FuelUnits.rupeesForDisplay(view.progress?.fuelSpendPaise ?? 0);
  @override
  double get totalLitres =>
      FuelUnits.litresForDisplay(view.progress?.fuelQuantityMl ?? 0);
  @override
  double get qualifyingLitres => totalLitres;
  @override
  int get partnerRefills => view.progress?.verifiedPartnerRefills ?? 0;
  @override
  int get monthlyPoints => view.feed.transactions
      .where((t) =>
          t.status == domain.TransactionStatus.verified &&
          !view.feed.pendingWriteIds.contains(t.id) &&
          t.createdAt != null &&
          t.createdAt!
                  .toUtc()
                  .add(const Duration(hours: 5, minutes: 30))
                  .year ==
              view.date.year &&
          t.createdAt!
                  .toUtc()
                  .add(const Duration(hours: 5, minutes: 30))
                  .month ==
              view.date.month)
      .fold(0, (sum, t) => sum + t.pointsEarned);
  @override
  bool get octoberComplete => view.progress?.missionCompleted ?? false;
  @override
  ui.RewardAccount get account => ui.RewardAccount(
        pointsBalance: pointsBalance,
        lifetimePoints: lifetimePoints,
        currentTier: ui.RewardTier.values.byName(view.account.currentTier.name),
        monthlyLitres: totalLitres,
        monthlyTargetLitres:
            FuelUnits.litresForDisplay(RewardPolicy.monthlyTargetMl),
        currentStreak: 0,
        stampsCompleted: view.account.stampsCompleted,
        targetDescription:
            'Verified fuel litres · monthly goal, not your vehicle’s fuel level.',
      );
  @override
  List<ui.FuelMission> get missions => [
        ui.FuelMission(
            id: 'first',
            title: 'First verified partner payment',
            description: 'Verified by the backend',
            currentValue: view.progress?.firstRefillCompleted == true ? 1 : 0,
            targetValue: 1,
            rewardDescription: 'Monthly stamp'),
        ui.FuelMission(
            id: 'second',
            title: 'Second verified partner payment',
            description: 'Verified by the backend',
            currentValue: view.progress?.secondRefillCompleted == true ? 2 : 0,
            targetValue: 2,
            rewardDescription: 'Monthly stamp'),
        ui.FuelMission(
            id: 'spend',
            title: 'Reach \u20b93,000 monthly spend',
            description: 'Verified by the backend',
            currentValue: view.progress?.spendTargetCompleted == true ? 1 : 0,
            targetValue: 1,
            rewardDescription: 'Monthly stamp'),
        ui.FuelMission(
            id: 'litres',
            title: 'Reach 30 L this month',
            description: 'Verified fuel litres',
            currentValue: totalLitres,
            targetValue: 30,
            rewardDescription: 'Monthly stamp'),
      ];
  @override
  List<ui.FuelPassportMonth> get passport => List.generate(
      12,
      (i) => ui.FuelPassportMonth(
            month: const [
              'JAN',
              'FEB',
              'MAR',
              'APR',
              'MAY',
              'JUN',
              'JUL',
              'AUG',
              'SEP',
              'OCT',
              'NOV',
              'DEC'
            ][i],
            completed: view.passport?.completedMonths.contains(i + 1) ?? false,
            isCurrent: i + 1 == view.date.month,
            locked: i + 1 > view.date.month,
            progress: view.passport?.completedMonths.contains(i + 1) == true
                ? 1
                : i + 1 == view.date.month
                    ? RewardPolicy.tankProgress(
                        view.progress?.fuelQuantityMl ?? 0)
                    : 0,
          ));
}
