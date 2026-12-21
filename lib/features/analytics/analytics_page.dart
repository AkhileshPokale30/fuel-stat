import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/demo_fuel_repository.dart';
import '../fuel/fuel_providers.dart';
import '../fuel/fuel_widgets.dart';
import '../../backend/backend_providers.dart';
import '../../backend/presentation_adapter.dart';

class AnalyticsPage extends ConsumerWidget {
  const AnalyticsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(fuelProvider);
    final demo = ref.watch(backendModeProvider) == BackendMode.demo;
    final stations = ref.watch(displayStationsProvider);
    final spend = stations
        .map((s) => data.transactions
            .where((t) => t.stationId == s.id && (demo || t.verified))
            .fold(0.0, (sum, t) => sum + t.amount))
        .toList();
    return FuelPage(title: 'Fuel Analytics', children: [
      FuelSectionTitle('Every litre, accounted for',
          subtitle: demo
              ? 'October 2026 · local demo account'
              : 'Backend verified monthly totals'),
      FuelStatGrid(children: [
        FuelStat(
            label: 'Fuel spend this month',
            value: rupees(data.monthlySpend),
            icon: Icons.payments_outlined),
        FuelStat(
            label: 'Fuel purchased',
            value: '${data.totalLitres.toStringAsFixed(1)} L'),
        FuelStat(
            label: 'Fuel Points earned',
            value: '${data.monthlyPoints}',
            icon: Icons.stars_rounded),
        if (demo)
          FuelStat(
              label: 'Savings this month · demo',
              value: rupees(DemoFuelRepository.savingsThisMonth),
              icon: Icons.savings_rounded),
        FuelStat(
            label: 'Partner refills',
            value: '${data.partnerRefills}',
            icon: Icons.handshake_outlined),
        FuelStat(
            label: 'All fuel refills',
            value: '${data.transactions.length}',
            icon: Icons.receipt_long_rounded),
      ]),
      Text(demo
          ? 'Tank Meter tracks qualifying partner litres. Fuel purchased includes all petrol pumps. Savings are seeded demo history; unlocking a reward does not count as realised savings.'
          : 'Monthly totals come from backend-processed verified transactions. Pending records do not count toward progress. The station chart shows verified history.'),
      PremiumCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const FuelSectionTitle('Fuel spend by petrol pump',
            subtitle: '₹ · October 2026'),
        const SizedBox(height: 24),
        SizedBox(
            height: 210,
            child: BarChart(BarChartData(
              alignment: BarChartAlignment.spaceAround,
              barTouchData: BarTouchData(enabled: false),
              borderData: FlBorderData(show: false),
              gridData: const FlGridData(show: false),
              titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 34,
                          getTitlesWidget: (value, meta) {
                            final i = value.toInt();
                            return Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                    i >= 0 && i < stations.length
                                        ? stations[i].brand
                                        : '',
                                    style: const TextStyle(fontSize: 10)));
                          }))),
              barGroups: List.generate(
                  stations.length,
                  (i) => BarChartGroupData(x: i, barRods: [
                        BarChartRodData(
                            toY: spend[i],
                            color: i < 2
                                ? FuelPayTheme.accent
                                : FuelPayTheme.accentWarm,
                            width: 28,
                            borderRadius: BorderRadius.circular(7))
                      ])),
            ))),
        const SizedBox(height: 10),
        for (var i = 0; i < stations.length; i++)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(child: Text(stations[i].brand)),
                Text(rupees(spend[i]))
              ])),
      ])),
      const FuelSectionTitle('Recent fuel transactions'),
      ...data.transactions.take(4).map(FuelTransactionCard.new),
    ]);
  }
}
