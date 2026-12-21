import 'package:flutter_test/flutter_test.dart';
import 'package:ev_stat/features/fuel/demo_fuel_repository.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/rewards/reward_models.dart';

void main() {
  late DemoFuelRepository repo;
  setUp(() => repo = DemoFuelRepository());
  test('predictable starting account reconciles with its transactions', () {
    final s = repo.snapshot;
    expect(s.pointsBalance, 2450);
    expect(s.qualifyingLitres, closeTo(18.4, 0.001));
    expect(s.monthlySpend, 1930);
    expect(s.totalLitres, closeTo(18.4, 0.001));
    expect(s.monthlyPoints, 241);
    expect(s.partnerRefills, 2);
    expect(s.account.currentTier, RewardTier.gold);
    expect(s.account.stampsCompleted, 7);
    expect(s.missions.where((m) => m.completed).length, 2);
  });
  test('central points rule and tier thresholds', () {
    expect([500, 1000, 2000].map((n) => RewardRules.pointsFor(n.toDouble())),
        [50, 100, 200]);
    expect(RewardRules.pointsFor(109.99), 10);
    expect([0, 3, 6, 12].map(RewardRules.tierFor), RewardTier.values);
  });
  test(
      'refill connects points, litres, history, mission and stamp exactly once',
      () {
    final first = repo.refill(
        stationId: 'indianoil', fuelType: FuelType.petrol, amount: 1000);
    expect(first.litres, 9.542);
    expect(first.pointsEarned, 125);
    expect(first.verified, true);
    expect(repo.snapshot.pointsBalance, 2575);
    expect(repo.snapshot.qualifyingLitres, closeTo(27.942, 0.001));
    expect(repo.snapshot.transactions.first, first);
    expect(repo.snapshot.octoberComplete, false);
    repo.refill(stationId: 'indianoil', fuelType: FuelType.petrol, amount: 500);
    expect(repo.snapshot.octoberComplete, true);
    expect(repo.snapshot.account.stampsCompleted, 8);
    expect(repo.snapshot.passport[9].completed, true);
    expect(repo.snapshot.passport[9].progress, 1);
    repo.refill(stationId: 'hp', fuelType: FuelType.petrol, amount: 1000);
    expect(repo.snapshot.account.stampsCompleted, 8);
    expect(repo.snapshot.account.currentTier, RewardTier.gold);
  });
  test('nonpartner payment cannot earn rewards', () {
    expect(
        () => repo.refill(
            stationId: 'shell', fuelType: FuelType.petrol, amount: 2000),
        throwsStateError);
    expect(repo.snapshot.pointsBalance, 2450);
    expect(repo.snapshot.partnerRefills, 2);
  });
  test('invalid inputs never mutate the account', () {
    for (final amount in [
      double.nan,
      double.infinity,
      -1.0,
      0.0,
      99.0,
      10001.0,
      100.001
    ]) {
      expect(
          () => repo.refill(
              stationId: 'hp', fuelType: FuelType.petrol, amount: amount),
          throwsArgumentError);
    }
    expect(
        () => repo.refill(
            stationId: 'missing', fuelType: FuelType.petrol, amount: 1000),
        throwsStateError);
    expect(repo.snapshot.pointsBalance, 2450);
    expect(repo.snapshot.transactions.length, 4);
  });
  test(
      'redemption rejects duplicates and insufficient funds; reset is complete',
      () {
    repo.redeem('fastag');
    expect(repo.snapshot.pointsBalance, 950);
    expect(() => repo.redeem('wash'), throwsStateError);
    expect(() => repo.redeem('fastag'), throwsStateError);
    expect(repo.snapshot.pointsBalance, 950);
    repo.redeem('voucher');
    expect(repo.snapshot.pointsBalance, 50);
    expect(repo.snapshot.lifetimePoints, 6450);
    repo.reset();
    expect(repo.snapshot.pointsBalance, 2450);
    expect(repo.snapshot.redeemedRewards, isEmpty);
  });
}
