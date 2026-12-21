import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'fuel_models.dart';

/// Retained migration entry point. All fuel actions now use the Pay lifecycle.
Future<void> showDemoRefill(BuildContext context, FuelStation station) async {
  context.go(
      Uri(path: '/pay', queryParameters: {'station': station.id}).toString());
}
