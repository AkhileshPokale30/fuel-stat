import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/auth_gate.dart';
import '../../features/auth/auth_providers.dart';
import '../../features/auth/login_page.dart';
import '../../features/fuel/fuel_providers.dart';
import '../../features/navigation/app_shell.dart';
import '../../features/rewards/fuel_passport.dart';
import '../../features/stations/station_detail_page.dart';
import '../../features/stations/stations_page.dart';

/// Refresh the existing router on auth events without discarding its route stack.
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authStateProvider, (previous, next) {
    if (previous?.valueOrNull != null &&
        !next.isLoading &&
        next.valueOrNull == null) {
      // Auth loss may remove the Profile route before signOut's Future returns.
      // Reset here as well so demo business data cannot outlive that session.
      ref.read(fuelProvider.notifier).reset();
    }
    refresh.value++;
  });
  ref.listen(demoSessionProvider, (_, next) => refresh.value++);
  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      final demo = demoEntryEnabled && ref.read(demoSessionProvider);
      final signedIn = demo || auth.valueOrNull != null;
      final login = state.matchedLocation == '/login';
      if (signedIn) return login ? '/' : null;
      if (auth.isLoading) return null; // AuthGate blocks protected content.
      return login ? null : '/login';
    },
    errorBuilder: (context, state) => Scaffold(
        body: Center(
            child: TextButton(
                onPressed: () => context.go('/'),
                child: const Text('Page not found · Return Home')))),
    routes: [
      GoRoute(
          path: '/',
          name: RouteNames.home,
          builder: (context, state) => const AuthGate(child: AppShellPage())),
      GoRoute(
          path: '/stations',
          builder: (context, state) =>
              const AuthGate(child: AppShellPage(initialIndex: 1))),
      GoRoute(
          path: '/station-map',
          builder: (context, state) =>
              const AuthGate(child: StationsPage(fullscreen: true))),
      GoRoute(
          path: '/rewards',
          builder: (context, state) =>
              const AuthGate(child: AppShellPage(initialIndex: 3))),
      GoRoute(
          path: '/pay',
          builder: (context, state) => AuthGate(
              child: AppShellPage(
                  initialIndex: 2,
                  stationId: state.uri.queryParameters['station']))),
      GoRoute(
          path: '/login',
          name: RouteNames.login,
          builder: (context, state) => const LoginPage()),
      GoRoute(
          path: '/passport',
          name: RouteNames.passport,
          builder: (context, state) =>
              const AuthGate(child: FuelPassportPage())),
      GoRoute(
          path: '/station/:stationId',
          name: RouteNames.stationDetails,
          pageBuilder: (context, state) => CustomTransitionPage<void>(
                key: state.pageKey,
                child: AuthGate(
                    child: StationDetailPage(
                        stationId: state.pathParameters['stationId'] ?? '')),
                transitionsBuilder:
                    (context, animation, secondaryAnimation, child) =>
                        FadeTransition(
                            opacity: CurvedAnimation(
                                parent: animation, curve: Curves.easeOut),
                            child: child),
              )),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

abstract class RouteNames {
  static const home = 'home';
  static const login = 'login';
  static const stationDetails = 'station-details';
  static const passport = 'passport';
}
