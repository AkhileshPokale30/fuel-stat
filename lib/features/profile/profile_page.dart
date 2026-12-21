import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_providers.dart';
import '../fuel/fuel_providers.dart';
import '../fuel/fuel_widgets.dart';
import '../../backend/backend_providers.dart';
import '../../backend/vehicle_editor.dart';
import '../rewards/upgrade_tier.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});
  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _loggingOut = false;
  Future<void> _logout() async {
    setState(() => _loggingOut = true);
    try {
      if (!ref.read(demoSessionProvider)) {
        await ref.read(authRepositoryProvider).signOut();
      }
      if (!mounted) return;
      ref.read(demoSessionProvider.notifier).state = false;
      ref.read(fuelProvider.notifier).reset();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not sign out. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(fuelProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final demo = ref.watch(backendModeProvider) == BackendMode.demo;
    final profile = demo ? null : ref.watch(appUserProvider).valueOrNull;
    return FuelPage(title: 'Profile', children: [
      PremiumCard(
          child: Row(children: [
        const CircleAvatar(
            radius: 28, child: Icon(Icons.person_rounded, size: 32)),
        const SizedBox(width: 16),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              demo
                  ? 'Arjun'
                  : profile?.displayName ??
                      user?.displayName ??
                      'Fuel Stat member',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text(demo
              ? 'Demo User · not authenticated'
              : profile?.email ?? user?.email ?? 'Signed in with Google'),
        ]))
      ])),
      UpgradeTierCard(account: data.account),
      FuelStat(
          label: 'Fuel Points',
          value: groupedNumber(data.pointsBalance),
          icon: Icons.stars_rounded),
      const PremiumCard(child: CurrentVehicleCard()),
      FuelPayButton(
          label: 'FUEL PASSPORT · ${data.account.stampsCompleted} / 12',
          onPressed: () => context.push('/passport')),
      const PremiumCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FuelSectionTitle('Preferences'),
        SizedBox(height: 12),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: false,
            onChanged: null,
            title: Text('Push notifications'),
            subtitle: Text('Coming soon')),
      ])),
      if (demo)
        OutlinedButton(
            onPressed: () async {
              final reset = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                          title: const Text('Reset demo progress?'),
                          content: const Text(
                              'Restore 2,450 points, 18.4 L and 7 stamps. Local refills and redemptions will be cleared.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('CANCEL')),
                            TextButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('RESET DEMO'))
                          ]));
              if (reset == true && context.mounted) {
                ref.read(fuelProvider.notifier).reset();
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Demo restored to the starting account.')));
              }
            },
            child: const Text('RESET DEMO PROGRESS')),
      FuelPayButton(
          label: 'LOG OUT',
          variant: FuelPayButtonVariant.danger,
          isLoading: _loggingOut,
          isEnabled: !_loggingOut,
          onPressed: _logout),
      Text(
          demo
              ? 'Business data is simulated and kept in memory. Google identity is real when signed in. Restarting or logging out resets the demo.'
              : 'Your profile, vehicles and submitted fuel records use Supabase. Reward verification and redemption require trusted backend processing.',
          textAlign: TextAlign.center),
    ]);
  }
}
