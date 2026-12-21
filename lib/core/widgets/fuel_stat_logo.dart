import 'package:flutter/material.dart';

/// The supplied Fuel Stat identity, preserving its navy colour and geometry.
class FuelStatLogo extends StatelessWidget {
  const FuelStatLogo(
      {super.key, this.width = 240, this.height = 154, this.markOnly = false});

  final double width, height;
  final bool markOnly;

  @override
  Widget build(BuildContext context) => Image.asset(
      markOnly
          ? 'assets/branding/fuel_stat_mark.png'
          : 'assets/branding/fuel_stat_logo.png',
      width: width,
      height: height,
      fit: BoxFit.contain,
      semanticLabel: 'Fuel Stat logo');
}
