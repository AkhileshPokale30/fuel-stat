import '../../backend/domain/models.dart' as domain;
import '../../backend/domain/reward_policy.dart';
import '../rewards/reward_models.dart';
import 'fuel_models.dart';

/// Local-only demonstration implementation; real accounts use Supabase.
/// No requests, payments, receipt scanning, or station integrations occur here.
abstract class FuelRepository {
  FuelSnapshot get snapshot;
  FuelTransaction refill(
      {required String stationId,
      required FuelType fuelType,
      required double amount});
  FuelTransaction submitPayment(
      {required String requestId,
      required String paymentId,
      required String stationId,
      required FuelType fuelType,
      required int amountPaise});
  FuelTransaction verifyPayment(String requestId);
  void saveVehicle(Vehicle vehicle, {required bool creating});
  void redeem(String rewardId);
  void reset();
}

class FuelSnapshot {
  FuelSnapshot(
      {required List<FuelTransaction> transactions,
      this.vehicle = DemoFuelRepository.vehicle,
      List<domain.RewardLedgerEntry> ledger = const [],
      this.pointsBalance = 2450,
      this.lifetimePoints = 6450,
      List<FuelReward> redeemedRewards = const []})
      : transactions = List.unmodifiable(transactions),
        redeemedRewards = List.unmodifiable(redeemedRewards),
        ledger = List.unmodifiable(ledger);
  final Vehicle? vehicle;
  final List<domain.RewardLedgerEntry> ledger;
  final List<FuelTransaction> transactions;
  final List<FuelReward> redeemedRewards;
  final int pointsBalance, lifetimePoints;
  bool get isDemo => true;
  String get programMonth => 'October';
  bool get stampAwarded => octoberComplete;
  bool get annualRewardUnlocked => account.stampsCompleted >= 12;
  double get monthlySpend =>
      transactions.where((t) => t.verified).fold(0, (sum, t) => sum + t.amount);
  double get totalLitres =>
      transactions.where((t) => t.verified).fold(0, (sum, t) => sum + t.litres);
  double get qualifyingLitres => transactions
      .where((t) => t.isPartner && t.verified)
      .fold(0, (sum, t) => sum + t.litres);
  int get partnerRefills =>
      transactions.where((t) => t.isPartner && t.verified).length;
  int get monthlyPoints => ledger
      .where((e) => e.type == domain.LedgerEntryType.fuelEarn)
      .fold(0, (sum, e) => sum + e.points);
  List<FuelMission> get missions => [
        FuelMission(
            id: 'first',
            title: 'First verified partner payment',
            description: 'Refill at a demo partner petrol pump',
            currentValue: partnerRefills.toDouble(),
            targetValue: 1,
            rewardDescription: 'October stamp'),
        FuelMission(
            id: 'second',
            title: 'Second verified partner payment',
            description: 'Visit a demo partner twice',
            currentValue: partnerRefills.toDouble(),
            targetValue: 2,
            rewardDescription: 'October stamp'),
        FuelMission(
            id: 'spend',
            title: 'Reach \u20b93,000 monthly spend',
            description: 'Verified monthly fuel spend',
            currentValue: monthlySpend,
            targetValue: RewardPolicy.monthlySpendTargetPaise / 100,
            rewardDescription: 'October stamp'),
        FuelMission(
            id: 'litres',
            title: 'Reach 30 L this month',
            description: 'Qualifying partner fuel litres',
            currentValue: qualifyingLitres,
            targetValue: RewardRules.monthlyTargetLitres,
            rewardDescription: 'October Fuel Stamp'),
      ];
  bool get octoberComplete => missions.every((m) => m.completed);
  RewardAccount get account => RewardAccount(
      pointsBalance: pointsBalance,
      lifetimePoints: lifetimePoints,
      currentTier: RewardRules.tierFor(octoberComplete ? 8 : 7),
      monthlyLitres: qualifyingLitres,
      monthlyTargetLitres: RewardRules.monthlyTargetLitres,
      currentStreak: 4,
      stampsCompleted: octoberComplete ? 8 : 7);
  List<FuelPassportMonth> get passport => List.generate(
      12,
      (i) => FuelPassportMonth(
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
          completed: i < 7 || i == 9 && octoberComplete,
          progress: i < 7
              ? 1
              : i == 9
                  ? (qualifyingLitres / RewardRules.monthlyTargetLitres)
                      .clamp(0, 1)
                      .toDouble()
                  : 0,
          isCurrent: i == 9,
          locked: i > 9));
}

class DemoFuelRepository implements FuelRepository {
  DemoFuelRepository({Vehicle? initialVehicle = vehicle})
      : _initialVehicle = initialVehicle {
    reset();
  }
  final Vehicle? _initialVehicle;
  static const vehicle = Vehicle(
      id: 'creta',
      nickname: 'Hyundai Creta',
      registrationNumber: 'KA 01 AB 1234',
      vehicleType: 'SUV',
      fuelType: FuelType.petrol,
      make: 'Hyundai',
      model: 'Creta');
  static const savingsThisYear = 436;
  static const savingsThisMonth = 136;
  static const stations = [
    FuelStation(
        id: 'indianoil',
        source: StationSource.demo,
        name: 'IndianOil Indiranagar',
        brand: 'IndianOil',
        area: 'Indiranagar, Bengaluru',
        // Approximate neighbourhood points for the explicitly labelled demo map.
        latitude: 12.9784,
        longitude: 77.6408,
        distanceKm: 1.2,
        petrolPrice: 104.8,
        dieselPrice: 92.5,
        isPartner: true,
        rating: 4.8),
    FuelStation(
        id: 'hp',
        source: StationSource.demo,
        name: 'HP Fuel Station Koramangala',
        brand: 'HP',
        area: 'Koramangala, Bengaluru',
        latitude: 12.9352,
        longitude: 77.6245,
        distanceKm: 2.4,
        petrolPrice: 105,
        dieselPrice: 92.7,
        isPartner: true,
        rating: 4.6),
    FuelStation(
        id: 'bpcl',
        source: StationSource.demo,
        name: 'BPCL HSR Layout',
        brand: 'BPCL',
        area: 'HSR Layout, Bengaluru',
        latitude: 12.9121,
        longitude: 77.6446,
        distanceKm: 3.1,
        petrolPrice: 105,
        dieselPrice: 92.6,
        isPartner: false,
        rating: 4.5),
    FuelStation(
        id: 'shell',
        source: StationSource.demo,
        name: 'Shell Bellandur',
        brand: 'Shell',
        area: 'Bellandur, Bengaluru',
        latitude: 12.9260,
        longitude: 77.6760,
        distanceKm: 4.8,
        petrolPrice: 105,
        dieselPrice: 93.5,
        isPartner: false,
        rating: 4.7),
  ];
  static const rewards = [
    FuelReward('cashback', '₹50 Fuel Cashback', 500),
    FuelReward('voucher', '₹100 Fuel Voucher', 900),
    FuelReward('wash', 'Free Car Wash', 1200),
    FuelReward('fastag', 'FASTag ₹100 Cashback', 1500),
    FuelReward('coffee', 'Partner Coffee', 300),
  ];
  late FuelSnapshot _snapshot;
  int _sequence = 0;
  @override
  FuelSnapshot get snapshot => _snapshot;

  @override
  void reset() {
    _sequence = 0;
    final amounts = [1000.0, 930.0, 2000.0, 920.0];
    _snapshot = FuelSnapshot(
        vehicle: _initialVehicle,
        transactions: List.generate(4, (i) {
          final station = stations[i];
          return FuelTransaction(
              id: 'seed-$i',
              stationId: station.id,
              stationName: station.name,
              vehicleId: vehicle.id,
              fuelType: FuelType.petrol,
              amount: amounts[i],
              litres: RewardRules.litresFor(amounts[i], station.petrolPrice),
              pricePerLitre: station.petrolPrice,
              timestamp: DateTime(2026, 10, 2, 17 - i, 15),
              pointsEarned: station.isPartner
                  ? RewardRules.pointsFor(amounts[i], tier: RewardTier.gold)
                  : 0,
              verified: station.isPartner,
              isPartner: station.isPartner);
        }));
    final earned = _snapshot.transactions
        .where((t) => t.verified)
        .map((t) => domain.RewardLedgerEntry(
            id: 'fuelEarn_${t.id}',
            userId: 'demo',
            transactionId: t.id,
            type: domain.LedgerEntryType.fuelEarn,
            points: t.pointsEarned,
            reason: 'Verified demo fuel refill',
            createdAt: t.timestamp))
        .toList();
    _snapshot = FuelSnapshot(
        vehicle: _initialVehicle,
        transactions: _snapshot.transactions,
        ledger: [
          ...earned,
          domain.RewardLedgerEntry(
              id: 'opening',
              userId: 'demo',
              type: domain.LedgerEntryType.adjustment,
              points: 2450 - earned.fold<int>(0, (sum, e) => sum + e.points),
              reason: 'Demo opening balance',
              createdAt: DateTime(2026, 10, 1)),
        ]);
  }

  @override
  FuelTransaction refill(
      {required String stationId,
      required FuelType fuelType,
      required double amount}) {
    if (!amount.isFinite ||
        amount < 100 ||
        amount > 10000 ||
        (amount * 100 - (amount * 100).round()).abs() > 0.00001) {
      throw ArgumentError(
          'Enter ₹100–₹10,000, with at most two decimal places.');
    }
    final id = 'demo-${++_sequence}';
    submitPayment(
        requestId: id,
        paymentId: 'payment-$id',
        stationId: stationId,
        fuelType: fuelType,
        amountPaise: (amount * 100).round());
    return verifyPayment(id);
  }

  void _publish(
      {List<FuelTransaction>? transactions,
      List<domain.RewardLedgerEntry>? ledger,
      int? balance,
      int? lifetime,
      List<FuelReward>? redeemedRewards,
      Vehicle? vehicle}) {
    _snapshot = FuelSnapshot(
        transactions: transactions ?? _snapshot.transactions,
        ledger: ledger ?? _snapshot.ledger,
        vehicle: vehicle ?? _snapshot.vehicle,
        pointsBalance: balance ?? _snapshot.pointsBalance,
        lifetimePoints: lifetime ?? _snapshot.lifetimePoints,
        redeemedRewards: redeemedRewards ?? _snapshot.redeemedRewards);
  }

  @override
  void saveVehicle(Vehicle vehicle, {required bool creating}) {
    if (creating && _snapshot.vehicle != null) {
      throw StateError('One vehicle per account');
    }
    if (!creating && _snapshot.vehicle?.id != vehicle.id) {
      throw StateError('Vehicle changed');
    }
    _publish(vehicle: vehicle);
  }

  @override
  FuelTransaction submitPayment(
      {required String requestId,
      required String paymentId,
      required String stationId,
      required FuelType fuelType,
      required int amountPaise}) {
    final vehicle = _snapshot.vehicle;
    if (vehicle == null) throw StateError('Add a vehicle first');
    final station = stations.firstWhere((s) => s.id == stationId);
    if (!station.isPartner || fuelType != vehicle.fuelType) {
      throw StateError('Choose a compatible partner station');
    }
    if (amountPaise < 10000 || amountPaise > 1000000) {
      throw ArgumentError('Invalid amount');
    }
    final existing = _snapshot.transactions.where((t) => t.id == requestId);
    if (existing.isNotEmpty) {
      final t = existing.single;
      if (t.paymentId != paymentId ||
          t.stationId != stationId ||
          (t.amount * 100).round() != amountPaise ||
          t.fuelType != fuelType) {
        throw StateError('Request conflict');
      }
      return t;
    }
    if (_snapshot.transactions.any((t) => t.paymentId == paymentId)) {
      throw StateError('Payment already linked');
    }
    final price = (station.priceFor(fuelType) * 100).round();
    final t = FuelTransaction(
        id: requestId,
        paymentId: paymentId,
        stationId: station.id,
        stationName: station.name,
        vehicleId: vehicle.id,
        fuelType: fuelType,
        amount: amountPaise / 100,
        litres: FuelUnits.quantityForAmount(amountPaise, price) / 1000,
        pricePerLitre: price / 100,
        timestamp: DateTime(2026, 10, 6, 18),
        pointsEarned: 0,
        verified: false,
        isPartner: true,
        statusLabel: 'Verifying refill?');
    _publish(transactions: [t, ..._snapshot.transactions]);
    return t;
  }

  @override
  FuelTransaction verifyPayment(String requestId) {
    final pending = _snapshot.transactions.firstWhere((t) => t.id == requestId);
    if (pending.verified) return pending;
    final points = RewardRules.pointsFor(pending.amount,
        tier: _snapshot.account.currentTier);
    final t = FuelTransaction(
        id: pending.id,
        paymentId: pending.paymentId,
        stationId: pending.stationId,
        stationName: pending.stationName,
        vehicleId: pending.vehicleId,
        fuelType: pending.fuelType,
        amount: pending.amount,
        litres: pending.litres,
        pricePerLitre: pending.pricePerLitre,
        timestamp: pending.timestamp,
        pointsEarned: points,
        verified: true,
        isPartner: true);
    _publish(
        transactions: [
          for (final old in _snapshot.transactions)
            old.id == requestId ? t : old
        ],
        ledger: [
          domain.RewardLedgerEntry(
              id: 'fuelEarn_$requestId',
              userId: 'demo',
              transactionId: requestId,
              type: domain.LedgerEntryType.fuelEarn,
              points: points,
              reason: 'Verified demo fuel refill',
              createdAt: t.timestamp),
          ..._snapshot.ledger
        ],
        balance: _snapshot.pointsBalance + points,
        lifetime: _snapshot.lifetimePoints + points);
    return t;
  }

  @override
  void redeem(String rewardId) {
    final reward = rewards.firstWhere((r) => r.id == rewardId);
    if (_snapshot.redeemedRewards.any((r) => r.id == rewardId)) {
      throw StateError('This demo reward is already unlocked.');
    }
    if (_snapshot.pointsBalance < reward.pointsCost) {
      throw StateError('Not enough Fuel Points.');
    }
    _publish(
        balance: _snapshot.pointsBalance - reward.pointsCost,
        redeemedRewards: [
          ..._snapshot.redeemedRewards,
          reward
        ],
        ledger: [
          domain.RewardLedgerEntry(
              id: 'rewardRedeem_${reward.id}',
              userId: 'demo',
              redemptionId: reward.id,
              type: domain.LedgerEntryType.rewardRedeem,
              points: -reward.pointsCost,
              reason: reward.title,
              createdAt: DateTime(2026, 10, 6)),
          ..._snapshot.ledger
        ]);
  }
}
