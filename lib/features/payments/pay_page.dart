import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart';
import '../../backend/backend_providers.dart';
import '../../backend/domain/models.dart' as domain;
import '../../backend/domain/reward_policy.dart';
import '../../backend/presentation_adapter.dart';
import '../../backend/vehicle_editor.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/fuel_providers.dart';
import '../fuel/fuel_models.dart';
import '../fuel/fuel_widgets.dart';
import '../rewards/reward_models.dart';
import 'payment_controller.dart';
import 'payment_service.dart';
import 'phone_upi_payment_service.dart';
import 'razorpay_payment_service.dart';
import 'razorpay_receipts.dart';

final checkoutLauncherProvider = Provider<Future<bool> Function(Uri)>(
    (ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

class PayPage extends ConsumerStatefulWidget {
  const PayPage({super.key, this.initialStationId});
  final String? initialStationId;
  @override
  ConsumerState<PayPage> createState() => _PayPageState();
}

class _PayPageState extends ConsumerState<PayPage> with WidgetsBindingObserver {
  final _amount = TextEditingController(text: '1000');
  String? _stationId;
  PaymentMethod _method = PaymentMethod.upi;
  bool _membership = false;

  Widget _paymentTabs(bool locked) => Row(children: [
        Expanded(
            child: ChoiceChip(
                label: const Text('Fuel payment'),
                avatar: const Icon(Icons.local_gas_station_outlined, size: 18),
                selected: !_membership,
                onSelected: locked
                    ? null
                    : (_) => setState(() => _membership = false))),
        const SizedBox(width: 8),
        Expanded(
            child: ChoiceChip(
                label: const Text('Membership'),
                avatar: const Icon(Icons.workspace_premium_outlined, size: 18),
                selected: _membership,
                onSelected:
                    locked ? null : (_) => setState(() => _membership = true))),
      ]);
  @override
  void initState() {
    super.initState();
    _stationId = widget.initialStationId;
    if (ref.read(paymentServiceProvider) is CheckoutPaymentService) {
      _amount.text = '1';
    }
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        await ref.read(fuelPaymentProvider.notifier).restoreCheckout();
        _syncRazorpayAmount();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        ref.read(paymentServiceProvider) is! PhoneUpiPaymentService &&
        ref.read(fuelPaymentProvider).pendingCheckout) {
      ref.read(fuelPaymentProvider.notifier).checkCheckout();
    }
  }

  Future<void> _openCheckout(String url) async {
    try {
      if (await ref.read(checkoutLauncherProvider)(Uri.parse(url))) {
        return;
      }
    } catch (_) {/* Keep the saved checkout available for another attempt. */}
    if (mounted) {
      if (ref.read(paymentServiceProvider) is PhoneUpiPaymentService) {
        await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (context) => SafeArea(
                    child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('No UPI app could open this payment.'),
                    const SizedBox(height: 12),
                    QrImageView(
                        data: url, size: 240, backgroundColor: Colors.white),
                    const Text(
                        'Scan this QR from another device, or pay the UPI ID below in your UPI app.'),
                    SelectableText(
                        ref.read(fuelPaymentProvider).result?.upiId ?? ''),
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('CLOSE')),
                  ]),
                )));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Unable to open checkout. Please try again.')));
      }
    }
  }

  @override
  void didUpdateWidget(PayPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialStationId != widget.initialStationId) {
      _stationId = widget.initialStationId;
    }
  }

  Future<void> _pay(
      {Vehicle? vehicle,
      FuelStation? station,
      required int? amountPaise,
      required PaymentMethod method}) async {
    final current = ref.read(fuelPaymentProvider);
    if (current.pendingCheckout &&
        ref.read(paymentServiceProvider) is RazorpayPaymentService) {
      await ref.read(fuelPaymentProvider.notifier).resumeRazorpayCheckout();
      _syncRazorpayAmount();
      return;
    }
    if (current.pendingCheckout && current.result?.checkoutUrl != null) {
      await _openCheckout(current.result!.checkoutUrl!);
      return;
    }
    if (amountPaise == null) return;
    FocusScope.of(context).unfocus();
    await ref.read(fuelPaymentProvider.notifier).pay(
        vehicle: vehicle,
        station: station,
        amountPaise: amountPaise,
        method: method);
    if (!mounted) return;
    _syncRazorpayAmount();
    final payment = ref.read(fuelPaymentProvider);
    if (payment.pendingCheckout && payment.result?.checkoutUrl != null) {
      await _openCheckout(payment.result!.checkoutUrl!);
    } else if (payment.message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(payment.message!)));
    }
  }

  void _syncRazorpayAmount() {
    if (!mounted ||
        ref.read(paymentServiceProvider) is! RazorpayPaymentService) {
      return;
    }
    final request = ref.read(fuelPaymentProvider).request;
    if (request != null) {
      setState(() => _amount.text = (request.amountPaise / 100)
          .toStringAsFixed(request.amountPaise % 100 == 0 ? 0 : 2));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    super.dispose();
  }

  int? get _paise {
    try {
      final amount = FuelUnits.paiseFromRupees(_amount.text);
      if (ref.read(paymentServiceProvider) is CheckoutPaymentService) {
        return amount >= 100 && amount <= 10000 ? amount : null;
      }
      return amount >= 10000 && amount <= 1000000 ? amount : null;
    } catch (_) {
      return null;
    }
  }

  Widget _line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700))
      ]));
  @override
  Widget build(BuildContext context) {
    final vehicle = ref.watch(currentVehicleProvider);
    final payment = ref.watch(fuelPaymentProvider);
    final service = ref.watch(paymentServiceProvider);
    final demo = ref.watch(backendModeProvider) == BackendMode.demo;
    final testCheckout = service is CheckoutPaymentService;
    final phoneCheckout = service is PhoneUpiPaymentService;
    final razorpayCheckout = service is RazorpayPaymentService;
    final standalone =
        service is CheckoutPaymentService && !service.requiresFuelContext;
    final locked = payment.locked;
    final stations =
        ref.watch(displayStationsProvider).where((s) => s.isPartner).toList();
    final station = stations.where((s) => s.id == _stationId).firstOrNull ??
        stations.firstOrNull;
    final tier = ref.watch(fuelProvider).account.currentTier;
    final amount = _paise;
    final price = vehicle != null && station != null
        ? (station.priceFor(vehicle.fuelType) * 100).round()
        : 0;
    final ml = amount != null && price > 0
        ? FuelUnits.quantityForAmount(amount, price)
        : 0;
    final points = amount == null
        ? 0
        : RewardPolicy.estimatedPoints(amount,
            tier: domain.RewardTier.values.byName(tier.name));
    final vehicleLoading = !demo && ref.watch(vehiclesProvider).isLoading;
    final vehicleError = !demo && ref.watch(vehiclesProvider).hasError;
    final paidRetry = payment.status == PaymentStatus.failed &&
        payment.result?.succeeded == true;
    if (_membership) {
      return FuelPage(title: 'Pay', children: [
        _paymentTabs(locked || paidRetry),
        Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
              color: FuelPayTheme.ink, borderRadius: BorderRadius.circular(28)),
          child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.workspace_premium_outlined,
                    size: 58, color: FuelPayTheme.amber),
                SizedBox(height: 28),
                Text('A little extra.\nEvery journey.',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        height: 1.1,
                        fontWeight: FontWeight.w800)),
                SizedBox(height: 18),
                Text('FUEL STAT MEMBERSHIP',
                    style: TextStyle(
                        color: FuelPayTheme.amber,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.8)),
              ]),
        ),
        const FuelSectionTitle('Membership is coming soon',
            subtitle:
                'Planned price: ₹1. Validity, benefits and renewal details are being finalised.'),
        const PremiumCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.stars_outlined, color: FuelPayTheme.accent),
          SizedBox(width: 12),
          Expanded(
              child: Text('Your Fuel Tier is earned through monthly stamps. '
                  'Those automatic upgrades continue without a membership payment.')),
        ])),
      ]);
    }
    return FuelPage(title: 'Pay', children: [
      _paymentTabs(locked || paidRetry),
      if (razorpayCheckout)
        Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF082C3C), Color(0xFF0C5A4A)]),
                borderRadius: BorderRadius.circular(28)),
            child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.shield_outlined, color: Colors.white),
                    SizedBox(width: 10),
                    Expanded(
                        child: Text('FUEL STAT PAY',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2))),
                    Text('TEST MODE',
                        style: TextStyle(
                            color: Color(0xFFF2D36B),
                            fontSize: 11,
                            fontWeight: FontWeight.w800))
                  ]),
                  SizedBox(height: 24),
                  Text('A smoother way\nto refuel.',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          height: 1.1,
                          fontWeight: FontWeight.w800)),
                  SizedBox(height: 12),
                  Text('Secure checkout powered by Razorpay',
                      style: TextStyle(color: Colors.white70)),
                ])),
      if (!testCheckout)
        const Text(
            '01  CHOOSE STATION     /     02  ENTER AMOUNT     /     03  PAY',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: FuelPayTheme.accent,
                letterSpacing: 0.6)),
      FuelSectionTitle(
          razorpayCheckout
              ? 'Try your first checkout'
              : testCheckout
                  ? 'UPI TEST PAYMENT'
                  : 'FUEL PAYMENT',
          subtitle: testCheckout
              ? razorpayCheckout
                  ? 'Choose ₹1–₹100 to test the payment experience.'
                  : phoneCheckout
                      ? 'Pay directly using a UPI app on this phone.'
                      : 'YouPI checkout to the configured test account.'
              : 'Verified fuel. Fuel Points. A stamp closer.'),
      if (testCheckout)
        PremiumCard(
            child: Text(razorpayCheckout
                ? 'Test Mode simulates payments. No real money is charged, and no fuel, points, stamps or membership are issued.'
                : 'This test transfers real money to a personal account. It does not pay a fuel station or earn fuel, points or stamps. Confirm the payee in your UPI app before paying.')),
      if (payment.status != PaymentStatus.ready)
        PremiumCard(
            gradient: FuelPayTheme.premiumGradient,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(
                  payment.status == PaymentStatus.verified
                      ? Icons.verified_rounded
                      : payment.status == PaymentStatus.failed ||
                              payment.status == PaymentStatus.rejected
                          ? Icons.error_outline_rounded
                          : Icons.payments_rounded,
                  size: 36,
                  color: FuelPayTheme.accentWarm),
              const SizedBox(height: 12),
              Text(
                  switch (payment.status) {
                    PaymentStatus.ready => 'Ready',
                    PaymentStatus.processing => 'Processing payment…',
                    PaymentStatus.awaitingPayment => phoneCheckout
                        ? 'Confirm in your UPI app'
                        : razorpayCheckout
                            ? 'Checkout saved'
                            : 'Complete UPI checkout',
                    PaymentStatus.testPaymentSucceeded =>
                      'Test payment confirmed',
                    PaymentStatus.paymentSucceeded => 'Payment successful',
                    PaymentStatus.verifyingFuelTransaction =>
                      'Payment successful\nVerifying fuel transaction…',
                    PaymentStatus.verified => 'REFILL VERIFIED',
                    PaymentStatus.failed => paidRetry
                        ? 'Payment successful · fuel submission pending'
                        : 'Payment could not be completed',
                    PaymentStatus.rejected => 'Fuel verification rejected',
                  },
                  style: Theme.of(context).textTheme.titleLarge),
              if (payment.busy)
                const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: LinearProgressIndicator()),
              if (payment.message != null) Text(payment.message!),
              if (payment.result?.testOnly == true) ...[
                const SizedBox(height: 12),
                Text(
                    'Test amount: ${rupees((payment.request?.amountPaise ?? 0) / 100)}'),
                if (payment.result?.payeeName != null)
                  Text('Payee: ${payment.result!.payeeName}'),
                if (payment.result?.upiId != null)
                  SelectableText('UPI: ${payment.result!.upiId}'),
                if (payment.pendingCheckout) ...[
                  if (payment.result?.checkoutUrl != null)
                    TextButton.icon(
                        onPressed: payment.busy
                            ? null
                            : () => _openCheckout(payment.result!.checkoutUrl!),
                        icon: const Icon(Icons.open_in_new),
                        label: Text(phoneCheckout
                            ? 'OPEN UPI APP'
                            : 'OPEN UPI CHECKOUT')),
                  if (!phoneCheckout)
                    TextButton(
                        onPressed: payment.busy
                            ? null
                            : () => ref
                                .read(fuelPaymentProvider.notifier)
                                .checkCheckout(),
                        child: const Text('CHECK PAYMENT STATUS')),
                  if (phoneCheckout) ...[
                    QrImageView(
                        data: payment.result!.checkoutUrl!,
                        size: 220,
                        backgroundColor: Colors.white),
                    TextButton.icon(
                        icon: const Icon(Icons.copy),
                        onPressed: () async {
                          await Clipboard.setData(
                              ClipboardData(text: payment.result!.upiId!));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('UPI ID copied')));
                        },
                        label: const Text('COPY UPI ID')),
                    const Text(
                        'This test has no automatic bank confirmation. Check the result in your UPI app or bank before closing it.'),
                    TextButton(
                        onPressed: payment.busy
                            ? null
                            : () => ref
                                .read(fuelPaymentProvider.notifier)
                                .closePhoneTest(),
                        child:
                            const Text('CLOSE TEST (NO PAYMENT CONFIRMATION)')),
                  ],
                ],
              ],
              if (payment.status == PaymentStatus.verified) ...[
                const SizedBox(height: 12),
                Text(
                    '${rupees((payment.request?.amountPaise ?? 0) / 100)} · ${(payment.quantityMl / 1000).toStringAsFixed(2)} L added'),
                Text('+${payment.points} Fuel Points',
                    style: const TextStyle(
                        color: FuelPayTheme.accentWarm, fontSize: 22)),
                const Text('Tank Meter updated\nMission progress updated'),
                if (ref.watch(fuelProvider).stampAwarded)
                  const Text('Monthly mission complete · Fuel Stamp Unlocked'),
              ],
              if (payment.result?.providerReference != null)
                Text('Reference: ${payment.result!.providerReference}'),
              if (paidRetry)
                TextButton(
                    onPressed: () => ref
                        .read(fuelPaymentProvider.notifier)
                        .retrySubmission(),
                    child: const Text('RETRY FUEL SUBMISSION')),
              if (!locked && !paidRetry)
                TextButton(
                    onPressed: () =>
                        ref.read(fuelPaymentProvider.notifier).reset(),
                    child: const Text('NEW PAYMENT')),
            ])),
      if (vehicleLoading && !standalone)
        const Text('Loading current vehicle…')
      else if (vehicleError && !standalone)
        TextButton(
            onPressed: () => ref.invalidate(vehiclesProvider),
            child: const Text('Unable to load vehicle. Retry'))
      else if (vehicle == null && !standalone)
        const PremiumCard(child: CurrentVehicleCard())
      else ...[
        if (!standalone) ...[
          PremiumCard(
              child: CurrentVehicleCard(
                  compact: true, editable: !locked && !paidRetry)),
          PremiumCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                const FuelSectionTitle('Station'),
                if (stations.isEmpty)
                  const Text('No partner stations available.')
                else
                  DropdownButtonFormField<String>(
                      key: ValueKey(station?.id),
                      initialValue: station?.id,
                      isExpanded: true,
                      items: stations
                          .map((s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(s.name,
                                  overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: locked || paidRetry
                          ? null
                          : (id) => setState(() => _stationId = id)),
                _line('Fuel', vehicle!.fuelType.label),
                _line('Price', '${rupees(price / 100)}/L'),
              ])),
        ],
        PremiumCard(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FuelSectionTitle('Amount'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final preset
                in testCheckout ? [1, 10, 100] : [500, 1000, 1500])
              ChoiceChip(
                  label: Text(rupees(preset)),
                  selected: _amount.text == '$preset',
                  onSelected: locked || paidRetry
                      ? null
                      : (_) => setState(() => _amount.text = '$preset'))
          ]),
          const SizedBox(height: 12),
          TextField(
              key: const Key('payment-amount'),
              controller: _amount,
              style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: FuelPayTheme.textPrimary,
                  letterSpacing: -1),
              enabled: !locked && !paidRetry,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: 'Custom amount',
                  prefixText: '₹ ',
                  errorText: amount == null
                      ? testCheckout
                          ? 'Enter ₹1–₹100 (up to 2 decimals)'
                          : 'Enter ₹100–₹10,000 (up to 2 decimals)'
                      : null),
              onChanged: (_) => setState(() {})),
          if (!testCheckout) ...[
            const Divider(height: 28),
            _line('Estimated fuel', '${(ml / 1000).toStringAsFixed(2)} L'),
            _line('Base Fuel Points',
                '${amount == null ? 0 : amount ~/ RewardPolicy.paisePerPoint}'),
            _line(
                '${tier.label} multiplier',
                RewardPolicy.multiplierLabel(
                    domain.RewardTier.values.byName(tier.name))),
            _line('Estimated Fuel Points', '$points'),
            const SizedBox(height: 10),
            const Text(
                'Estimates only. Points and mission progress are confirmed after fuel verification.',
                style:
                    TextStyle(fontSize: 12, color: FuelPayTheme.textSecondary)),
          ],
        ])),
        PremiumCard(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FuelSectionTitle('Payment Method'),
          const SizedBox(height: 12),
          if (razorpayCheckout)
            const Text(
                'Choose UPI, card or netbanking inside Razorpay checkout.')
          else
            Wrap(spacing: 8, children: [
              for (final method in testCheckout && !razorpayCheckout
                  ? [PaymentMethod.upi]
                  : PaymentMethod.values)
                ChoiceChip(
                    label: Text(switch (method) {
                      PaymentMethod.upi => 'UPI',
                      PaymentMethod.card => 'Card',
                      PaymentMethod.other => 'Other'
                    }),
                    selected: method == _method,
                    onSelected: locked || paidRetry
                        ? null
                        : (_) => setState(() => _method = method))
            ]),
        ])),
        if (!service.available)
          const Text(
              'Production payments are coming soon. No payment will be taken.'),
        if (standalone && !phoneCheckout && !razorpayCheckout)
          const Text(
              'Local test: keep the gateway running on your PC and connect this phone by USB with ports 7100 and 7000 forwarded.'),
        if (!standalone && stations.isEmpty)
          const Text('Choose an available partner station to enable payment.'),
        FuelPayButton(
            label: payment.pendingCheckout
                ? razorpayCheckout
                    ? 'CONTINUE CHECKOUT'
                    : phoneCheckout
                        ? 'OPEN UPI APP'
                        : 'CONTINUE UPI CHECKOUT'
                : amount == null
                    ? 'ENTER AMOUNT'
                    : '${testCheckout ? 'TEST PAY' : 'PAY'} ${rupees(amount / 100)}',
            icon: const Icon(Icons.payments_rounded),
            isLoading: payment.busy,
            isEnabled: service.available &&
                !payment.busy &&
                !paidRetry &&
                (payment.pendingCheckout
                    ? razorpayCheckout || payment.result?.checkoutUrl != null
                    : amount != null &&
                        (standalone || station != null && price > 0)),
            onPressed: () => _pay(
                vehicle: vehicle,
                station: standalone ? null : station,
                amountPaise: amount,
                method: razorpayCheckout
                    ? PaymentMethod.other
                    : testCheckout
                        ? PaymentMethod.upi
                        : _method)),
      ],
      if (razorpayCheckout) const RazorpayReceipts(),
      if (demo)
        const Text('Demo payment and verification only · no money is taken.',
            textAlign: TextAlign.center),
    ]);
  }
}
