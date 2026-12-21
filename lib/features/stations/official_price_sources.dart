import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../fuel/fuel_models.dart';
import 'station_brand.dart';

const officialPricePages = {
  'io': 'https://www.iocl.com/petrol-diesel-price',
  'bp':
      'https://www.bharatpetroleum.in/our-businesses/fuels-and-services/petro-prices',
  'hp': 'https://www.hindustanpetroleum.com/PriceBuildup',
  'shell': 'https://www.shell.in/shell-fuels/fuel-pricing-in-india.html',
  'nayara': 'https://www.nayaraenergy.com/petrol-pump-near-me',
  'reliance': 'https://www.jiobp.com/locate-fuel-station',
  'jio-bp': 'https://www.jiobp.com/locate-fuel-station',
  'pump':
      'https://ppac.gov.in/retail-selling-price-rsp-of-petrol-diesel-and-domestic-lpg/price-build-up-of-petrol-and-diesel',
};

/// A general city feed is not a quote for independently priced private brands.
bool stationCanUseGeneralCityPrice(FuelStation station) =>
    const {'io', 'bp', 'hp'}.contains(stationMarkerBrand(station).key);

class OfficialPriceButton extends StatelessWidget {
  const OfficialPriceButton({super.key, required this.station});
  final FuelStation station;
  @override
  Widget build(BuildContext context) {
    final brand = stationMarkerBrand(station);
    return TextButton.icon(
        icon: const Icon(Icons.open_in_new, size: 17),
        label: Text(brand.key == 'pump'
            ? 'Official fuel price sources'
            : 'Check ${brand.name} official prices'),
        onPressed: () async {
          var opened = false;
          try {
            opened = await launchUrl(Uri.parse(officialPricePages[brand.key]!),
                mode: LaunchMode.externalApplication);
          } catch (_) {}
          if (!opened && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('Could not open the official price page.')));
          }
        });
  }
}
