import '../../backend/domain/reward_policy.dart';
import '../../backend/domain/models.dart' as domain;

enum RewardTier { bronze, silver, gold, platinum }

extension RewardTierDetails on RewardTier {
  String get label => switch (this) {
        RewardTier.bronze => 'Bronze',
        RewardTier.silver => 'Silver',
        RewardTier.gold => 'Gold',
        RewardTier.platinum => 'Platinum'
      };
  int get multiplierBasisPoints =>
      RewardPolicy.multiplierBasisPoints(domain.RewardTier.values.byName(name));
  String get multiplierLabel =>
      RewardPolicy.multiplierLabel(domain.RewardTier.values.byName(name));
  RewardTier? get nextTier => index == RewardTier.values.length - 1
      ? null
      : RewardTier.values[index + 1];
  String get benefit => switch (this) {
        RewardTier.bronze => 'Basic rewards',
        RewardTier.silver => 'Better partner offers',
        RewardTier.gold => 'Fuel cashback boosts',
        RewardTier.platinum => 'Annual fuel reward'
      };
  int get stampsRequired => switch (this) {
        RewardTier.bronze => 0,
        RewardTier.silver => 3,
        RewardTier.gold => 6,
        RewardTier.platinum => 12
      };
}

class RewardAccount {
  const RewardAccount(
      {required this.pointsBalance,
      required this.lifetimePoints,
      required this.currentTier,
      required this.monthlyLitres,
      required this.monthlyTargetLitres,
      required this.currentStreak,
      required this.stampsCompleted,
      this.targetDescription =
          'Qualifying partner litres · monthly goal, not your vehicle’s fuel level.'});
  final int pointsBalance, lifetimePoints, currentStreak, stampsCompleted;
  final RewardTier currentTier;
  final double monthlyLitres, monthlyTargetLitres;
  final String targetDescription;
}

class FuelMission {
  const FuelMission(
      {required this.id,
      required this.title,
      required this.description,
      required this.currentValue,
      required this.targetValue,
      required this.rewardDescription});
  final String id, title, description, rewardDescription;
  final double currentValue, targetValue;
  bool get completed => currentValue >= targetValue;
}

class FuelPassportMonth {
  const FuelPassportMonth(
      {required this.month,
      required this.completed,
      required this.progress,
      this.isCurrent = false,
      this.locked = false});
  final String month;
  final bool completed, isCurrent, locked;
  final double progress;
}

class FuelReward {
  const FuelReward(this.id, this.title, this.pointsCost);
  final String id, title;
  final int pointsCost;
}

/// Display estimates only; trusted processing owns awarded points.
abstract final class RewardRules {
  static const rupeesPerPoint = RewardPolicy.paisePerPoint ~/ 100;
  static const monthlyTargetLitres = RewardPolicy.monthlyTargetMl / 1000;
  static int pointsFor(double amount, {RewardTier tier = RewardTier.bronze}) =>
      RewardPolicy.estimatedPoints((amount * 100).round(),
          tier: domain.RewardTier.values.byName(tier.name));
  static double litresFor(double amount, double price) =>
      double.parse((amount / price).toStringAsFixed(2));
  static RewardTier tierFor(int stamps) =>
      RewardTier.values.byName(RewardPolicy.tierFor(stamps).name);
}
