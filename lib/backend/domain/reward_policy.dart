import 'models.dart';

/// One definition shared by estimated UI values and future trusted processing.
/// Calling this on a client does not authorize a backend reward mutation.
abstract final class RewardPolicy {
  static const paisePerPoint = 1000;
  static const monthlyTargetMl = 30000;
  static const monthlySpendTargetPaise = 300000;
  static int multiplierBasisPoints(RewardTier tier) => switch (tier) {
        RewardTier.bronze => 10000,
        RewardTier.silver => 11000,
        RewardTier.gold => 12500,
        RewardTier.platinum => 15000,
      };
  static String multiplierLabel(RewardTier tier) =>
      '${(multiplierBasisPoints(tier) / 10000).toStringAsFixed(2)}x';
  static int estimatedPoints(int amountPaise,
      {RewardTier tier = RewardTier.bronze}) {
    if (amountPaise < 0) throw ArgumentError.value(amountPaise);
    return (amountPaise ~/ paisePerPoint) *
        multiplierBasisPoints(tier) ~/
        10000;
  }

  static RewardTier tierFor(int stamps) => stamps >= 12
      ? RewardTier.platinum
      : stamps >= 6
          ? RewardTier.gold
          : stamps >= 3
              ? RewardTier.silver
              : RewardTier.bronze;
  static double tankProgress(int quantityMl) =>
      (quantityMl / monthlyTargetMl).clamp(0.0, 1.0);
  static bool missionComplete({
    required int verifiedPartnerRefills,
    required int verifiedRefills,
    required int quantityMl,
    required int fuelSpendPaise,
  }) =>
      verifiedPartnerRefills >= 2 &&
      fuelSpendPaise >= monthlySpendTargetPaise &&
      quantityMl >= monthlyTargetMl;
  static bool shouldAwardStamp({
    required bool missionCompleted,
    required bool stampAwarded,
  }) =>
      missionCompleted && !stampAwarded;
  static bool annualRewardEligible(Iterable<int> months) =>
      months.where((month) => month >= 1 && month <= 12).toSet().length == 12;
}

/// Integer storage units; floating-point conversions are display-only.
abstract final class FuelUnits {
  static int paiseFromRupees(String input) => _decimalUnits(input, 2);
  static int mlFromLitres(String input) => _decimalUnits(input, 3);
  static int _decimalUnits(String input, int digits) {
    final match = RegExp('^([0-9]+)(?:[.]([0-9]{1,$digits}))?\$')
        .firstMatch(input.trim());
    if (match == null) throw const FormatException('Invalid decimal amount');
    final scale = digits == 2 ? 100 : 1000;
    return int.parse(match[1]!) * scale +
        int.parse((match[2] ?? '').padRight(digits, '0'));
  }

  static double rupeesForDisplay(int paise) => paise / 100;
  static double litresForDisplay(int ml) => ml / 1000;
  static int quantityForAmount(int amountPaise, int pricePerLitrePaise) {
    if (amountPaise <= 0 || pricePerLitrePaise <= 0) {
      throw ArgumentError('Amount and litre price must be positive');
    }
    return (amountPaise * 1000 + pricePerLitrePaise ~/ 2) ~/ pricePerLitrePaise;
  }
}

abstract final class BackendIds {
  static String monthlyProgress(String uid, int year, int month) {
    if (month < 1 || month > 12) throw ArgumentError.value(month);
    return '${uid}_${year}_${month.toString().padLeft(2, '0')}';
  }

  static String passport(String uid, int year) => '${uid}_$year';
}
