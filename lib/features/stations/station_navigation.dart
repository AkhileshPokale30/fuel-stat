import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/widgets/fuelpay_button.dart';
import '../fuel/fuel_models.dart';

typedef StationUriLauncher = Future<bool> Function(Uri uri);

List<Uri> stationNavigationUris(FuelStation station,
    {required bool preferAndroidApp}) {
  if (station.hasCoordinates) {
    final destination = '${station.latitude},${station.longitude}';
    return [
      if (preferAndroidApp)
        Uri.parse('google.navigation:q=$destination&mode=d'),
      Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': destination,
        'travelmode': 'driving',
        'dir_action': 'navigate'
      }),
    ];
  }
  final pin = station.mapplsPin?.trim();
  if (pin != null && RegExp(r'^[a-zA-Z0-9]{6}$').hasMatch(pin)) {
    // A unique Mappls place is safer than inventing coordinates. Its place page
    // lets the maps app resolve the destination and offer directions.
    return [Uri.https('mappls.com', '/${pin.toUpperCase()}')];
  }
  if (station.name.trim().isNotEmpty && station.area.trim().isNotEmpty) {
    return [
      Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': '${station.name.trim()}, ${station.area.trim()}',
        'travelmode': 'driving',
        'dir_action': 'navigate'
      })
    ];
  }
  return const [];
}

class StationMapsLauncher {
  StationMapsLauncher({required this.launch, required this.preferAndroidApp});
  final StationUriLauncher launch;
  final bool preferAndroidApp;
  Future<bool> open(FuelStation station) async {
    for (final uri
        in stationNavigationUris(station, preferAndroidApp: preferAndroidApp)) {
      try {
        if (await launch(uri)) return true;
      } catch (_) {/* Try the web fallback. */}
    }
    return false;
  }
}

final stationMapsLauncherProvider = Provider<StationMapsLauncher>((ref) =>
    StationMapsLauncher(
        preferAndroidApp:
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
        launch: (uri) => launchUrl(uri, mode: LaunchMode.externalApplication)));

class StationNavigateButton extends ConsumerStatefulWidget {
  const StationNavigateButton({super.key, required this.station});
  final FuelStation station;
  @override
  ConsumerState<StationNavigateButton> createState() =>
      _StationNavigateButtonState();
}

class _StationNavigateButtonState extends ConsumerState<StationNavigateButton> {
  bool _opening = false;
  Future<void> _navigate() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final opened =
          await ref.read(stationMapsLauncherProvider).open(widget.station);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not open Maps. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => FuelPayButton(
      label: 'NAVIGATE',
      icon: const Icon(Icons.navigation_rounded),
      isLoading: _opening,
      isEnabled: stationNavigationUris(widget.station, preferAndroidApp: false)
          .isNotEmpty,
      onPressed: _navigate);
}
