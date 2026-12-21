import 'package:ev_stat/backend/domain/models.dart';
import 'package:ev_stat/backend/domain/reward_policy.dart';
import 'package:ev_stat/backend/repositories/repositories.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('integer paise estimate floors partial points: ₹1000 -> 100', () {
    expect(RewardPolicy.estimatedPoints(100000), 100);
    expect(RewardPolicy.estimatedPoints(10999), 10);
    expect(RewardPolicy.estimatedPoints(999), 0);
    expect(() => RewardPolicy.estimatedPoints(-1), throwsArgumentError);
  });
  test('decimal input conversions preserve exact paise and millilitres', () {
    expect(FuelUnits.paiseFromRupees('1000'), 100000);
    expect(FuelUnits.paiseFromRupees('109.99'), 10999);
    expect(FuelUnits.paiseFromRupees('0.01'), 1);
    expect(FuelUnits.mlFromLitres('9.54'), 9540);
    expect(FuelUnits.mlFromLitres('0.001'), 1);
    expect(FuelUnits.quantityForAmount(100000, 10480), 9542);
    for (final value in [
      'NaN',
      'Infinity',
      '-1',
      '1e3',
      '1.001',
      '1.',
      '1,000'
    ]) {
      expect(() => FuelUnits.paiseFromRupees(value), throwsFormatException);
    }
  });
  test('30000 ml completes tank without storing a percentage', () {
    expect(RewardPolicy.tankProgress(15000), .5);
    expect(RewardPolicy.tankProgress(30000), 1);
    expect(RewardPolicy.tankProgress(40000), 1);
  });
  test('mission requires two verified partner refills and 30000 qualifying ml',
      () {
    expect(
        RewardPolicy.missionComplete(
            verifiedPartnerRefills: 2,
            verifiedRefills: 2,
            fuelSpendPaise: 300000,
            quantityMl: 30000),
        true);
    expect(
        RewardPolicy.missionComplete(
            verifiedPartnerRefills: 1,
            verifiedRefills: 2,
            fuelSpendPaise: 300000,
            quantityMl: 30000),
        false);
    expect(
        RewardPolicy.missionComplete(
            verifiedPartnerRefills: 2,
            verifiedRefills: 0,
            fuelSpendPaise: 299900,
            quantityMl: 30000),
        false);
    expect(
        RewardPolicy.missionComplete(
            verifiedPartnerRefills: 2,
            verifiedRefills: 2,
            fuelSpendPaise: 300000,
            quantityMl: 29999),
        false);
  });
  test('already stamped mission does not request a second stamp', () {
    expect(
        RewardPolicy.shouldAwardStamp(
            missionCompleted: true, stampAwarded: false),
        true);
    expect(
        RewardPolicy.shouldAwardStamp(
            missionCompleted: true, stampAwarded: true),
        false);
    expect(
        RewardPolicy.shouldAwardStamp(
            missionCompleted: false, stampAwarded: false),
        false);
  });
  test('only four tiers; exact stamp thresholds', () {
    expect([0, 2, 3, 5, 6, 11, 12].map(RewardPolicy.tierFor), [
      RewardTier.bronze,
      RewardTier.bronze,
      RewardTier.silver,
      RewardTier.silver,
      RewardTier.gold,
      RewardTier.gold,
      RewardTier.platinum,
    ]);
    expect(RewardTier.values.length, 4);
  });
  test('annual eligibility requires all twelve distinct valid months', () {
    expect(RewardPolicy.annualRewardEligible(List.generate(12, (i) => i + 1)),
        true);
    expect(
        RewardPolicy.annualRewardEligible(List.generate(12, (_) => 10)), false);
    expect(
        RewardPolicy.annualRewardEligible(List.generate(12, (i) => i)), false);
  });
  test('transaction input omits userId and rejects inconsistent integer totals',
      () {
    const input = FuelTransactionInput(
        vehicleId: 'vehicle',
        stationId: 'station',
        fuelType: FuelType.petrol,
        amountPaise: 100000,
        quantityMl: 9542,
        pricePerLitrePaise: 10480);
    expect(input.validate, returnsNormally);
    const invalid = FuelTransactionInput(
        vehicleId: 'vehicle',
        stationId: 'station',
        fuelType: FuelType.petrol,
        amountPaise: 100000,
        quantityMl: 30000,
        pricePerLitrePaise: 10480);
    expect(invalid.validate, throwsArgumentError);
  });
  test('stable progress/passport IDs include identifying date and UID', () {
    expect(BackendIds.monthlyProgress('abc123', 2026, 10), 'abc123_2026_10');
    expect(BackendIds.monthlyProgress('abc123', 2026, 1), 'abc123_2026_01');
    expect(BackendIds.passport('abc123', 2026), 'abc123_2026');
    expect(() => BackendIds.monthlyProgress('abc123', 2026, 13),
        throwsArgumentError);
  });
}
