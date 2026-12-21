import 'package:flutter/material.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import 'reward_models.dart';

class TankMeter extends StatelessWidget {
  const TankMeter({super.key, required this.account});
  final RewardAccount account;
  @override
  Widget build(BuildContext context) {
    final progress =
        (account.monthlyLitres / account.monthlyTargetLitres).clamp(0.0, 1.0);
    return PremiumCard(
        gradient: const LinearGradient(
            colors: [Color(0xFFEAF0E7), Color(0xFFF4F6F0)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('TANK METER',
              style: TextStyle(
                  letterSpacing: 2,
                  fontSize: 12,
                  color: FuelPayTheme.accentSoft,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 20),
          Text(
              '${account.monthlyLitres.toStringAsFixed(2).replaceFirst(RegExp(r"0$"), "")} L / ${account.monthlyTargetLitres.toStringAsFixed(0)} L',
              style: Theme.of(context).textTheme.displayMedium),
          const SizedBox(height: 20),
          TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progress),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (context, value, child) => Semantics(
                  label: 'Monthly tank ${(progress * 100).round()} percent',
                  child: Container(
                    height: 96,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                        color: const Color(0xFFD7E2D5),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: FuelPayTheme.borderLight)),
                    child: Stack(children: [
                      Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                              widthFactor: value,
                              heightFactor: 1,
                              child: Container(
                                  decoration: const BoxDecoration(
                                      gradient: LinearGradient(colors: [
                                Color(0xFFB3C7A1),
                                Color(0xFFD6DC91)
                              ]))))),
                      Positioned.fill(
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: List.generate(
                                  5,
                                  (_) => Container(
                                      width: 1,
                                      height: 75,
                                      color: Colors.white
                                          .withValues(alpha: 0.12))))),
                      Center(
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.local_gas_station_rounded, size: 30),
                        const SizedBox(width: 10),
                        Text('${(value * 100).round()}%',
                            style: Theme.of(context).textTheme.displayLarge)
                      ])),
                    ]),
                  ))),
          const SizedBox(height: 16),
          Text(
              progress >= 1
                  ? 'MONTHLY TANK COMPLETE'
                  : 'Fill ${(account.monthlyTargetLitres - account.monthlyLitres).toStringAsFixed(1)} L more to complete your monthly target',
              style: const TextStyle(
                  color: FuelPayTheme.textPrimary,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(account.targetDescription,
              style: const TextStyle(
                  fontSize: 11, color: FuelPayTheme.textTertiary)),
        ]));
  }
}
