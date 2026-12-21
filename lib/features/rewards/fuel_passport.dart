import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/demo_fuel_repository.dart';
import '../fuel/fuel_providers.dart';
import '../fuel/fuel_widgets.dart';
import 'reward_models.dart';

class MonthlyMissionCard extends StatelessWidget {
  const MonthlyMissionCard({super.key, required this.data});
  final FuelSnapshot data;
  @override
  Widget build(BuildContext context) => AnimatedFuelPayCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FuelSectionTitle('${data.programMonth.toUpperCase()} MISSION'),
        const SizedBox(height: 6),
        Text('${data.missions.where((m) => m.completed).length} / 4 completed',
            style: const TextStyle(color: FuelPayTheme.accentWarm)),
        const SizedBox(height: 14),
        for (final mission in data.missions)
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                Icon(
                    mission.completed
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: mission.completed
                        ? FuelPayTheme.successGreen
                        : FuelPayTheme.textTertiary),
                const SizedBox(width: 10),
                Expanded(child: Text(mission.title))
              ])),
        const Divider(),
        Text(
            data.stampAwarded
                ? '${data.programMonth.toUpperCase()} MISSION COMPLETE\nFuel Stamp Unlocked'
                : 'Complete mission \u2192 Unlock ${data.programMonth} Fuel Stamp',
            style: const TextStyle(
                color: FuelPayTheme.accentWarm, fontWeight: FontWeight.w700)),
      ]));
}

class FuelPassportCard extends StatelessWidget {
  const FuelPassportCard({super.key, required this.data});
  final FuelSnapshot data;
  @override
  Widget build(BuildContext context) => PremiumCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const FuelSectionTitle('YOUR FUEL PASSPORT',
            subtitle:
                'Complete monthly fuel missions to unlock your annual fuel reward.'),
        const SizedBox(height: 16),
        Text('${data.account.stampsCompleted} / 12 STAMPS',
            style: const TextStyle(
                color: FuelPayTheme.accentWarm,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.3)),
        const SizedBox(height: 18),
        LayoutBuilder(
            builder: (context, constraints) =>
                Wrap(spacing: 10, runSpacing: 12, children: [
                  for (final month in data.passport)
                    SizedBox(
                        width: (constraints.maxWidth - 30) / 4,
                        child: Semantics(
                            label:
                                '${month.month} ${month.completed ? 'complete' : month.locked ? 'locked' : month.isCurrent ? 'current' : 'incomplete'}',
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                  color: month.completed
                                      ? FuelPayTheme.accentWarm
                                          .withValues(alpha: 0.09)
                                      : FuelPayTheme.pageBackground,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: month.isCurrent
                                          ? FuelPayTheme.accent
                                          : month.completed
                                              ? FuelPayTheme.accentWarm
                                                  .withValues(alpha: 0.4)
                                              : FuelPayTheme.borderLight)),
                              child: Column(children: [
                                Icon(
                                    month.completed
                                        ? Icons.verified_outlined
                                        : month.locked
                                            ? Icons.lock_outline_rounded
                                            : month.isCurrent
                                                ? Icons
                                                    .local_gas_station_rounded
                                                : Icons.circle_outlined,
                                    size: 26,
                                    color: month.completed
                                        ? FuelPayTheme.accentWarm
                                        : month.isCurrent
                                            ? FuelPayTheme.accent
                                            : FuelPayTheme.textTertiary),
                                const SizedBox(height: 7),
                                Text(month.month,
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800)),
                                Text(
                                    month.isCurrent
                                        ? 'CURRENT'
                                        : month.locked
                                            ? 'LOCKED'
                                            : month.completed
                                                ? 'STAMPED'
                                                : 'MISSED',
                                    style: const TextStyle(
                                        fontSize: 8,
                                        color: FuelPayTheme.textTertiary))
                              ]),
                            )))
                ])),
        const SizedBox(height: 20),
        const Divider(),
        const SizedBox(height: 8),
        const Text('ANNUAL FUEL REWARD',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.5,
                color: FuelPayTheme.accentWarm)),
        const SizedBox(height: 8),
        Text('Up to ₹3,000 Fuel Reward',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(
            data.annualRewardUnlocked
                ? '12 stamps complete. Annual reward eligibility unlocked; payout is not available in this phase.'
                : 'Complete 12 monthly stamps. Program goal · not earned yet.',
            style: const TextStyle(
                fontSize: 12, color: FuelPayTheme.textSecondary)),
      ]));
}

class MembershipCard extends StatelessWidget {
  const MembershipCard(
      {super.key, required this.account, this.showTiers = false});
  final RewardAccount account;
  final bool showTiers;
  @override
  Widget build(BuildContext context) => PremiumCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${account.currentTier.label.toUpperCase()} MEMBER',
            style: const TextStyle(
                color: FuelPayTheme.accentWarm,
                letterSpacing: 2,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Text('${account.stampsCompleted} / 12 stamps · Platinum at 12 stamps'),
        const SizedBox(height: 12),
        LinearProgressIndicator(
            value: account.stampsCompleted / 12,
            minHeight: 6,
            borderRadius: BorderRadius.circular(4)),
        if (showTiers) ...[
          const SizedBox(height: 18),
          for (final tier in RewardTier.values)
            Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                    '${tier.label} · ${tier.stampsRequired == 0 ? 'Join the app' : '${tier.stampsRequired} monthly stamps'}\n${tier.multiplierLabel} points multiplier \u00b7 ${tier.benefit}',
                    style: Theme.of(context).textTheme.bodyMedium))
        ],
      ]));
}

class FuelPassportPage extends ConsumerWidget {
  const FuelPassportPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(fuelProvider);
    return FuelPage(title: 'Fuel Passport', children: [
      FuelPassportCard(data: data),
      MonthlyMissionCard(data: data),
      MembershipCard(account: data.account, showTiers: true)
    ]);
  }
}
