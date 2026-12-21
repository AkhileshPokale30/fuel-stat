import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mappls_gl/mappls_gl.dart';

import '../../core/theme/theme_extended.dart';
import '../fuel/fuel_models.dart';
import 'station_discovery.dart';
import 'station_brand.dart';
import 'official_price_sources.dart';
export 'station_brand.dart' show stationMarkerBrand;

class StationMapRequest {
  const StationMapRequest(
      {required this.stations,
      required this.fuelType,
      required this.onSelect,
      required this.onShowList,
      this.searchArea,
      this.onSearchArea,
      this.bottomInset = 0,
      this.position,
      this.onUnlistedPlace});
  final List<FuelStation> stations;
  final FuelType fuelType;
  final Position? position;
  final StationSearchArea? searchArea;
  final ValueChanged<StationSearchArea>? onSearchArea;
  final double bottomInset;
  final ValueChanged<FuelStation> onSelect;
  final Future<void> Function(String)? onUnlistedPlace;
  final VoidCallback onShowList;
}

typedef StationMapBuilder = Widget Function(StationMapRequest request);
final stationMapBuilderProvider = Provider<StationMapBuilder>(
    (ref) => (request) => StationMapCanvas(request: request));
final stationMapInitiallyVisibleProvider = Provider<bool>((ref) => true);

String stationPriceLabel(FuelStation station, FuelType type) {
  final price = station.priceFor(type);
  if (price.isFinite && price > 0) return '₹${price.toStringAsFixed(2)}';
  final reference = stationDisplayReference(station, type);
  return reference == null
      ? 'Petrol pump'
      : '≈₹${reference.price.toStringAsFixed(2)}';
}

String stationPriceValue(FuelStation station, FuelType type) => station
            .priceFor(type)
            .isFinite &&
        station.priceFor(type) > 0
    ? '\u20b9${station.priceFor(type).toStringAsFixed(2)}'
    : stationDisplayReference(station, type) == null
        ? 'Not available'
        : '≈₹${stationDisplayReference(station, type)!.price.toStringAsFixed(2)}';

CityFuelReference? stationDisplayReference(FuelStation station, FuelType type) {
  final quote = station.referenceFor(type);
  if (quote == null) return null;
  return quote.brandKey == null
      ? stationCanUseGeneralCityPrice(station)
          ? quote
          : null
      : quote.brandKey == stationMarkerBrand(station).key
          ? quote
          : null;
}

bool stationUsesCityReference(FuelStation station, FuelType type) =>
    !(station.priceFor(type).isFinite && station.priceFor(type) > 0) &&
    stationDisplayReference(station, type) != null;

String cityReferenceDescription(CityFuelReference quote) => quote.brandKey ==
        null
    ? 'City reference · ${quote.city} · ${quote.asOf.toIso8601String().substring(0, 10)} · '
        '${quote.sourceName}. The price at this pump may differ.'
    : '${quote.sourceName} published city reference · ${quote.city} · ${quote.grade ?? ''} · '
        'Effective ${quote.asOf.toIso8601String().substring(0, 10)}. '
        'This is not a verified price today. Confirm at the pump.';

String _iconName(FuelStation station, FuelType type) =>
    'logo-${stationMarkerBrand(station).key}-${station.isPartner ? 'partner' : 'station'}-${stationPriceLabel(station, type)}';

String? stationNightStyle(List<MapplsStyle> styles) {
  for (final style in styles) {
    final label =
        '${style.name ?? ''} ${style.displayName ?? ''}'.toLowerCase();
    if (style.name?.isNotEmpty == true &&
        RegExp(r'night|dark').hasMatch(label) &&
        !label.contains('day')) {
      return style.name;
    }
  }
  return null;
}

/// Provider-independent station data. Discovery never grants partner eligibility.
Map<String, dynamic> stationMapGeoJson(
        List<FuelStation> stations, FuelType type) =>
    {
      'type': 'FeatureCollection',
      'features': [
        for (final station in stations.where((s) => s.hasCoordinates))
          {
            'type': 'Feature',
            'id': station.id,
            'geometry': {
              'type': 'Point',
              'coordinates': [station.longitude, station.latitude]
            },
            'properties': {
              'station_id': station.id,
              'label': stationPriceLabel(station, type),
              'icon': _iconName(station, type)
            },
          }
      ],
    };

class StationMapCanvas extends StatefulWidget {
  const StationMapCanvas(
      {super.key,
      required this.request,
      this.enabled = const bool.fromEnvironment('MAPPLS_ENABLED')});
  final StationMapRequest request;
  // Mappls validates its licence in a native worker and can terminate the app
  // before Dart receives an error. Enable only after checking this signing pair.
  final bool enabled;
  @override
  State<StationMapCanvas> createState() => _StationMapCanvasState();
}

class _StationMapCanvasState extends State<StationMapCanvas> {
  MapplsMapController? _controller;
  Timer? _timeout;
  bool _ready = false;
  String? _error;
  int _attempt = 0;
  int _epoch = 0;
  final Set<String> _images = {};
  final List<Symbol> _pinSymbols = [];
  Future<void> _updates = Future.value();
  bool _styleChecked = false;
  String? _preferredStyle;
  bool _defaultStyleFallback = false;
  double? _imagePixelRatio;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ratio = MediaQuery.devicePixelRatioOf(context);
    if (ratio != _imagePixelRatio) {
      _imagePixelRatio = ratio;
      _images.clear();
      if (_ready) _queueRefresh();
    }
  }

  CameraPosition get _initialCamera {
    final area = widget.request.searchArea;
    final position = widget.request.position;
    final station =
        widget.request.stations.where((s) => s.hasCoordinates).firstOrNull;
    return CameraPosition(
      target:
          area != null && validStationCoordinates(area.latitude, area.longitude)
              ? LatLng(area.latitude, area.longitude)
              : position != null
                  ? LatLng(position.latitude, position.longitude)
                  : station != null
                      ? LatLng(station.latitude!, station.longitude!)
                      : const LatLng(22.0, 79.0),
      zoom: area != null || position != null || station != null ? 12.5 : 4.2,
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _startTimeout();
  }

  void _startTimeout() {
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 25), () {
      if (mounted && !_ready) {
        setState(() => _error =
            'The map is taking longer than expected. Check your connection or use the list.');
      }
    });
  }

  @override
  void didUpdateWidget(StationMapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_ready) _queueRefresh();
  }

  @override
  void dispose() {
    _epoch++;
    _timeout?.cancel();
    _controller?.onFeatureTapped.remove(_onFeatureTapped);
    _controller?.onSymbolTapped.remove(_onPinTapped);
    // MapplsMap owns and disposes its native controller.
    super.dispose();
  }

  bool _valid(MapplsMapController controller, int epoch) =>
      mounted && identical(controller, _controller) && epoch == _epoch;

  Future<void> _onStyleLoaded() async {
    final controller = _controller;
    if (controller == null) return;
    if (kDebugMode) debugPrint('FuelStat Mappls base style loaded');
    final epoch = ++_epoch;
    _ready = false;
    _images.clear();
    _pinSymbols.clear();
    try {
      if (!_styleChecked) {
        _styleChecked = true;
        try {
          final styles = await controller.getMapplsAvailableStyles();
          if (!_valid(controller, epoch)) return;
          final night = stationNightStyle(styles);
          if (night != null && night != await controller.getMapplsStyle()) {
            if (!_valid(controller, epoch)) return;
            setState(() => _preferredStyle = night);
            _startTimeout();
            return;
          }
        } catch (_) {
          // Retain the supplied style when this app has no night-style access.
        }
      }
      await controller.addSource(
          'fuel-stations',
          GeojsonSourceProperties(
              data: stationMapGeoJson(const [], widget.request.fuelType),
              cluster: true,
              clusterRadius: 88,
              clusterMaxZoom: 14));
      if (!_valid(controller, epoch)) return;
      await controller.addCircleLayer(
          'fuel-stations',
          'fuel-clusters',
          const CircleLayerProperties(
              circleColor: '#161B21',
              circleRadius: 22,
              circleStrokeWidth: 3,
              circleStrokeColor: '#A4ADB6'),
          filter: ['has', 'point_count']);
      if (!_valid(controller, epoch)) return;
      await controller.addSymbolLayer(
          'fuel-stations',
          'fuel-cluster-counts',
          const SymbolLayerProperties(
              textField: ['get', 'point_count_abbreviated'],
              textSize: 14,
              textColor: '#FFFFFF',
              textAllowOverlap: true),
          filter: ['has', 'point_count']);
      if (!_valid(controller, epoch)) return;
      await controller.addSymbolLayer(
          'fuel-stations',
          'fuel-prices',
          const SymbolLayerProperties(
              iconImage: ['get', 'icon'],
              iconSize: 1,
              iconAllowOverlap: true,
              iconAnchor: 'bottom'),
          filter: [
            '!',
            ['has', 'point_count']
          ]);
      if (!_valid(controller, epoch)) return;
      await controller.addGeoJsonSource('fuel-location', _locationData());
      if (!_valid(controller, epoch)) return;
      await controller.addCircleLayer(
          'fuel-location',
          'fuel-location-dot',
          const CircleLayerProperties(
              circleColor: '#287ED2',
              circleRadius: 8,
              circleStrokeColor: '#FFFFFF',
              circleStrokeWidth: 3),
          enableInteraction: false);
      if (!_valid(controller, epoch)) return;
      setState(() {
        _ready = true;
        _error = null;
      });
      _timeout?.cancel();
      _queueRefresh();
      if (widget.request.position == null &&
          widget.request.searchArea == null) {
        await _fitStations();
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint(
            'FuelStat Mappls overlay setup failed: ${error.runtimeType}');
      }
      if (_valid(controller, epoch)) _fail();
    }
  }

  Map<String, dynamic> _locationData() {
    final position = widget.request.position;
    return {
      'type': 'FeatureCollection',
      'features': [
        if (position != null)
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [position.longitude, position.latitude]
            },
            'properties': <String, dynamic>{},
          }
      ]
    };
  }

  void _queueRefresh() {
    final requestedEpoch = _epoch;
    _updates = _updates.then((_) async {
      final controller = _controller;
      final epoch = _epoch;
      if (!_ready ||
          controller == null ||
          requestedEpoch != epoch ||
          !_valid(controller, epoch)) {
        return;
      }
      final request = widget.request;
      for (final station in request.stations) {
        final name = _iconName(station, request.fuelType);
        if (_images.contains(name)) continue;
        final image = await stationMarkerImage(station, request.fuelType,
            pixelRatio: _imagePixelRatio ?? 1);
        if (!_valid(controller, epoch)) return;
        await controller.addImage(name, image);
        _images.add(name);
      }
      if (!_valid(controller, epoch)) return;
      await controller.setGeoJsonSource('fuel-stations',
          stationMapGeoJson(request.stations, request.fuelType));
      if (!_valid(controller, epoch)) return;
      if (_pinSymbols.isNotEmpty) {
        await controller.removeSymbols(List.of(_pinSymbols));
        _pinSymbols.clear();
      }
      if (!_valid(controller, epoch)) return;
      final pinOnly = request.stations
          .where((s) => !s.hasCoordinates && s.mapplsPin != null)
          .toList();
      if (pinOnly.isNotEmpty) {
        // Official SDK PIN annotations also support POIs without exported coordinates.
        // These remain separate from the coordinate-based cluster source.
        try {
          _pinSymbols.addAll(await controller.addSymbols([
            for (final station in pinOnly)
              SymbolOptions(
                  mapplsPin: station.mapplsPin,
                  iconImage: _iconName(station, request.fuelType),
                  iconSize: 1,
                  iconAnchor: 'bottom'),
          ], [
            for (final station in pinOnly) {'station_id': station.id}
          ]));
        } catch (_) {
          if (kDebugMode) {
            debugPrint(
                'FuelStat Mappls PIN annotations unavailable; places retained in list');
          }
        }
      }
      if (!_valid(controller, epoch)) return;
      await controller.setGeoJsonSource('fuel-location', _locationData());
      if (!_valid(controller, epoch)) return;
      if (kDebugMode) {
        debugPrint(
            'FuelStat Mappls markers ready: ${request.stations.where((s) => s.hasCoordinates).length}');
      }
      final position = request.position;
      if (position != null && !identical(position, _centeredPosition)) {
        _centeredPosition = position;
        await controller.animateCamera(CameraUpdate.newLatLngZoom(
            LatLng(position.latitude, position.longitude), 14));
      }
      final area = request.searchArea;
      if (area != null && !identical(area, _centeredArea)) {
        _centeredArea = area;
        if (area.recenter) {
          if (area.mapplsPin != null) {
            await controller.animateCameraWithMapplsPin(
                CameraMapplsPinUpdate.newMapplsPinZoom(area.mapplsPin!, 12.5));
          } else {
            await controller.animateCamera(CameraUpdate.newLatLngZoom(
                LatLng(area.latitude, area.longitude), 12.5));
          }
        }
      }
    }).catchError((Object error) {
      if (kDebugMode) {
        debugPrint(
            'FuelStat Mappls marker update failed: ${error.runtimeType}');
      }
      if (mounted && requestedEpoch == _epoch) _fail();
    });
  }

  Position? _centeredPosition;
  StationSearchArea? _centeredArea;

  void _onPinTapped(Symbol symbol) {
    final id = symbol.data?['station_id'];
    final station =
        widget.request.stations.where((s) => s.id == id).firstOrNull;
    if (station != null) widget.request.onSelect(station);
  }

  void _searchVisibleArea() {
    final camera = _controller?.cameraPosition;
    if (!_ready || camera == null) return;
    widget.request.onSearchArea?.call(StationSearchArea(
        camera.target.latitude, camera.target.longitude,
        label: 'Map area', recenter: false));
  }

  void _fail() {
    _timeout?.cancel();
    setState(() {
      _ready = false;
      _error =
          'The map could not load. Check your connection, retry, or use the station list.';
    });
  }

  Future<void> _onFeatureTapped(dynamic id, math.Point<double> point,
      LatLng coordinates, String layer) async {
    final controller = _controller;
    final epoch = _epoch;
    if (controller == null || !_ready) return;
    try {
      if (layer == 'fuel-clusters' || layer == 'fuel-cluster-counts') {
        final zoom = controller.cameraPosition?.zoom ?? 12;
        await controller.animateCamera(
            CameraUpdate.newLatLngZoom(coordinates, math.min(zoom + 2, 17)));
      } else if (layer == 'fuel-prices') {
        final features = await controller.queryRenderedFeatures(
            point, ['fuel-prices'], null);
        if (!_valid(controller, epoch) || features.isEmpty) return;
        final stationId = (features.first as Map)['properties']?['station_id'];
        final station =
            widget.request.stations.where((s) => s.id == stationId).firstOrNull;
        if (station != null) widget.request.onSelect(station);
      }
    } catch (_) {
      if (_valid(controller, epoch)) _fail();
    }
  }

  Future<void> _fitStations() async {
    final controller = _controller;
    final epoch = _epoch;
    if (controller == null || !_ready) return;
    final stations =
        widget.request.stations.where((s) => s.hasCoordinates).toList();
    if (stations.isEmpty) return;
    try {
      if (stations.length == 1) {
        await controller.animateCamera(CameraUpdate.newLatLngZoom(
            LatLng(stations.first.latitude!, stations.first.longitude!), 14));
      } else {
        final latitudes = stations.map((s) => s.latitude!);
        final longitudes = stations.map((s) => s.longitude!);
        final south = latitudes.reduce(math.min),
            north = latitudes.reduce(math.max);
        final west = longitudes.reduce(math.min),
            east = longitudes.reduce(math.max);
        await controller.animateCamera(CameraUpdate.newLatLngBounds(
            LatLngBounds(
                southwest: LatLng(south - 0.001, west - 0.001),
                northeast: LatLng(north + 0.001, east + 0.001)),
            left: 38,
            right: 38,
            top: 180,
            bottom: widget.request.bottomInset + 110));
      }
    } catch (_) {
      if (_valid(controller, epoch)) _fail();
    }
  }

  Future<void> _zoom(double delta) async {
    final controller = _controller;
    final epoch = _epoch;
    final camera = controller?.cameraPosition;
    if (!_ready || controller == null || camera == null) return;
    try {
      await controller.animateCamera(CameraUpdate.newLatLngZoom(
          camera.target, (camera.zoom + delta).clamp(3, 19)));
    } catch (_) {
      if (_valid(controller, epoch)) _fail();
    }
  }

  void _retry() {
    _controller?.onFeatureTapped.remove(_onFeatureTapped);
    _controller?.onSymbolTapped.remove(_onPinTapped);
    _epoch++;
    _controller = null;
    _images.clear();
    _updates = Future.value();
    setState(() {
      _ready = false;
      _error = null;
      _attempt++;
    });
    _startTimeout();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return _notice(
          'The map is temporarily unavailable. You can still browse stations and prices in the list.',
          retry: false);
    }
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return _notice('The embedded map is available in the Android app.',
          retry: false);
    }
    return Stack(children: [
      Positioned.fill(
          child: MapplsMap(
        key: ValueKey(_attempt),
        initialCameraPosition: _initialCamera,
        mapplsStyle: _preferredStyle,
        trackCameraPosition: true,
        myLocationEnabled: false,
        onPlaceClick: (pin) {
          if (pin == null) return;
          final station = widget.request.stations
              .where((s) =>
                  s.mapplsPin != null &&
                  s.mapplsPin!.toUpperCase() == pin.toUpperCase())
              .firstOrNull;
          if (station != null) {
            widget.request.onSelect(station);
          } else {
            widget.request.onUnlistedPlace?.call(pin);
          }
        },
        logoViewMargins: math.Point(12, widget.request.bottomInset + 8),
        attributionButtonMargins:
            math.Point(12, widget.request.bottomInset + 8),
        onMapCreated: (controller) {
          _controller = controller;
          controller.onFeatureTapped.add(_onFeatureTapped);
          controller.onSymbolTapped.add(_onPinTapped);
        },
        onStyleLoadedCallback: _onStyleLoaded,
        onMapError: (code, message) {
          if (kDebugMode) {
            debugPrint('FuelStat Mappls renderer error code: $code');
          }
          if (!mounted) return;
          if (_preferredStyle != null && !_defaultStyleFallback) {
            _defaultStyleFallback = true;
            _preferredStyle = null;
            _retry();
          } else {
            _fail();
          }
        },
      )),
      if (_ready && _error == null)
        if (widget.request.onSearchArea != null)
          Positioned(
              top: 180,
              left: 12,
              child: FilledButton.icon(
                  onPressed: _searchVisibleArea,
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('Search this area'))),
      if (_ready && _error == null)
        Positioned(
            bottom: widget.request.bottomInset + 35,
            right: 12,
            child: Material(
              color: const Color(0xFF1B2026),
              borderRadius: BorderRadius.circular(16),
              elevation: 2,
              child: Column(children: [
                IconButton(
                    tooltip: 'Zoom in',
                    onPressed: () => _zoom(1),
                    icon: const Icon(Icons.add, color: Colors.white)),
                IconButton(
                    tooltip: 'Zoom out',
                    onPressed: () => _zoom(-1),
                    icon: const Icon(Icons.remove, color: Colors.white)),
                IconButton(
                    tooltip: 'Show all listed stations',
                    onPressed: _fitStations,
                    icon: const Icon(Icons.fit_screen, color: Colors.white)),
              ]),
            )),
      if (_error != null) Positioned.fill(child: _notice(_error!)),
      if (!_ready && _error == null)
        const Center(
            child: Card(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                      SizedBox(width: 12),
                      Text('Loading map…'),
                    ])))),
    ]);
  }

  Widget _notice(String message, {bool retry = true}) => Container(
        color: FuelPayTheme.surfaceAlt,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.map_outlined, size: 40, color: FuelPayTheme.accent),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          if (retry)
            TextButton(onPressed: _retry, child: const Text('Retry map')),
          FilledButton(
              onPressed: widget.request.onShowList,
              child: const Text('View station list')),
        ])),
      );
}

/// Android's bitmap density must match the Flutter view. Rendering a fixed 2x
/// image then halving the native icon made prices tiny on high-density phones.
Future<Uint8List> stationMarkerImage(FuelStation station, FuelType fuel,
    {required double pixelRatio}) async {
  final label = stationPriceLabel(station, fuel);
  final reference = stationUsesCityReference(station, fuel);
  final brand = stationMarkerBrand(station);
  final logo = await stationBrandImage(brand);
  final ratio = pixelRatio.clamp(1.0, 4.0);
  final text = TextPainter(
      text: TextSpan(
          text: label,
          style: const TextStyle(
              fontFamily: 'Inter',
              color: FuelPayTheme.ink,
              fontSize: 16,
              fontWeight: FontWeight.w800)),
      textDirection: TextDirection.ltr)
    ..layout();
  final width = text.width + 54;
  final height = reference ? 54.0 : 42.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(ratio);
  final bubble = RRect.fromRectAndRadius(
      Rect.fromLTWH(2, 2, width - 4, height - 8), const Radius.circular(10));
  final tail = Path()
    ..moveTo(width / 2 - 6, height - 7)
    ..lineTo(width / 2, height)
    ..lineTo(width / 2 + 6, height - 7)
    ..close();
  final fill = Paint()..color = Colors.white;
  canvas.drawShadow(Path()..addRRect(bubble), Colors.black45, 2, false);
  canvas.drawRRect(bubble, fill);
  canvas.drawPath(tail, fill);
  canvas.drawRRect(
      bubble,
      Paint()
        ..color = station.isPartner
            ? const Color(0xFFD8B43F)
            : const Color(0xFF9AA3AD)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5);
  final logoBox = Rect.fromLTWH(6, 6, 30, height - 16);
  canvas.drawRRect(RRect.fromRectAndRadius(logoBox, const Radius.circular(5)),
      Paint()..color = logo == null ? const Color(0xFFE9EDF0) : Colors.white);
  if (logo != null) {
    final source = Size(logo.width.toDouble(), logo.height.toDouble());
    final fitted = applyBoxFit(BoxFit.contain, source, logoBox.size);
    canvas.drawImageRect(
        logo,
        Offset.zero & source,
        Alignment.center.inscribe(fitted.destination, logoBox),
        Paint()..filterQuality = FilterQuality.high);
  } else {
    final badge = TextPainter(
        text: TextSpan(
            text: String.fromCharCode(Icons.local_gas_station.codePoint),
            style: TextStyle(
                fontFamily: Icons.local_gas_station.fontFamily,
                color: const Color(0xFF58636E),
                fontSize: 18)),
        textDirection: TextDirection.ltr)
      ..layout();
    badge.paint(canvas, Alignment.center.inscribe(badge.size, logoBox).topLeft);
    badge.dispose();
  }
  text.paint(
      canvas, Offset(42, reference ? 5 : (height - 8 - text.height) / 2));
  if (reference) {
    final caption = TextPainter(
        text: TextSpan(
            text: station.referenceFor(fuel)?.brandKey == 'shell'
                ? 'SHELL REF'
                : 'CITY REF',
            style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 8,
                color: Color(0xFF606A75),
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr)
      ..layout();
    caption.paint(canvas, const Offset(43, 29));
    caption.dispose();
  }
  final picture = recorder.endRecording();
  final image =
      await picture.toImage((width * ratio).ceil(), (height * ratio).ceil());
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
    text.dispose();
  }
}
