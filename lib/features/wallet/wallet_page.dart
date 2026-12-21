import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/fuel_providers.dart';
import '../fuel/fuel_widgets.dart';
import '../rewards/reward_models.dart';
import '../../backend/backend_providers.dart';
import '../../backend/presentation_adapter.dart';
import '../../backend/repositories/redemption_support.dart';
import '../auth/auth_providers.dart';
import '../rewards/upgrade_tier.dart';
import '../../backend/domain/models.dart' as domain;
import '../rewards/member_card.dart';
import '../rewards/fuel_passport.dart';

class WalletPage extends ConsumerStatefulWidget {
  const WalletPage({super.key});
  @override
  ConsumerState<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends ConsumerState<WalletPage> {
  int _tab = 1;
  bool _busy = false;
  bool _submitting = false;
  Future<void> _redeem(BuildContext context, FuelReward reward) async {
    if (_busy) return;
    setState(() => _busy = true);
    final originalMode = ref.read(backendModeProvider);
    final demo = originalMode == BackendMode.demo;
    final originalUid = ref.read(authStateProvider).valueOrNull?.uid;
    try {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text('Unlock ${reward.title}?'),
                content: Text(
                    'Use ${reward.pointsCost} Fuel Points?\n\n${demo ? 'Demo redemption only. No real voucher, payment or cashback will be issued.' : 'The server will confirm the current price and balance. Points will be reserved; reward fulfilment is pending. No voucher or cash is issued yet.'}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('CANCEL')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('CONFIRM REDEMPTION'))
                ],
              ));
      if (confirmed != true || !context.mounted) return;
      if (ref.read(backendModeProvider) != originalMode) {
        return;
      }
      if (!demo &&
          ref.read(authStateProvider).valueOrNull?.uid != originalUid) {
        throw StateError('Session changed');
      }
      if (demo) {
        ref.read(fuelProvider.notifier).redeem(reward.id);
        await showFuelSuccess(context,
            title: '${reward.title} unlocked',
            message:
                '${reward.pointsCost} demo points used.\nYour reward is saved below.\n\nDemo only · no cash value.');
      } else {
        setState(() => _submitting = true);
        final requests = ref.read(redemptionRequestIdsProvider);
        final requestId =
            requests.putIfAbsent(reward.id, newRedemptionRequestId);
        await ref
            .read(redemptionServiceProvider)
            .redeem(rewardId: reward.id, requestId: requestId);
        requests.remove(reward
            .id); // Only a confirmed server response completes the intent.
        if (!context.mounted) return;
        setState(() => _submitting = false);
        await showFuelSuccess(context,
            title: 'Redemption request submitted',
            message:
                'Your points were reserved by the server.\nFulfilment is pending. No voucher or cash has been issued.');
        // Backend account/history streams supply the new balance. No local debit.
      }
    } on RedemptionFailure catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(demo
                ? error.message
                : 'Your session changed. Sign in again.')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Unable to confirm the request. Check history or retry the same request.')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(fuelProvider);
    final demo = ref.watch(backendModeProvider) == BackendMode.demo;
    final rewards = ref.watch(displayRewardsProvider);
    final redemptions = demo ? null : ref.watch(redemptionsProvider);
    final requestIds = demo
        ? const <String, String>{}
        : ref.watch(redemptionRequestIdsProvider);
    final ledger =
        demo ? AsyncData(data.ledger) : ref.watch(rewardLedgerProvider);
    return FuelPage(title: 'Rewards', children: [
      const FuelSectionTitle('Make the everyday rewarding.',
          subtitle: 'Your points. Your next good thing.'),
      FuelMemberCard(account: data.account),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (index, label)
              in ['Offers', 'Catalogue', 'Stamps', 'Activity'].indexed)
            Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                    label: Text(label),
                    selected: _tab == index,
                    onSelected: (_) => setState(() => _tab = index))),
        ]),
      ),
      if (_tab == 0) ...[
        const RewardArtwork(title: 'Partner rewards'),
        const FuelSectionTitle('More good stops, coming soon.',
            subtitle:
                'Partner offers will appear here when they are available.'),
        OutlinedButton(
            onPressed: () => setState(() => _tab = 1),
            child: const Text('Explore the catalogue')),
      ],
      if (_tab == 2) ...[
        UpgradeTierCard(account: data.account),
        MonthlyMissionCard(data: data),
        FuelPassportCard(data: data),
      ],
      if (_tab == 3) ...[
        const FuelSectionTitle('Recent Activity'),
        ledger.when(
            loading: () => const Text('Loading points history\u2026'),
            error: (_, __) => TextButton(
                onPressed: () => ref.invalidate(rewardLedgerProvider),
                child: const Text('Unable to load points history. Retry')),
            data: (entries) => entries.isEmpty
                ? const Text('No points activity yet.')
                : Column(children: [
                    for (final entry in entries)
                      PremiumCard(
                          child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.stars_rounded),
                              title: Text(entry.reason),
                              subtitle: Text(switch (entry.type) {
                                domain.LedgerEntryType.fuelEarn =>
                                  'Fuel refill',
                                domain.LedgerEntryType.rewardRedeem =>
                                  'Reward redemption',
                                domain.LedgerEntryType.missionBonus =>
                                  'Mission bonus',
                                domain.LedgerEntryType.bonus => 'Bonus',
                                domain.LedgerEntryType.referral => 'Referral',
                                domain.LedgerEntryType.reversal => 'Reversal',
                                _ => 'Adjustment'
                              }),
                              trailing: Text(
                                  '${entry.points >= 0 ? '+' : ''}${entry.points}')))
                  ])),
        const FuelSectionTitle('Fuel transaction history'),
        ...data.transactions.map(FuelTransactionCard.new),
      ],
      if (_tab == 1) ...[
        const FuelSectionTitle('Available rewards',
            subtitle: 'Make every refill go a little further.'),
        if (!demo)
          const Text(
              'Redemption requests reserve points securely. Reward fulfilment is pending; no cash or voucher is issued yet.'),
        if (rewards.isEmpty) const Text('No active rewards are available yet.'),
        for (final reward in rewards)
          PremiumCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                RewardArtwork(title: reward.title),
                const SizedBox(height: 18),
                Text(reward.title,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 6),
                Text('${groupedNumber(reward.pointsCost)} points'),
                const SizedBox(height: 14),
                FuelPayButton(
                    label: demo &&
                            data.redeemedRewards.any((r) => r.id == reward.id)
                        ? 'UNLOCKED'
                        : requestIds.containsKey(reward.id)
                            ? 'RETRY REQUEST'
                            : data.pointsBalance < reward.pointsCost
                                ? 'NOT ENOUGH POINTS'
                                : 'REDEEM',
                    isEnabled: !_busy &&
                        (data.pointsBalance >= reward.pointsCost ||
                            requestIds.containsKey(reward.id)) &&
                        (!demo ||
                            !data.redeemedRewards
                                .any((r) => r.id == reward.id)),
                    isLoading: _submitting,
                    onPressed: () => _redeem(context, reward)),
              ])),
        if (demo && data.redeemedRewards.isNotEmpty) ...[
          const FuelSectionTitle('Your unlocked demo rewards'),
          for (final reward in data.redeemedRewards)
            PremiumCard(
                child: Text('✓ ${reward.title}\nDemo only · no cash value')),
        ],
        if (redemptions != null) ...[
          const FuelSectionTitle('Your redemption requests'),
          redemptions.when(
            loading: () => const Text('Loading requests…'),
            error: (_, __) => TextButton(
                onPressed: () => ref.invalidate(redemptionsProvider),
                child: const Text('Unable to load requests. Retry')),
            data: (requests) => requests.isEmpty
                ? const Text('No redemption requests yet.')
                : Column(children: [
                    for (final request in requests)
                      PremiumCard(
                          child: Text(
                              '${rewards.where((r) => r.id == request.rewardId).firstOrNull?.title ?? 'Reward request'}\n${request.pointsSpent} points · ${request.status.name}\nReference: ${request.id}')),
                  ]),
          ),
        ],
      ],
    ]);
  }
}
