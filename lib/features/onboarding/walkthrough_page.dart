import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme_extended.dart';
import '../../core/widgets/fuel_stat_logo.dart';
import '../auth/auth_providers.dart';

class WalkthroughPage extends ConsumerStatefulWidget {
  const WalkthroughPage({super.key, required this.userId, required this.child});
  final String userId;
  final Widget child;

  @override
  ConsumerState<WalkthroughPage> createState() => _WalkthroughPageState();
}

class _WalkthroughPageState extends ConsumerState<WalkthroughPage> {
  static const _steps = [
    (
      title: 'Welcome to Fuel Stat',
      body: 'Your refills, rewards and Fuel Passport, together in one place.',
      detail:
          'Start by adding your vehicle in Profile. Then explore stations and pay for fuel from the Pay tab.',
      icon: Icons.local_gas_station_rounded,
    ),
    (
      title: 'Log your refills',
      body: 'Choose your vehicle and station, then enter your fuel details.',
      detail:
          'Submitted refills stay pending until trusted verification. Logging a refill alone does not award points.',
      icon: Icons.receipt_long_rounded,
    ),
    (
      title: 'Earn Fuel Points',
      body:
          'Eligible verified refills earn points you can track in Fuel Points.',
      detail:
          'Browse available rewards and use your points to request a redemption. Your balance only changes when the backend confirms it.',
      icon: Icons.stars_rounded,
    ),
    (
      title: 'Build your Fuel Passport',
      body: 'Track your monthly missions, stamps and membership tier.',
      detail:
          'A monthly stamp needs two verified partner payments, \u20b93,000 verified spend and 30 litres. Check Fuel Passport to follow your progress.',
      icon: Icons.auto_awesome_rounded,
    ),
  ];

  int _step = 0;
  bool _saving = false, _finished = false;
  String? _error;

  Future<void> _finish() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .completeWalkthrough(userId: widget.userId);
      if (!mounted ||
          ref.read(authStateProvider).valueOrNull?.uid != widget.userId) {
        return;
      }
      setState(() => _finished = true);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not save your progress. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) return widget.child;
    final step = _steps[_step];
    final last = _step == _steps.length - 1;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: FuelPayTheme.pageBackground,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const FuelStatLogo(markOnly: true, width: 32, height: 36),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text('Fuel Stat',
                            style: theme.textTheme.titleLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis)),
                    TextButton(
                        onPressed: _saving ? null : _finish,
                        child: const Text('Skip')),
                  ]),
                  const SizedBox(height: 48),
                  Container(
                    height: 144,
                    decoration: BoxDecoration(
                      gradient: FuelPayTheme.darkGradient,
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(color: FuelPayTheme.borderLight),
                    ),
                    child: Icon(step.icon,
                        size: 68, color: FuelPayTheme.accentSoft),
                  ),
                  const SizedBox(height: 32),
                  Text('Step ${_step + 1} of ${_steps.length}',
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: FuelPayTheme.accentSoft)),
                  const SizedBox(height: 12),
                  Text(step.title, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 16),
                  Text(step.body, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 16),
                  Text(step.detail,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(color: FuelPayTheme.textSecondary)),
                  const SizedBox(height: 32),
                  LinearProgressIndicator(
                      value: (_step + 1) / _steps.length,
                      semanticsLabel: 'Walkthrough progress',
                      semanticsValue:
                          '${((_step + 1) / _steps.length * 100).round()}'),
                  const SizedBox(height: 24),
                  if (_error != null) ...[
                    Semantics(
                        liveRegion: true,
                        child: Text(_error!,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: FuelPayTheme.errorRed))),
                    const SizedBox(height: 16),
                  ],
                  FilledButton(
                    onPressed: _saving
                        ? null
                        : last
                            ? _finish
                            : () => setState(() => _step++),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(last ? 'Get started' : 'Next'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_step > 0)
                    TextButton(
                        onPressed:
                            _saving ? null : () => setState(() => _step--),
                        child: const Text('Back')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
