import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_providers.dart';
import '../fuel/fuel_providers.dart';
import '../fuel/fuel_widgets.dart';
import '../rewards/fuel_passport.dart';
import '../rewards/tank_meter.dart';
import '../../backend/backend_providers.dart';
import '../../backend/monthly_stats.dart';
import '../rewards/member_card.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(fuelProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final demo = ref.watch(backendModeProvider) == BackendMode.demo;
    final earned = ref.watch(monthlyPointsEarnedProvider);
    final savings = ref.watch(monthlySavingsPaiseProvider);
    final profileName =
        demo ? null : ref.watch(appUserProvider).valueOrNull?.displayName;
    final name = (profileName ?? user?.displayName)?.trim().split(' ').first;
    return FuelPage(title: 'Fuel Stat', children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            'Good evening, ${name == null || name.isEmpty ? (demo ? 'Arjun' : 'Fuel Stat member') : name}',
            style: Theme.of(context).textTheme.displayMedium),
        const SizedBox(height: 8),
        Text('EVERY REFILL. A LITTLE MORE.',
            style: const TextStyle(
                color: FuelPayTheme.accentWarm,
                fontWeight: FontWeight.w800,
                fontSize: 10,
                letterSpacing: 1.8)),
      ]),
      FuelMemberCard(
          account: data.account, onRewards: () => context.go('/rewards')),
      Row(children: [
        Expanded(
            child: FilledButton.icon(
                onPressed: () => context.go('/pay'),
                icon: const Icon(Icons.north_east_rounded, size: 18),
                label: const Text('Pay for fuel'))),
        const SizedBox(width: 10),
        Expanded(
            child: OutlinedButton.icon(
                onPressed: () => context.go('/stations'),
                icon: const Icon(Icons.map_outlined, size: 18),
                label: const Text('Find a station'))),
      ]),
      TankMeter(account: data.account),
      const FuelSectionTitle('MONTHLY STATS',
          subtitle: 'From verified fuel transactions'),
      FuelStatGrid(children: [
        FuelStat(
            label: 'Fuel spend',
            value: rupees(data.monthlySpend),
            icon: Icons.account_balance_wallet_outlined),
        FuelStat(
            label: 'Verified refills',
            value: '${data.partnerRefills}',
            icon: Icons.local_gas_station_outlined),
        FuelStat(
            label: 'Points earned',
            value: earned.when(
                data: (points) => '+$points',
                loading: () => 'Loading…',
                error: (_, __) => 'Unavailable'),
            icon: Icons.stars_outlined),
        FuelStat(
            label: demo ? 'Rewards saved (demo)' : 'Rewards saved',
            value: savings.when(
                data: (paise) =>
                    paise == null ? 'Unavailable' : rupees(paise / 100),
                loading: () => 'Loading…',
                error: (_, __) => 'Unavailable'),
            icon: Icons.savings_outlined),
      ]),
      MonthlyMissionCard(data: data),
      FuelPassportCard(data: data),
      FuelPayButton(
          label: 'OPEN FUEL PASSPORT',
          icon: const Icon(Icons.auto_awesome_rounded),
          onPressed: () => context.push('/passport')),
      const FuelSectionTitle('Recent fuel transactions',
          subtitle: 'One account. Every refill and every point.'),
      if (data.transactions.isEmpty) const Text('No fuel transactions yet.'),
      ...data.transactions.take(3).map(FuelTransactionCard.new),
    ]);
  }
}
