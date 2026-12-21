import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../backend/backend_providers.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import 'fuel_models.dart';

String groupedNumber(num value) => value
    .toStringAsFixed(0)
    .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},');
String rupees(num value) {
  final parts = value.toStringAsFixed(value % 1 == 0 ? 0 : 2).split('.');
  final whole = parts.first
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},');
  return '₹$whole${parts.length == 2 ? '.${parts.last}' : ''}';
}

class FuelPage extends ConsumerWidget {
  const FuelPage({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: FuelPayAppBar(title: title, isTransparent: true),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 120),
            children: [
              Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                      ref.watch(backendModeProvider) == BackendMode.demo
                          ? 'DEMO PROGRAM  •  OCTOBER 2026'
                          : ref
                                      .watch(backendViewProvider)
                                      .valueOrNull
                                      ?.feed
                                      .isFromCache ==
                                  true
                              ? 'Showing saved fuel transactions'
                              : 'Fuel Points from verified fuel payments',
                      style: const TextStyle(
                          color: FuelPayTheme.textSecondary,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8))),
              for (final child in children)
                Padding(
                    padding: const EdgeInsets.only(bottom: 18), child: child),
            ]),
      );
}

class FuelSectionTitle extends StatelessWidget {
  const FuelSectionTitle(this.title, {super.key, this.subtitle});
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        if (subtitle != null) ...[
          const SizedBox(height: 5),
          Text(subtitle!, style: Theme.of(context).textTheme.bodySmall)
        ],
      ]);
}

class FuelStat extends StatelessWidget {
  const FuelStat(
      {super.key,
      required this.label,
      required this.value,
      this.icon = Icons.local_gas_station_rounded});
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => PremiumCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: FuelPayTheme.accentWarm, size: 22),
        const SizedBox(height: 14),
        Text(value, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]));
}

class FuelStatGrid extends StatelessWidget {
  const FuelStatGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, constraints) =>
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (final child in children)
              SizedBox(width: (constraints.maxWidth - 12) / 2, child: child)
          ]));
}

class FuelTransactionCard extends StatelessWidget {
  const FuelTransactionCard(this.transaction, {super.key});
  final FuelTransaction transaction;
  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final date =
        '${t.timestamp.day.toString().padLeft(2, '0')}/${t.timestamp.month.toString().padLeft(2, '0')}/${t.timestamp.year} · ${t.timestamp.hour.toString().padLeft(2, '0')}:${t.timestamp.minute.toString().padLeft(2, '0')}';
    return PremiumCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.local_gas_station_rounded, color: FuelPayTheme.accent),
        const SizedBox(width: 10),
        Expanded(
            child: Text(t.stationName,
                style: Theme.of(context).textTheme.titleMedium)),
        const SizedBox(width: 8),
        Text(rupees(t.amount), style: Theme.of(context).textTheme.titleMedium),
      ]),
      const SizedBox(height: 12),
      Text(
          '${t.fuelType.label} · ${t.litres.toStringAsFixed(2)} L · ₹${t.pricePerLitre.toStringAsFixed(2)}/L'),
      const SizedBox(height: 10),
      Wrap(spacing: 14, runSpacing: 6, children: [
        if (t.verified || t.statusLabel == null)
          Text('+${t.pointsEarned} points',
              style: const TextStyle(
                  color: FuelPayTheme.accentWarm, fontWeight: FontWeight.w700)),
        Text(t.statusLabel ?? (t.verified ? '✓ Verified · demo' : 'Pending'),
            style: const TextStyle(
                color: FuelPayTheme.successGreen, fontSize: 12)),
      ]),
      if (t.statusMessage != null) ...[
        const SizedBox(height: 6),
        Text(t.statusMessage!, style: Theme.of(context).textTheme.bodySmall),
      ],
      const SizedBox(height: 8),
      Text(date, style: Theme.of(context).textTheme.bodySmall),
    ]));
  }
}

Future<void> showFuelSuccess(BuildContext context,
        {required String title, required String message}) =>
    showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              icon: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.6, end: 1),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutBack,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: const Icon(Icons.verified_rounded,
                      color: FuelPayTheme.successGreen, size: 64)),
              title: Text(title, textAlign: TextAlign.center),
              content: Text(message, textAlign: TextAlign.center),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('DONE'))
              ],
            ));
