import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../backend/backend_providers.dart';
import '../auth/auth_providers.dart';

import '../payments/pay_page.dart';
import '../dashboard/dashboard_page.dart';
import '../profile/profile_page.dart';
import '../stations/stations_page.dart';
import '../wallet/wallet_page.dart';
import '../../core/theme/theme_extended.dart';

// Keep the selected tab through an account-gate refresh, such as adding a vehicle.
// Route entries and identity/mode changes reset this small presentation memory.
class AppTabMemory {
  int index = 0;
  int? entryIndex;
  String? stationId;
}

final appTabMemoryProvider = Provider<AppTabMemory>((ref) {
  ref.watch(backendModeProvider);
  ref.watch(authStateProvider.select((s) => s.valueOrNull?.uid));
  return AppTabMemory();
});

class AppShellPage extends ConsumerStatefulWidget {
  const AppShellPage({super.key, this.initialIndex = 0, this.stationId});
  final int initialIndex;
  final String? stationId;

  @override
  ConsumerState<AppShellPage> createState() => _AppShellPageState();
}

class _AppShellPageState extends ConsumerState<AppShellPage> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    final memory = ref.read(appTabMemoryProvider);
    if (memory.entryIndex != widget.initialIndex ||
        memory.stationId != widget.stationId) {
      memory.index = widget.initialIndex;
      memory.entryIndex = widget.initialIndex;
      memory.stationId = widget.stationId;
    }
    _selectedIndex = memory.index;
  }

  @override
  void didUpdateWidget(AppShellPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialIndex != widget.initialIndex ||
        oldWidget.stationId != widget.stationId) {
      _selectedIndex = widget.initialIndex;
      final memory = ref.read(appTabMemoryProvider);
      memory.index = widget.initialIndex;
      memory.entryIndex = widget.initialIndex;
      memory.stationId = widget.stationId;
    }
  }

  List<Widget> get _pages => [
        DashboardPage(),
        StationsPage(active: _selectedIndex == 1),
        PayPage(initialStationId: widget.stationId),
        WalletPage(),
        ProfilePage(),
      ];

  final List<NavigationDestination> _destinations = const [
    NavigationDestination(icon: Icon(Icons.home_rounded), label: 'Home'),
    NavigationDestination(icon: Icon(Icons.map_outlined), label: 'Stations'),
    NavigationDestination(icon: Icon(Icons.payments_rounded), label: 'Pay'),
    NavigationDestination(
        icon: Icon(Icons.stars_rounded), label: 'Fuel Points'),
    NavigationDestination(icon: Icon(Icons.person_rounded), label: 'Profile'),
  ];

  void _selectTab(int index) {
    if (index == _selectedIndex) {
      return;
    }

    setState(() {
      _selectedIndex = index;
      ref.read(appTabMemoryProvider).index = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: FuelPayTheme.blackBackground,
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFF1F4EA),
                  FuelPayTheme.pageBackground,
                  FuelPayTheme.pageBackground,
                ],
                stops: [0.0, 0.62, 1.0],
              ),
            ),
          ),
          Positioned(
            top: -100,
            right: -70,
            child: _GlowOrb(color: FuelPayTheme.accent.withValues(alpha: 0.12)),
          ),
          Positioned(
            bottom: 120,
            left: -70,
            child: _GlowOrb(
                color: FuelPayTheme.accentSoft.withValues(alpha: 0.08),
                size: 200),
          ),
          SafeArea(
            // The station map extends beneath the floating navigation. Its own
            // controls and Mappls branding reserve space above that navigation.
            bottom: _selectedIndex != 1,
            child: IndexedStack(
              index: _selectedIndex,
              children: _pages,
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: _selectedIndex == 1
              ? const Color(0xFF191E24).withValues(alpha: 0.97)
              : FuelPayTheme.surface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
              color: _selectedIndex == 1
                  ? const Color(0xFF414A54)
                  : FuelPayTheme.borderLight,
              width: 0.7),
          boxShadow: [
            BoxShadow(
              color: FuelPayTheme.ink.withValues(alpha: 0.08),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: Colors.transparent,
            indicatorColor: _selectedIndex == 1
                ? Colors.white12
                : FuelPayTheme.accent.withValues(alpha: 0.12),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              return IconThemeData(
                color: _selectedIndex == 1
                    ? (states.contains(WidgetState.selected)
                        ? Colors.white
                        : Colors.white60)
                    : states.contains(WidgetState.selected)
                        ? FuelPayTheme.accent
                        : FuelPayTheme.textSecondary,
                size: 21,
              );
            }),
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              return TextStyle(
                color: _selectedIndex == 1
                    ? (states.contains(WidgetState.selected)
                        ? Colors.white
                        : Colors.white60)
                    : states.contains(WidgetState.selected)
                        ? FuelPayTheme.accent
                        : FuelPayTheme.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: _selectTab,
            destinations: _destinations,
            height: 74,
            elevation: 0,
            backgroundColor: Colors.transparent,
          ),
        ),
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final Color color;
  final double size;

  const _GlowOrb({required this.color, this.size = 220});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0.0)],
        ),
      ),
    );
  }
}
