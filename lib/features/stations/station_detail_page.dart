import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../backend/presentation_adapter.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/fuel_widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../fuel/fuel_models.dart';
import 'station_map.dart';
import 'city_fuel_reference.dart';
import 'station_brand.dart' show StationCompanyLogo;
import 'station_navigation.dart';
import 'official_price_sources.dart';

class StationDetailPage extends ConsumerWidget {
  const StationDetailPage({super.key, required this.stationId});
  final String stationId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matches = [
      ...ref.watch(pricedStationDirectoryProvider),
      ...ref.watch(displayStationsProvider),
    ].where((s) => s.id == stationId);
    if (matches.isEmpty) {
      return const FuelPage(title: 'Petrol pump', children: [
        Text(
            'This petrol pump could not be found. Please go back and choose another.')
      ]);
    }
    final station = matches.first;
    final demo = station.source == StationSource.demo;
    final discovered = station.source == StationSource.mappls;
    return FuelPage(title: 'Petrol pump details', children: [
      PremiumCard(
          gradient: FuelPayTheme.premiumGradient,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            StationCompanyLogo(station: station, size: 72),
            const SizedBox(height: 20),
            Text(station.name,
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 10),
            Text(demo
                ? '${station.area}\n${station.distanceKm} km away · ★ ${station.rating}'
                : station.area),
            const SizedBox(height: 16),
            Text(
                station.isPartner
                    ? (demo ? 'PARTNER · DEMO' : 'PARTNER CATALOGUE')
                    : 'STANDARD PETROL PUMP',
                style: const TextStyle(
                    color: FuelPayTheme.accentWarm,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                demo
                    ? 'Open · simulated availability'
                    : 'Active listing · availability not live',
                style: TextStyle(color: FuelPayTheme.successGreen)),
          ])),
      FuelStatGrid(children: [
        FuelStat(
            label: 'Petrol / litre',
            value: stationPriceValue(station, FuelType.petrol)),
        FuelStat(
            label: 'Diesel / litre',
            value: stationPriceValue(station, FuelType.diesel))
      ]),
      for (final type in FuelType.values)
        if (stationUsesCityReference(station, type))
          Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                  '${type.label}: ${cityReferenceDescription(station.referenceFor(type)!)}')),
      for (final type in FuelType.values)
        if (stationUsesCityReference(station, type))
          TextButton.icon(
              onPressed: () async {
                var opened = false;
                try {
                  opened = await launchUrl(
                      Uri.parse(station.referenceFor(type)!.sourceUrl),
                      mode: LaunchMode.externalApplication);
                } catch (_) {}
                if (!opened && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Could not open the price source.')));
                }
              },
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text('${type.label} price source')),
      if (discovered)
        PremiumCard(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Pump details from Mappls'),
          Text(station.isPartner
              ? 'Partner catalogue prices. Confirm the price at the pump.'
              : 'Fuel prices have not been supplied for this pump.'),
          if (station.openingHours?.isNotEmpty == true)
            Text('Hours: ${station.openingHours}'),
        ])),
      if (!discovered || station.isPartner)
        PremiumCard(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FuelSectionTitle('Available rewards'),
          const SizedBox(height: 12),
          const Text('₹10 fuel spend = 1 Fuel Point'),
          const SizedBox(height: 10),
          Text(!demo
              ? 'Verified refills may earn points. Two verified partner payments, \u20b93,000 spend and 30 L total are required for the monthly mission.'
              : station.isPartner
                  ? 'Partner refills also fill your Tank Meter and count toward the October stamp.'
                  : 'Choose a partner station to pay for fuel and earn points.'),
          const SizedBox(height: 12),
          Text(demo
              ? 'Complete the October mission to unlock its Fuel Stamp'
              : 'Monthly stamp and reward totals are awarded by the backend only.'),
        ])),
      OfficialPriceButton(station: station),
      StationNavigateButton(station: station),
      FuelPayButton(
          label: 'PAY FOR FUEL',
          icon: const Icon(Icons.local_gas_station_rounded),
          isEnabled: station.isPartner,
          onPressed: () => context.go(
              Uri(path: '/pay', queryParameters: {'station': station.id})
                  .toString())),
      Text(
          demo
              ? 'Demo rewards flow only. No payment is taken; no fuel is purchased. Prices and partner status are sample data.'
              : 'Payments are coming soon. Points are awarded only after trusted fuel verification.',
          textAlign: TextAlign.center),
    ]);
  }
}
