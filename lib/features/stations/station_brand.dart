import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../fuel/fuel_models.dart';

class StationBrand {
  const StationBrand(this.key, this.name, this.asset);
  final String key, name;
  final String? asset;
}

const stationBrands = [
  StationBrand('io', 'IndianOil', 'assets/brands/indianoil.png'),
  StationBrand('bp', 'Bharat Petroleum', 'assets/brands/bharat-petroleum.png'),
  StationBrand(
      'hp', 'Hindustan Petroleum', 'assets/brands/hindustan-petroleum.png'),
  StationBrand('shell', 'Shell', 'assets/brands/shell.png'),
  StationBrand('nayara', 'Nayara Energy', 'assets/brands/nayara.jpg'),
  StationBrand('reliance', 'Reliance', 'assets/brands/reliance.png'),
  StationBrand('jio-bp', 'Jio-bp', 'assets/brands/jio-bp.png'),
];
const _unknownBrand = StationBrand('pump', 'Petrol pump', null);

StationBrand? _matchBrand(String text) {
  final value =
      text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  // Explicit Jio-bp branding is more specific than an accompanying Reliance name.
  if (RegExp(r'\bjio\s*bp\b').hasMatch(value)) return stationBrands[6];
  final patterns = [
    r'\bindian\s*oil\b|\biocl?\b',
    r'\bbharath?\s+petroleum\b|\bbpcl\b',
    r'\bhindustan\s+petroleum\b|\bhp(?:cl)?\b',
    r'\bshell\b',
    r'\bnayara\b|\bessar\b',
    r'\breliance\b|\bril\b'
  ];
  final matches = [
    for (var i = 0; i < patterns.length; i++)
      if (RegExp(patterns[i]).hasMatch(value)) stationBrands[i]
  ];
  return matches.length == 1 ? matches.single : null;
}

/// Company identity only. This never changes prices or Fuel Stat partnership.
StationBrand stationMarkerBrand(FuelStation station) {
  final declared = _matchBrand(station.brand),
      named = _matchBrand(station.name);
  if (declared?.key == 'reliance' && named?.key == 'jio-bp') return named!;
  return declared ?? named ?? _unknownBrand;
}

final _decodedLogos = <String, Future<ui.Image?>>{};

/// At most seven bundled bitmaps, reused across pin prices/fuels for app lifetime.
Future<ui.Image?> stationBrandImage(StationBrand brand) {
  final asset = brand.asset;
  if (asset == null) return Future.value(null);
  return _decodedLogos.putIfAbsent(asset, () async {
    try {
      final data = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  });
}

class StationCompanyLogo extends StatelessWidget {
  const StationCompanyLogo({super.key, required this.station, this.size = 42});
  final FuelStation station;
  final double size;
  @override
  Widget build(BuildContext context) {
    final brand = stationMarkerBrand(station);
    return Semantics(
        image: true,
        label: brand.asset == null ? 'Petrol pump' : '${brand.name} logo',
        child: Container(
            width: size,
            height: size,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(8)),
            child: brand.asset == null
                ? const Icon(Icons.local_gas_station_rounded,
                    color: Color(0xFF58636E))
                : Image.asset(brand.asset!,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                    errorBuilder: (_, __, ___) => const Icon(
                        Icons.local_gas_station_rounded,
                        color: Color(0xFF58636E)))));
  }
}
