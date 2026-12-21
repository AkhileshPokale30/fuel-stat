import 'package:flutter/material.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/fuel_widgets.dart';
import 'reward_models.dart';

class UpgradeTierCard extends StatelessWidget {
  const UpgradeTierCard({super.key, required this.account});
  final RewardAccount account;
  @override
  Widget build(BuildContext context) => PremiumCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const FuelSectionTitle('Fuel Tier'),
        const SizedBox(height: 10),
        Text(
            '${account.currentTier.label} · ${account.currentTier.multiplierLabel} multiplier'),
        Text('${account.stampsCompleted} / 12 Fuel Stamps'),
        TextButton(
            onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (context) => SafeArea(
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FuelSectionTitle('Upgrade Tier',
                                  subtitle:
                                      'Automatic upgrades. No payment required.'),
                              const SizedBox(height: 18),
                              Text(
                                  '${account.currentTier.label.toUpperCase()} · ${account.stampsCompleted} / 12 Fuel Stamps'),
                              Text(
                                  'Current multiplier: ${account.currentTier.multiplierLabel}'),
                              const SizedBox(height: 12),
                              if (account.currentTier.nextTier
                                  case final next?) ...[
                                Text('Next: ${next.label.toUpperCase()}'),
                                Text(
                                    '${(next.stampsRequired - account.stampsCompleted).clamp(0, 12)} more Fuel Stamps required'),
                                Text(
                                    '${next.label} multiplier: ${next.multiplierLabel}'),
                              ] else
                                const Text(
                                    'Platinum reached · maximum 1.50x multiplier'),
                              const Divider(height: 28),
                              for (final tier in RewardTier.values)
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 14),
                                    child: Text(
                                        '${tier.label} · ${tier.stampsRequired} stamps · ${tier.multiplierLabel}\n${tier.benefit}')),
                              const Text(
                                  'Complete all four monthly objectives to unlock one Fuel Stamp. Your tier upgrades automatically when you reach its stamp requirement.'),
                              const SizedBox(height: 12),
                              TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('DONE')),
                            ])))),
            child: const Text('VIEW UPGRADE PATH')),
      ]));
}
