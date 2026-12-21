import '../domain/models.dart';

abstract interface class UserRepository {
  /// Create missing profile + zero reward account atomically. Preserve existing.
  Future<void> ensureCurrentUser();
  Stream<AppUser?> watchCurrentUser();
  Future<void> updateProfile({
    required String displayName,
    String? phoneNumber,
  });
}

abstract interface class VehicleRepository {
  Stream<List<Vehicle>> getVehicles();
  Future<String> createVehicle({
    required String nickname,
    required String registrationNumber,
    required String vehicleType,
    required FuelType fuelType,
    String? make,
    String? model,
    int? modelYear,
  });
  Future<void> updateVehicle(
    String id, {
    required String nickname,
    required String registrationNumber,
    required String vehicleType,
    required FuelType fuelType,
    String? make,
    String? model,
    int? modelYear,
  });
  Future<void> deleteVehicle(String id);
}

class VehicleSaveFailure implements Exception {
  const VehicleSaveFailure(this.message);
  final String message;
}

abstract interface class StationRepository {
  Stream<List<FuelStation>> getStations({bool partnersOnly = false});
  Future<FuelStation?> getStationById(String id);
}

class FuelTransactionInput {
  const FuelTransactionInput({
    required this.vehicleId,
    required this.stationId,
    required this.fuelType,
    required this.amountPaise,
    required this.quantityMl,
    required this.pricePerLitrePaise,
    this.paymentId,
  });
  final String vehicleId, stationId;
  final String? paymentId;
  final FuelType fuelType;
  final int amountPaise, quantityMl, pricePerLitrePaise;
  void validate() {
    if (vehicleId.isEmpty ||
        stationId.isEmpty ||
        amountPaise < 10000 ||
        amountPaise > 1000000 ||
        quantityMl <= 0 ||
        quantityMl > 200000 ||
        pricePerLitrePaise <= 0 ||
        pricePerLitrePaise > 100000) {
      throw ArgumentError('Invalid fuel transaction');
    }
    if ((amountPaise * 1000 - quantityMl * pricePerLitrePaise).abs() >
        pricePerLitrePaise) {
      throw ArgumentError('Fuel quantity does not match amount and price');
    }
  }
}

/// Metadata distinguishes queued writes and cached state from server-confirmed
/// records. Even a server-confirmed pending record has no verification/points.
class TransactionFeed {
  const TransactionFeed(
    this.transactions, {
    this.pendingWriteIds = const {},
    this.isFromCache = false,
  });
  final List<FuelTransaction> transactions;
  final Set<String> pendingWriteIds;
  final bool isFromCache;
}

abstract interface class FuelTransactionRepository {
  Stream<TransactionFeed> getTransactions();

  /// Stable client request ID allows retrying an offline/timed-out submission.
  String newTransactionId();
  Future<void> createTransaction(String requestId, FuelTransactionInput input);
}

abstract interface class RewardsRepository {
  Stream<RewardAccount?> watchAccount();
  Stream<List<RewardLedgerEntry>> watchLedger();
  Stream<List<Reward>> getRewards();
  Stream<List<RewardRedemption>> getRedemptions();
}

abstract interface class PassportRepository {
  Stream<MonthlyProgress?> watchMonthlyProgress(int year, int month);
  Stream<FuelPassport?> watchPassport(int year);
}

/// Trusted server only. No client implementation in this phase.
/// Verification must authenticate a privileged verifier, validate station and
/// receipt evidence, and atomically deduplicate by transaction ID before credit.
abstract interface class VerifiedTransactionProcessor {
  Future<void> verifyAndProcess(String transactionId);
  Future<void> reverseAndProcess(String transactionId);
}

/// The trusted callable checks active catalogue, balance, and ownership and writes
/// an atomic account debit + immutable ledger + redemption using requestId.
abstract interface class RedemptionService {
  Future<String> redeem({required String rewardId, required String requestId});
}
