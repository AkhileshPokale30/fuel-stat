import 'package:ev_stat/backend/domain/models.dart' as domain;
import 'package:ev_stat/backend/domain/reward_policy.dart';
import 'package:ev_stat/features/fuel/demo_fuel_repository.dart';
import 'package:ev_stat/features/fuel/fuel_models.dart';
import 'package:ev_stat/features/payments/payment_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final entry in {
    domain.RewardTier.bronze: 100,
    domain.RewardTier.silver: 110,
    domain.RewardTier.gold: 125,
    domain.RewardTier.platinum: 150
  }.entries) {
    test(
        '₹1000 ${entry.key.name} estimates ${entry.value} points with integer floors',
        () {
      expect(
          RewardPolicy.estimatedPoints(100000, tier: entry.key), entry.value);
      expect(
          RewardPolicy.estimatedPoints(100999, tier: entry.key), entry.value);
    });
  }
  test('four mission objectives have exact spend, volume and refill boundaries',
      () {
    bool complete(int spend, int ml, int refills) =>
        RewardPolicy.missionComplete(
            fuelSpendPaise: spend,
            quantityMl: ml,
            verifiedPartnerRefills: refills,
            verifiedRefills: refills);
    expect(complete(299900, 30000, 2), false);
    expect(complete(300000, 29999, 2), false);
    expect(complete(300000, 30000, 1), false);
    expect(complete(300000, 30000, 2), true);
  });
  test('payment success and pending submission cannot credit any reward state',
      () async {
    final repo = DemoFuelRepository();
    final before = repo.snapshot;
    final result = await DemoPaymentService().pay(const PaymentRequest(
        id: 'request',
        vehicleId: 'creta',
        stationId: 'indianoil',
        amountPaise: 100000,
        method: PaymentMethod.upi));
    expect(result.succeeded, true);
    expect(repo.snapshot, same(before));
    repo.submitPayment(
        requestId: 'request',
        paymentId: result.paymentId!,
        stationId: 'indianoil',
        fuelType: FuelType.petrol,
        amountPaise: 100000);
    final pending = repo.snapshot;
    expect(pending.transactions.first.verified, false);
    expect(pending.pointsBalance, before.pointsBalance);
    expect(pending.qualifyingLitres, before.qualifyingLitres);
    expect(pending.monthlySpend, before.monthlySpend);
    expect(pending.ledger.length, before.ledger.length);
    expect(pending.account.stampsCompleted, before.account.stampsCompleted);
    final verified = repo.verifyPayment('request');
    expect(verified.pointsEarned, 125);
    expect(repo.snapshot.pointsBalance, 2575);
    expect(repo.snapshot.qualifyingLitres, closeTo(27.942, .0001));
    expect(repo.snapshot.monthlySpend, 2930);
    expect(repo.snapshot.missions.singleWhere((m) => m.id == 'spend').completed,
        false);
    repo.submitPayment(
        requestId: 'second',
        paymentId: 'payment-second',
        stationId: 'indianoil',
        fuelType: FuelType.petrol,
        amountPaise: 50000);
    repo.verifyPayment('second');
    expect(repo.snapshot.missions.every((m) => m.completed), true);
    expect(repo.snapshot.account.stampsCompleted, 8);
    final finalBalance = repo.snapshot.pointsBalance;
    final finalLitres = repo.snapshot.qualifyingLitres;
    repo.verifyPayment('second');
    repo.verifyPayment('request');
    expect(repo.snapshot.pointsBalance, finalBalance);
    expect(repo.snapshot.qualifyingLitres, finalLitres);
    expect(repo.snapshot.account.stampsCompleted, 8);
    expect(
        repo.snapshot.ledger.where((e) => e.transactionId == 'second').length,
        1);
    expect(
        () => repo.submitPayment(
            requestId: 'duplicate',
            paymentId: 'payment-second',
            stationId: 'indianoil',
            fuelType: FuelType.petrol,
            amountPaise: 50000),
        throwsStateError);
  });
  test(
      'one demo vehicle enforced; edits and replacement preserve one ownership record',
      () {
    final repo = DemoFuelRepository(initialVehicle: null);
    expect(repo.snapshot.vehicle, isNull);
    expect(
        () => repo.submitPayment(
            requestId: 'empty',
            paymentId: 'empty',
            stationId: 'hp',
            fuelType: FuelType.petrol,
            amountPaise: 100000),
        throwsStateError);
    repo.saveVehicle(DemoFuelRepository.vehicle, creating: true);
    expect(() => repo.saveVehicle(DemoFuelRepository.vehicle, creating: true),
        throwsStateError);
    repo.saveVehicle(
        const Vehicle(
            id: 'creta',
            nickname: 'Replacement',
            registrationNumber: 'KA 02',
            vehicleType: 'Car',
            fuelType: FuelType.diesel),
        creating: false);
    expect(repo.snapshot.vehicle!.nickname, 'Replacement');
  });
  test('production payment service never simulates a success', () async {
    final service = PendingPaymentService();
    expect(service.available, false);
    final result = await service.pay(const PaymentRequest(
        id: 'request',
        vehicleId: 'car',
        stationId: 'station',
        amountPaise: 100000,
        method: PaymentMethod.card));
    expect(result.succeeded, false);
    expect(result.paymentId, isNull);
  });
}
