/// Persistent domain models. Date fields may be null while a server timestamp
/// is unresolved in Firestore's local cache; never fabricate a verified date.
enum FuelType { petrol, diesel }

enum TransactionStatus { pending, verified, rejected, reversed }

enum RewardTier { bronze, silver, gold, platinum }

enum LedgerEntryType {
  fuelEarn,
  rewardRedeem,
  manualAdjustment,
  reversal,
  referral,
  bonus,
  missionBonus,
  adjustment
}

enum RedemptionStatus { pending, fulfilled, rejected, cancelled }

class AppUser {
  const AppUser({
    required this.id,
    required this.displayName,
    required this.email,
    this.photoUrl,
    this.phoneNumber,
    this.createdAt,
    this.updatedAt,
  });
  final String id;
  final String displayName;
  final String email;
  final String? photoUrl;
  final String? phoneNumber;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory AppUser.fromMap(Map<String, Object?> data) => AppUser(
        id: data['id'] as String,
        displayName: data['displayName'] as String,
        email: data['email'] as String,
        photoUrl: data['photoUrl'] as String?,
        phoneNumber: data['phoneNumber'] as String?,
        createdAt: data['createdAt'] as DateTime?,
        updatedAt: data['updatedAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'displayName': displayName,
        'email': email,
        'photoUrl': photoUrl,
        'phoneNumber': phoneNumber,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
}

class Vehicle {
  const Vehicle({
    required this.id,
    required this.userId,
    required this.nickname,
    required this.registrationNumber,
    required this.vehicleType,
    required this.fuelType,
    this.make,
    this.model,
    this.modelYear,
    this.createdAt,
    this.updatedAt,
  });
  final String? make, model;
  final int? modelYear;
  final String id;
  final String userId;
  final String nickname;
  final String registrationNumber;
  final String vehicleType;
  final FuelType fuelType;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory Vehicle.fromMap(Map<String, Object?> data) => Vehicle(
        make: data['make'] as String?,
        model: data['model'] as String?,
        modelYear: data['modelYear'] as int?,
        id: data['id'] as String,
        userId: data['userId'] as String,
        nickname: data['nickname'] as String,
        registrationNumber: data['registrationNumber'] as String,
        vehicleType: data['vehicleType'] as String,
        fuelType: FuelType.values.byName(data['fuelType'] as String),
        createdAt: data['createdAt'] as DateTime?,
        updatedAt: data['updatedAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'make': make,
        'model': model,
        'modelYear': modelYear,
        'id': id,
        'userId': userId,
        'nickname': nickname,
        'registrationNumber': registrationNumber,
        'vehicleType': vehicleType,
        'fuelType': fuelType.name,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
}

class FuelStation {
  const FuelStation({
    required this.id,
    required this.name,
    required this.brand,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.isPartner,
    required this.petrolPricePaise,
    required this.dieselPricePaise,
    required this.active,
    this.mapplsPin,
    this.createdAt,
    this.updatedAt,
  });
  final String id;
  final String name;
  final String brand;
  final String address;
  final double latitude;
  final double longitude;
  final bool isPartner;
  final int petrolPricePaise;
  final int dieselPricePaise;
  final bool active;
  final String? mapplsPin;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory FuelStation.fromMap(Map<String, Object?> data) => FuelStation(
        id: data['id'] as String,
        name: data['name'] as String,
        brand: data['brand'] as String,
        address: data['address'] as String,
        latitude: (data['latitude'] as num).toDouble(),
        longitude: (data['longitude'] as num).toDouble(),
        isPartner: data['isPartner'] as bool,
        petrolPricePaise: data['petrolPricePaise'] as int,
        dieselPricePaise: data['dieselPricePaise'] as int,
        active: data['active'] as bool,
        mapplsPin: data['mapplsPin'] as String?,
        createdAt: data['createdAt'] as DateTime?,
        updatedAt: data['updatedAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'brand': brand,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'isPartner': isPartner,
        'petrolPricePaise': petrolPricePaise,
        'dieselPricePaise': dieselPricePaise,
        'active': active,
        if (mapplsPin != null) 'mapplsPin': mapplsPin,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
}

class FuelTransaction {
  const FuelTransaction({
    required this.id,
    required this.userId,
    required this.vehicleId,
    required this.stationId,
    required this.fuelType,
    required this.amountPaise,
    required this.quantityMl,
    required this.pricePerLitrePaise,
    required this.status,
    required this.pointsEarned,
    this.paymentId,
    this.createdAt,
    this.verifiedAt,
    this.verificationMethod,
  });
  final String? paymentId;
  final String id;
  final String userId;
  final String vehicleId;
  final String stationId;
  final FuelType fuelType;
  final int amountPaise;
  final int quantityMl;
  final int pricePerLitrePaise;
  final TransactionStatus status;
  final int pointsEarned;
  final DateTime? createdAt;
  final DateTime? verifiedAt;
  final String? verificationMethod;

  factory FuelTransaction.fromMap(Map<String, Object?> data) => FuelTransaction(
        paymentId: data['paymentId'] as String?,
        id: data['id'] as String,
        userId: data['userId'] as String,
        vehicleId: data['vehicleId'] as String,
        stationId: data['stationId'] as String,
        fuelType: FuelType.values.byName(data['fuelType'] as String),
        amountPaise: data['amountPaise'] as int,
        quantityMl: data['quantityMl'] as int,
        pricePerLitrePaise: data['pricePerLitrePaise'] as int,
        status: TransactionStatus.values.byName(data['status'] as String),
        pointsEarned: data['pointsEarned'] as int,
        createdAt: data['createdAt'] as DateTime?,
        verifiedAt: data['verifiedAt'] as DateTime?,
        verificationMethod: data['verificationMethod'] as String?,
      );

  Map<String, Object?> toMap() => {
        if (paymentId != null) 'paymentId': paymentId,
        'id': id,
        'userId': userId,
        'vehicleId': vehicleId,
        'stationId': stationId,
        'fuelType': fuelType.name,
        'amountPaise': amountPaise,
        'quantityMl': quantityMl,
        'pricePerLitrePaise': pricePerLitrePaise,
        'status': status.name,
        'pointsEarned': pointsEarned,
        'createdAt': createdAt,
        'verifiedAt': verifiedAt,
        if (verificationMethod != null)
          'verificationMethod': verificationMethod,
      };
}

class RewardAccount {
  const RewardAccount({
    required this.userId,
    required this.availablePoints,
    required this.lifetimePoints,
    required this.currentTier,
    required this.stampsCompleted,
    this.updatedAt,
  });
  final String userId;
  final int availablePoints;
  final int lifetimePoints;
  final RewardTier currentTier;
  final int stampsCompleted;
  final DateTime? updatedAt;

  factory RewardAccount.fromMap(Map<String, Object?> data) => RewardAccount(
        userId: data['userId'] as String,
        availablePoints: data['availablePoints'] as int,
        lifetimePoints: data['lifetimePoints'] as int,
        currentTier: RewardTier.values.byName(data['currentTier'] as String),
        stampsCompleted: data['stampsCompleted'] as int,
        updatedAt: data['updatedAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'userId': userId,
        'availablePoints': availablePoints,
        'lifetimePoints': lifetimePoints,
        'currentTier': currentTier.name,
        'stampsCompleted': stampsCompleted,
        'updatedAt': updatedAt,
      };
}

class RewardLedgerEntry {
  const RewardLedgerEntry({
    required this.id,
    required this.userId,
    this.transactionId,
    this.redemptionId,
    required this.type,
    required this.points,
    required this.reason,
    this.createdAt,
  });
  final String id;
  final String userId;
  final String? transactionId;
  final String? redemptionId;
  final LedgerEntryType type;
  final int points;
  final String reason;
  final DateTime? createdAt;

  factory RewardLedgerEntry.fromMap(Map<String, Object?> data) =>
      RewardLedgerEntry(
        id: data['id'] as String,
        userId: data['userId'] as String,
        transactionId: data['transactionId'] as String?,
        redemptionId: data['redemptionId'] as String?,
        type: LedgerEntryType.values.byName(data['type'] as String),
        points: data['points'] as int,
        reason: data['reason'] as String,
        createdAt: data['createdAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'userId': userId,
        'transactionId': transactionId,
        'redemptionId': redemptionId,
        'type': type.name,
        'points': points,
        'reason': reason,
        'createdAt': createdAt,
      };
}

class MonthlyProgress {
  const MonthlyProgress({
    required this.userId,
    required this.year,
    required this.month,
    required this.fuelSpendPaise,
    required this.fuelQuantityMl,
    required this.verifiedRefills,
    required this.verifiedPartnerRefills,
    required this.firstRefillCompleted,
    required this.secondRefillCompleted,
    required this.verifiedRefillCompleted,
    this.spendTargetCompleted = false,
    required this.litresTargetCompleted,
    required this.missionCompleted,
    required this.stampAwarded,
    this.updatedAt,
  });
  final String userId;
  final int year;
  final int month;
  final int fuelSpendPaise;
  final int fuelQuantityMl;
  final int verifiedRefills;
  final int verifiedPartnerRefills;
  final bool firstRefillCompleted;
  final bool secondRefillCompleted;
  final bool
      verifiedRefillCompleted; // Legacy field, no longer a mission objective.
  final bool spendTargetCompleted;
  final bool litresTargetCompleted;
  final bool missionCompleted;
  final bool stampAwarded;
  final DateTime? updatedAt;

  factory MonthlyProgress.fromMap(Map<String, Object?> data) => MonthlyProgress(
        userId: data['userId'] as String,
        year: data['year'] as int,
        month: data['month'] as int,
        fuelSpendPaise: data['fuelSpendPaise'] as int,
        fuelQuantityMl: data['fuelQuantityMl'] as int,
        verifiedRefills: data['verifiedRefills'] as int,
        verifiedPartnerRefills: data['verifiedPartnerRefills'] as int,
        firstRefillCompleted: data['firstRefillCompleted'] as bool,
        secondRefillCompleted: data['secondRefillCompleted'] as bool,
        verifiedRefillCompleted: data['verifiedRefillCompleted'] as bool,
        spendTargetCompleted: data['spendTargetCompleted'] as bool? ?? false,
        litresTargetCompleted: data['litresTargetCompleted'] as bool,
        missionCompleted: data['missionCompleted'] as bool,
        stampAwarded: data['stampAwarded'] as bool,
        updatedAt: data['updatedAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'userId': userId,
        'year': year,
        'month': month,
        'fuelSpendPaise': fuelSpendPaise,
        'fuelQuantityMl': fuelQuantityMl,
        'verifiedRefills': verifiedRefills,
        'verifiedPartnerRefills': verifiedPartnerRefills,
        'firstRefillCompleted': firstRefillCompleted,
        'secondRefillCompleted': secondRefillCompleted,
        'verifiedRefillCompleted': verifiedRefillCompleted,
        'spendTargetCompleted': spendTargetCompleted,
        'litresTargetCompleted': litresTargetCompleted,
        'missionCompleted': missionCompleted,
        'stampAwarded': stampAwarded,
        'updatedAt': updatedAt,
      };
}

class FuelPassport {
  FuelPassport({
    required this.userId,
    required this.year,
    required List<int> completedMonths,
    required this.totalStamps,
    required this.annualRewardUnlocked,
    this.updatedAt,
  }) : completedMonths = List.unmodifiable(completedMonths);
  final String userId;
  final int year;
  final List<int> completedMonths;
  final int totalStamps;
  final bool annualRewardUnlocked;
  final DateTime? updatedAt;

  factory FuelPassport.fromMap(Map<String, Object?> data) => FuelPassport(
        userId: data['userId'] as String,
        year: data['year'] as int,
        completedMonths: List<int>.unmodifiable(
            (data['completedMonths'] as List).cast<int>()),
        totalStamps: data['totalStamps'] as int,
        annualRewardUnlocked: data['annualRewardUnlocked'] as bool,
        updatedAt: data['updatedAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'userId': userId,
        'year': year,
        'completedMonths': completedMonths,
        'totalStamps': totalStamps,
        'annualRewardUnlocked': annualRewardUnlocked,
        'updatedAt': updatedAt,
      };
}

class Reward {
  const Reward({
    required this.id,
    required this.title,
    required this.description,
    required this.pointsCost,
    required this.type,
    this.valuePaise,
    required this.active,
    this.createdAt,
  });
  final String id;
  final String title;
  final String description;
  final int pointsCost;
  final String type;
  final int? valuePaise;
  final bool active;
  final DateTime? createdAt;

  factory Reward.fromMap(Map<String, Object?> data) => Reward(
        id: data['id'] as String,
        title: data['title'] as String,
        description: data['description'] as String,
        pointsCost: data['pointsCost'] as int,
        type: data['type'] as String,
        valuePaise: data['valuePaise'] as int?,
        active: data['active'] as bool,
        createdAt: data['createdAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'description': description,
        'pointsCost': pointsCost,
        'type': type,
        'valuePaise': valuePaise,
        'active': active,
        'createdAt': createdAt,
      };
}

class RewardRedemption {
  const RewardRedemption({
    required this.id,
    required this.userId,
    required this.rewardId,
    required this.pointsSpent,
    required this.status,
    this.createdAt,
    this.redeemedAt,
  });
  final String id;
  final String userId;
  final String rewardId;
  final int pointsSpent;
  final RedemptionStatus status;
  final DateTime? createdAt;
  final DateTime? redeemedAt;

  factory RewardRedemption.fromMap(Map<String, Object?> data) =>
      RewardRedemption(
        id: data['id'] as String,
        userId: data['userId'] as String,
        rewardId: data['rewardId'] as String,
        pointsSpent: data['pointsSpent'] as int,
        status: RedemptionStatus.values.byName(data['status'] as String),
        createdAt: data['createdAt'] as DateTime?,
        redeemedAt: data['redeemedAt'] as DateTime?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'userId': userId,
        'rewardId': rewardId,
        'pointsSpent': pointsSpent,
        'status': status.name,
        'createdAt': createdAt,
        'redeemedAt': redeemedAt,
      };
}
