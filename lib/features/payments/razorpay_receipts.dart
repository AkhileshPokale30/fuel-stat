import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/fuel_widgets.dart';
import 'payment_controller.dart';
import 'razorpay_payment_service.dart';

final razorpayReceiptsProvider =
    FutureProvider.autoDispose<List<RazorpayTestReceipt>>((ref) {
  final service = ref.watch(paymentServiceProvider);
  ref.watch(fuelPaymentProvider
      .select((state) => (state.status, state.result?.paymentId)));
  return service is RazorpayPaymentService
      ? service.history()
      : Future.value(const []);
});

class RazorpayReceipts extends ConsumerWidget {
  const RazorpayReceipts({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => PremiumCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
              child: Text('Recent test payments',
                  style: TextStyle(fontWeight: FontWeight.w800))),
          IconButton(
              tooltip: 'Refresh receipts',
              onPressed: () => ref.invalidate(razorpayReceiptsProvider),
              icon: const Icon(Icons.refresh))
        ]),
        ref.watch(razorpayReceiptsProvider).when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) =>
                  const Text('Could not load receipts. Tap refresh to retry.'),
              data: (rows) => rows.isEmpty
                  ? const Text('Your Razorpay test receipts will appear here.')
                  : Column(children: [
                      for (final receipt in rows.take(5))
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Expanded(
                                        child: Text(
                                            rupees(receipt.amountPaise / 100),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800))),
                                    Text(switch (receipt.status) {
                                      'captured' => 'Test verified',
                                      'cancelled' => 'Closed',
                                      'refunded' => 'Refund recorded',
                                      'authorized' => 'Awaiting capture',
                                      _ => 'Pending'
                                    })
                                  ]),
                                  Text(
                                      receipt.createdAt
                                          .toLocal()
                                          .toString()
                                          .substring(0, 16),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                  if (receipt.providerPaymentId != null)
                                    SelectableText(receipt.providerPaymentId!,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                ]))
                    ]),
            ),
      ]));
}
