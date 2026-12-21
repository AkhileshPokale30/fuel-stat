import 'package:ev_stat/backend/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppUser serializes typed fields including internal identity', () {
    final map = <String, Object?>{
      'id': 'id',
      'displayName': 'displayName',
      'email': 'email',
      'photoUrl': 'photoUrl',
      'phoneNumber': 'phoneNumber',
      'createdAt': DateTime.utc(2026, 10, 2),
      'updatedAt': DateTime.utc(2026, 10, 2),
    };
    expect(AppUser.fromMap(map).toMap(), map);
  });
  test('Vehicle serializes typed fields including internal identity', () {
    final map = <String, Object?>{
      'id': 'id',
      'userId': 'userId',
      'make': 'Hyundai',
      'model': 'Creta',
      'modelYear': 2024,
      'nickname': 'nickname',
      'registrationNumber': 'registrationNumber',
      'vehicleType': 'vehicleType',
      'fuelType': 'petrol',
      'createdAt': DateTime.utc(2026, 10, 2),
      'updatedAt': DateTime.utc(2026, 10, 2),
    };
    expect(Vehicle.fromMap(map).toMap(), map);
  });
  test('FuelStation serializes typed fields including internal identity', () {
    final map = <String, Object?>{
      'id': 'id',
      'name': 'name',
      'brand': 'brand',
      'address': 'address',
      'latitude': 12.5,
      'longitude': 12.5,
      'isPartner': true,
      'petrolPricePaise': 100,
      'dieselPricePaise': 100,
      'active': true,
      'createdAt': DateTime.utc(2026, 10, 2),
      'updatedAt': DateTime.utc(2026, 10, 2),
    };
    expect(FuelStation.fromMap(map).toMap(), map);
  });
  test('FuelTransaction serializes typed fields including internal identity',
      () {
    final map = <String, Object?>{
      'id': 'id',
      'userId': 'userId',
      'vehicleId': 'vehicleId',
      'stationId': 'stationId',
      'fuelType': 'petrol',
      'amountPaise': 100,
      'quantityMl': 100,
      'pricePerLitrePaise': 100,
      'status': 'pending',
      'pointsEarned': 100,
      'createdAt': DateTime.utc(2026, 10, 2),
      'verifiedAt': DateTime.utc(2026, 10, 2),
    };
    expect(FuelTransaction.fromMap(map).toMap(), map);
  });
  test('RewardAccount serializes typed fields including internal identity', () {
    final map = <String, Object?>{
      'userId': 'userId',
      'availablePoints': 100,
      'lifetimePoints': 100,
      'currentTier': 'bronze',
      'stampsCompleted': 100,
      'updatedAt': DateTime.utc(2026, 10, 2),
    };
    expect(RewardAccount.fromMap(map).toMap(), map);
  });
  test('RewardLedgerEntry serializes typed fields including internal identity',
      () {
    final map = <String, Object?>{
      'id': 'id',
      'userId': 'userId',
      'transactionId': 'transactionId',
      'redemptionId': 'redemptionId',
      'type': 'fuelEarn',
      'points': 100,
      'reason': 'reason',
      'createdAt': DateTime.utc(2026, 10, 2),
    };
    expect(RewardLedgerEntry.fromMap(map).toMap(), map);
  });
  test('MonthlyProgress serializes typed fields including internal identity',
      () {
    final map = <String, Object?>{
      'userId': 'userId',
      'year': 2026,
      'month': 10,
      'fuelSpendPaise': 100,
      'fuelQuantityMl': 100,
      'verifiedRefills': 100,
      'verifiedPartnerRefills': 100,
      'firstRefillCompleted': true,
      'secondRefillCompleted': true,
      'verifiedRefillCompleted': true,
      'spendTargetCompleted': true,
      'litresTargetCompleted': true,
      'missionCompleted': true,
      'stampAwarded': true,
      'updatedAt': DateTime.utc(2026, 10, 2),
    };
    expect(MonthlyProgress.fromMap(map).toMap(), map);
  });
  test('FuelPassport serializes typed fields including internal identity', () {
    final map = <String, Object?>{
      'userId': 'userId',
      'year': 2026,
      'completedMonths': [1, 2, 3],
      'totalStamps': 100,
      'annualRewardUnlocked': true,
      'updatedAt': DateTime.utc(2026, 10, 2),
    };
    expect(FuelPassport.fromMap(map).toMap(), map);
  });
  test('Reward serializes typed fields including internal identity', () {
    final map = <String, Object?>{
      'id': 'id',
      'title': 'title',
      'description': 'description',
      'pointsCost': 100,
      'type': 'type',
      'valuePaise': 100,
      'active': true,
      'createdAt': DateTime.utc(2026, 10, 2),
    };
    expect(Reward.fromMap(map).toMap(), map);
  });
  test('RewardRedemption serializes typed fields including internal identity',
      () {
    final map = <String, Object?>{
      'id': 'id',
      'userId': 'userId',
      'rewardId': 'rewardId',
      'pointsSpent': 100,
      'status': 'pending',
      'createdAt': DateTime.utc(2026, 10, 2),
      'redeemedAt': DateTime.utc(2026, 10, 2),
    };
    expect(RewardRedemption.fromMap(map).toMap(), map);
  });
  test('unresolved pending timestamps stay null and enum input is strict', () {
    final transaction = FuelTransaction.fromMap({
      'id': 't',
      'userId': 'u',
      'vehicleId': 'v',
      'stationId': 's',
      'fuelType': 'petrol',
      'amountPaise': 100000,
      'quantityMl': 10000,
      'pricePerLitrePaise': 10000,
      'status': 'pending',
      'pointsEarned': 0,
      'createdAt': null,
      'verifiedAt': null,
    });
    expect(transaction.createdAt, isNull);
    expect(transaction.status, TransactionStatus.pending);
    expect(
        () => FuelTransaction.fromMap(
            {...transaction.toMap(), 'status': 'madeUp'}),
        throwsArgumentError);
    expect(
        () => FuelTransaction.fromMap(
            {...transaction.toMap(), 'amountPaise': 100000.5}),
        throwsA(isA<TypeError>()));
  });
}
