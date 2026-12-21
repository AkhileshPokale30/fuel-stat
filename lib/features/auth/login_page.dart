import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import '../../core/widgets/fuel_stat_logo.dart';
import 'auth_providers.dart';
import 'auth_repository.dart';

class LoginPage extends ConsumerStatefulWidget {
  final String? authError;

  const LoginPage({super.key, this.authError});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  bool _isSigningIn = false;
  String? _errorMessage;

  Future<void> _signInWithGoogle() async {
    setState(() {
      _isSigningIn = true;
      _errorMessage = null;
    });

    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Google sign-in failed. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSigningIn = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authInitializationProvider);
    final isAuthReady = authState.valueOrNull == true;
    final visibleError = _errorMessage ?? widget.authError;

    return Scaffold(
      backgroundColor: FuelPayTheme.pageBackground,
      body: Stack(
        children: [
          const _LoginBackground(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BrandLockup(),
                            const SizedBox(height: 26),
                            _LoginPanel(
                              authState: authState,
                              isAuthReady: isAuthReady,
                              isSigningIn: _isSigningIn,
                              errorMessage: visibleError,
                              onGooglePressed: _signInWithGoogle,
                            ),
                            if (demoEntryEnabled) ...[
                              const SizedBox(height: 18),
                              OutlinedButton(
                                onPressed: _isSigningIn
                                    ? null
                                    : () => ref
                                        .read(demoSessionProvider.notifier)
                                        .state = true,
                                child: const Text('Continue as Demo User'),
                              ),
                              const Text(
                                  'DEBUG ONLY · Local demo, not real authentication.',
                                  textAlign: TextAlign.center),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginBackground extends StatelessWidget {
  const _LoginBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFEAF0E3),
            FuelPayTheme.pageBackground,
            FuelPayTheme.pageBackground,
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -120,
            right: -90,
            child: _GlowCircle(
              color: FuelPayTheme.accent.withValues(alpha: 0.16),
              size: 260,
            ),
          ),
          Positioned(
            bottom: -90,
            left: -80,
            child: _GlowCircle(
              color: FuelPayTheme.accentWarm.withValues(alpha: 0.09),
              size: 240,
            ),
          ),
        ],
      ),
    );
  }
}

class _GlowCircle extends StatelessWidget {
  final Color color;
  final double size;

  const _GlowCircle({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const FuelStatLogo(),
        const SizedBox(height: 8),
        Text(
          'Every refill. A little more rewarding.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _LoginPanel extends StatelessWidget {
  final AsyncValue<bool> authState;
  final bool isAuthReady;
  final bool isSigningIn;
  final String? errorMessage;
  final VoidCallback onGooglePressed;

  const _LoginPanel({
    required this.authState,
    required this.isAuthReady,
    required this.isSigningIn,
    required this.errorMessage,
    required this.onGooglePressed,
  });

  @override
  Widget build(BuildContext context) {
    final isInitializing = authState.isLoading;

    return AnimatedFuelPayCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sign in',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Sign in with Google to explore Fuel Points, monthly missions and your Fuel Passport.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          const _FeatureStrip(),
          const SizedBox(height: 20),
          if (!isAuthReady && !isInitializing) ...[
            _SetupNotice(
              title: authState.hasError
                  ? 'Supabase setup needs attention'
                  : 'Waiting for Supabase configuration',
              message: authState.hasError
                  ? 'The app is ready, but Supabase initialization failed. Check the Supabase build configuration and try again.'
                  : 'Build with your Supabase URL and publishable key, then restart the app.',
            ),
            const SizedBox(height: 16),
          ],
          if (errorMessage != null) ...[
            _InlineError(message: errorMessage!),
            const SizedBox(height: 16),
          ],
          FuelPayButton(
            label:
                isInitializing ? 'Preparing sign-in' : 'Continue with Google',
            onPressed: onGooglePressed,
            variant: FuelPayButtonVariant.primary,
            size: FuelPayButtonSize.large,
            icon: const _GoogleMark(),
            isLoading: isSigningIn || isInitializing,
            isEnabled: isAuthReady && !isSigningIn && !isInitializing,
          ),
          const SizedBox(height: 14),
          Text(
            'Sign in securely with Google. Your fuel account is stored in Supabase.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _FeatureStrip extends StatelessWidget {
  const _FeatureStrip();

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: const [
        _FeaturePill(label: 'Fuel rewards', icon: Icons.stars_rounded),
        _FeaturePill(
            label: 'Fuel Passport', icon: Icons.local_gas_station_rounded),
        _FeaturePill(
            label: 'Secure profile', icon: Icons.verified_user_rounded),
      ],
    );
  }
}

class _FeaturePill extends StatelessWidget {
  final String label;
  final IconData icon;

  const _FeaturePill({required this.label, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: FuelPayTheme.borderLight),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: FuelPayTheme.accent),
          const SizedBox(width: 7),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: FuelPayTheme.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _SetupNotice extends StatelessWidget {
  final String title;
  final String message;

  const _SetupNotice({required this.title, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: FuelPayTheme.warningOrange.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: FuelPayTheme.warningOrange.withValues(alpha: 0.32),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.key_rounded,
            color: FuelPayTheme.warningOrange,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: FuelPayTheme.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 4),
                Text(message, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  final String message;

  const _InlineError({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: FuelPayTheme.errorRed.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: FuelPayTheme.errorRed.withValues(alpha: 0.32),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: FuelPayTheme.errorRed,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: const Text(
        'G',
        style: TextStyle(
          color: Color(0xFF1F2937),
          fontSize: 15,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}
