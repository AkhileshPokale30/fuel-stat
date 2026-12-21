import 'package:flutter/material.dart';
import '../../core/theme/theme_extended.dart';
import '../fuel/fuel_widgets.dart';
import 'reward_models.dart';

/// A view of the existing rewards account, independent of paid membership.
class FuelMemberCard extends StatelessWidget {
  const FuelMemberCard({super.key, required this.account, this.onRewards});
  final RewardAccount account;
  final VoidCallback? onRewards;

  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: FuelPayTheme.ink,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Stack(children: [
          Positioned(
            right: -45,
            top: -70,
            child: ExcludeSemantics(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white12, width: 38),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(
                  child: Text('FUEL STAT / MEMBER',
                      style: TextStyle(
                          color: Color(0xFFC4DBCB),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2)),
                ),
                const Icon(Icons.auto_awesome,
                    color: FuelPayTheme.amber, size: 22),
              ]),
              const SizedBox(height: 26),
              Text(groupedNumber(account.pointsBalance),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 44,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -2,
                      height: 1.1)),
              const Text('Fuel Points',
                  style: TextStyle(color: Color(0xFFC4DBCB), fontSize: 14)),
              const SizedBox(height: 22),
              Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                          color: FuelPayTheme.amber,
                          borderRadius: BorderRadius.circular(8)),
                      child: Text(
                          '${account.currentTier.label.toUpperCase()} · ${account.currentTier.multiplierLabel}',
                          style: const TextStyle(
                              color: FuelPayTheme.ink,
                              fontSize: 11,
                              fontWeight: FontWeight.w800)),
                    ),
                    Text('${account.stampsCompleted}/12 stamps',
                        style: const TextStyle(
                            color: Color(0xFFC4DBCB), fontSize: 12)),
                    if (onRewards != null)
                      TextButton(
                        onPressed: onRewards,
                        style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: const Text('Explore rewards →'),
                      ),
                  ]),
            ]),
          ),
        ]),
      );
}

class RewardArtwork extends StatelessWidget {
  const RewardArtwork({super.key, required this.title, this.compact = false});
  final String title;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fuel =
        RegExp('fuel|cashback|petrol', caseSensitive: false).hasMatch(title);
    return ExcludeSemantics(
      child: Container(
        height: compact ? 90 : 136,
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: fuel ? const Color(0xFFF5D994) : const Color(0xFFDCE8DD),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Stack(children: [
          Positioned(
              right: -20,
              top: -45,
              child: Container(
                  width: 170,
                  height: 170,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white38, width: 24)))),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              Expanded(
                  child: Text(
                      fuel
                          ? 'A little more\nfor the road.'
                          : 'Good things\nahead.',
                      style: TextStyle(
                          color: FuelPayTheme.ink,
                          fontSize: compact ? 17 : 23,
                          fontWeight: FontWeight.w800,
                          height: 1.12,
                          letterSpacing: -0.7))),
              Icon(
                  fuel ? Icons.local_gas_station_rounded : Icons.redeem_rounded,
                  size: compact ? 52 : 76,
                  color: FuelPayTheme.ink),
            ]),
          ),
        ]),
      ),
    );
  }
}
