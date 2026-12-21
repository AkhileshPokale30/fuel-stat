import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/theme_extended.dart';
import '../../core/widgets/widgets.dart';
import '../fuel/fuel_models.dart';
import '../fuel/fuel_widgets.dart';
import 'station_discovery.dart';
import 'station_location.dart';
import 'station_map.dart';
import 'city_fuel_reference.dart';
import 'station_brand.dart' show StationCompanyLogo;
import 'station_navigation.dart';
import 'official_price_sources.dart';

class StationsPage extends ConsumerStatefulWidget {
  const StationsPage({super.key, this.active = true, this.fullscreen = false});
  final bool active, fullscreen;
  @override
  ConsumerState<StationsPage> createState() => _StationsPageState();
}

class _StationsPageState extends ConsumerState<StationsPage> {
  String _query = '';
  final _search = TextEditingController();
  bool _partnersOnly = false;
  bool _locating = false;
  Position? _position;
  String? _locationMessage;
  FuelType _fuelType = FuelType.petrol;
  late bool _showMap;
  String? _resolvingPin;
  bool _stationSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _showMap =
        widget.fullscreen || ref.read(stationMapInitiallyVisibleProvider);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _viewSelector() => Wrap(spacing: 6, children: [
        ChoiceChip(
            label: const Text('Map'),
            selected: _showMap,
            onSelected: (_) => setState(() => _showMap = true)),
        ChoiceChip(
            label: const Text('List'),
            selected: !_showMap,
            onSelected: (_) => setState(() => _showMap = false)),
      ]);

  Future<void> _searchPlace() async {
    final text = await showDialog<String>(
        context: context, builder: (_) => const _AreaSearchDialog());
    if (!mounted || text == null || text.trim().isEmpty) return;
    setState(() {
      _query = '';
      _search.clear();
      _partnersOnly = false;
    });
    await ref.read(stationDiscoveryProvider.notifier).searchPlace(text);
  }

  void _searchArea(StationSearchArea area) {
    setState(() => _partnersOnly = false);
    ref.read(stationDiscoveryProvider.notifier).searchArea(area);
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationMessage = null;
    });
    try {
      final position = await ref.read(stationLocationProvider)();
      if (!mounted) return;
      ref.read(stationCurrentPositionProvider.notifier).state = position;
      _searchArea(StationSearchArea(position.latitude, position.longitude,
          label: 'Near you'));
    } on StationLocationFailure catch (error) {
      if (mounted) setState(() => _locationMessage = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _locationMessage =
            'Unable to get your location. Try again or search an area.');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  double? _distance(FuelStation station) =>
      _position != null && station.hasCoordinates
          ? Geolocator.distanceBetween(_position!.latitude,
                  _position!.longitude, station.latitude!, station.longitude!) /
              1000
          : null;

  Widget _searchField() => TextField(
      key: _showMap
          ? const Key('map-station-search')
          : const Key('list-station-search'),
      controller: _search,
      decoration: InputDecoration(
          hintText: 'Filter pumps by name or address',
          prefixIcon: const Icon(Icons.search_rounded),
          isDense: true,
          suffixIcon: IconButton(
              tooltip: 'Search another area',
              onPressed: _searchPlace,
              icon: const Icon(Icons.travel_explore))),
      onChanged: (value) => setState(() => _query = value));

  Widget _filters() => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        _viewSelector(),
        const SizedBox(width: 12),
        for (final type in FuelType.values)
          Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                  label: Text(type.label),
                  selected: _fuelType == type,
                  onSelected: (_) => setState(() => _fuelType = type))),
        ChoiceChip(
            label: const Text('All pumps'),
            selected: !_partnersOnly,
            onSelected: (_) => setState(() => _partnersOnly = false)),
        const SizedBox(width: 8),
        ChoiceChip(
            label: const Text('Partners'),
            selected: _partnersOnly,
            onSelected: (_) => setState(() => _partnersOnly = true)),
      ]));

  Widget _discoveryStatus(StationDiscoveryState discovery) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (discovery.loading ||
                discovery.loadingMore ||
                _resolvingPin != null)
              const LinearProgressIndicator(minHeight: 2),
            if (discovery.area != null)
              Text(
                  '${discovery.area!.label} · within ${(discovery.area!.radiusMetres / 1000).toStringAsFixed(0)} km',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: _showMap ? Colors.white70 : null))
            else if (!discovery.loading)
              Wrap(children: [
                TextButton.icon(
                    onPressed: _locating ? null : _locate,
                    icon: const Icon(Icons.my_location, size: 17),
                    label: const Text('Use my location')),
                TextButton(
                    onPressed: _searchPlace,
                    child: const Text('Search an area')),
              ]),
            if (_position != null)
              const Text('Using your current location',
                  style: TextStyle(fontSize: 11)),
            const Text('≈ Published reference · check brand, source and date',
                style: TextStyle(fontSize: 11)),
            if (_locationMessage != null) Text(_locationMessage!),
            if (discovery.error != null)
              Row(children: [
                Expanded(
                    child: Text(discovery.error!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: _showMap ? Colors.white70 : null))),
                TextButton(
                    onPressed: () =>
                        ref.read(stationDiscoveryProvider.notifier).retry(),
                    child: const Text('Retry search')),
              ]),
            if (discovery.hasMore)
              TextButton.icon(
                  onPressed: discovery.loadingMore
                      ? null
                      : () => ref
                          .read(stationDiscoveryProvider.notifier)
                          .loadMore(),
                  icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                  label: Text(discovery.loadingMore
                      ? 'Loading pumps…'
                      : 'Load more pumps · ${discovery.stations.length} loaded')),
          ]);

  String _priceSource(FuelStation station) => stationUsesCityReference(
          station, _fuelType)
      ? cityReferenceDescription(station.referenceFor(_fuelType)!)
      : station.source == StationSource.mappls
          ? station.isPartner
              ? 'Mappls pump details · partner catalogue prices. Confirm at the pump.'
              : 'No verified pump price. Check this company’s official source.'
          : 'Partner catalogue prices · update time unavailable. Confirm at the pump.';

  Future<void> _openPriceSource(CityFuelReference quote) async {
    try {
      if (await launchUrl(Uri.parse(quote.sourceUrl),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {/* Show a local error without claiming the source opened. */}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the price source.')));
    }
  }

  Future<void> _resolveMapPlace(String pin) async {
    if (_resolvingPin != null || _stationSheetOpen) return;
    final area = ref.read(stationDiscoveryProvider).area;
    final searchLabel = ref.read(stationDiscoveryProvider).searchLabel;
    setState(() => _resolvingPin = pin);
    try {
      final station = await ref.read(stationPlaceLookupProvider)(pin);
      if (!mounted ||
          !widget.active ||
          !identical(area, ref.read(stationDiscoveryProvider).area) ||
          searchLabel != ref.read(stationDiscoveryProvider).searchLabel) {
        return;
      }
      if (station == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('No petrol pump details were returned for this place.')));
        return;
      }
      ref.read(stationDiscoveryProvider.notifier).rememberStation(station);
      setState(() => _resolvingPin = null);
      await _showStation(station);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Pump details could not be loaded. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _resolvingPin = null);
    }
  }

  Future<void> _showStation(FuelStation initialStation) async {
    if (_stationSheetOpen) return;
    _stationSheetOpen = true;
    try {
      await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (sheetContext) => Consumer(builder: (context, sheetRef, _) {
                final station = sheetRef
                        .watch(pricedStationDirectoryProvider)
                        .where((s) => s.id == initialStation.id)
                        .firstOrNull ??
                    initialStation;
                return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            StationCompanyLogo(station: station, size: 44),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Text(
                                    stationMarkerBrand(station)
                                        .name
                                        .toUpperCase(),
                                    style: const TextStyle(
                                        color: FuelPayTheme.accent,
                                        fontSize: 11,
                                        letterSpacing: 1.4,
                                        fontWeight: FontWeight.w800)))
                          ]),
                          const SizedBox(height: 8),
                          Text(station.name,
                              style:
                                  Theme.of(context).textTheme.headlineMedium),
                          const SizedBox(height: 8),
                          Text(station.area),
                          if (_distance(station) case final distance?)
                            Text(
                                '${distance.toStringAsFixed(1)} km away · straight-line distance'),
                          const SizedBox(height: 18),
                          FuelStatGrid(children: [
                            for (final type in FuelType.values)
                              FuelStat(
                                  label: '${type.label} / litre',
                                  value: stationPriceValue(station, type))
                          ]),
                          const SizedBox(height: 16),
                          Text(_priceSource(station)),
                          for (final type in FuelType.values)
                            if (stationUsesCityReference(station, type)) ...[
                              if (type != _fuelType)
                                Text(
                                    '${type.label}: ${cityReferenceDescription(station.referenceFor(type)!)}'),
                              TextButton.icon(
                                  onPressed: () => _openPriceSource(
                                      station.referenceFor(type)!),
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                  label: Text('${type.label} price source')),
                            ],
                          if (station.openingHours?.isNotEmpty == true)
                            Text('Hours: ${station.openingHours}'),
                          const SizedBox(height: 16),
                          OfficialPriceButton(station: station),
                          const SizedBox(height: 8),
                          StationNavigateButton(station: station),
                          const SizedBox(height: 12),
                          FuelPayButton(
                              label: 'VIEW PETROL PUMP',
                              variant: FuelPayButtonVariant.outline,
                              onPressed: () {
                                Navigator.pop(sheetContext);
                                context.push(
                                    '/station/${Uri.encodeComponent(station.id)}');
                              }),
                          if (station.isPartner) ...[
                            const SizedBox(height: 12),
                            FuelPayButton(
                                label: 'PAY FOR FUEL',
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  context.go(Uri(
                                      path: '/pay',
                                      queryParameters: {
                                        'station': station.id
                                      }).toString());
                                }),
                          ],
                        ]));
              }));
    } finally {
      _stationSheetOpen = false;
    }
  }

  Widget _stationCard(FuelStation station) => PremiumCard(
      onTap: () => _showStation(station),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          StationCompanyLogo(station: station),
          const SizedBox(width: 12),
          Expanded(
              child: Text(station.name,
                  style: Theme.of(context).textTheme.titleLarge))
        ]),
        const SizedBox(height: 10),
        Text(station.area),
        if (_distance(station) case final distance?)
          Text('${distance.toStringAsFixed(1)} km from you'),
        if (station.isPartner) const Chip(label: Text('FUEL STAT PARTNER')),
        const SizedBox(height: 12),
        Text(stationPriceValue(station, _fuelType),
            style: Theme.of(context).textTheme.headlineMedium),
        Text('${_fuelType.label} / litre'),
        const SizedBox(height: 6),
        Text(_priceSource(station),
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        FuelPayButton(
            label: 'VIEW PETROL PUMP',
            variant: FuelPayButtonVariant.outline,
            onPressed: () =>
                context.push('/station/${Uri.encodeComponent(station.id)}')),
      ]));

  @override
  Widget build(BuildContext context) {
    _position = ref.watch(stationCurrentPositionProvider);
    final discovery = ref.watch(stationDiscoveryProvider);
    final stations = ref
        .watch(pricedStationDirectoryProvider)
        .where((station) =>
            (!_partnersOnly || station.isPartner) &&
            '${station.name} ${station.area}'
                .toLowerCase()
                .contains(_query.toLowerCase()))
        .toList();
    if (_position != null) {
      stations.sort((a, b) => (_distance(a) ?? double.infinity)
          .compareTo(_distance(b) ?? double.infinity));
    }
    if (!_showMap) {
      return FuelPage(title: 'Stations', children: [
        const FuelSectionTitle('Find your next refill.',
            subtitle:
                'Real pumps. ≈ marks a city reference; pump prices may differ.'),
        Row(children: [
          Expanded(child: _searchField()),
          IconButton(
              tooltip: 'Use my location',
              onPressed: _locating ? null : _locate,
              icon: const Icon(Icons.my_location))
        ]),
        _filters(),
        _discoveryStatus(discovery),
        Text('${stations.length} stations${_partnersOnly ? ' · partners' : ''}',
            style: Theme.of(context).textTheme.labelMedium),
        if (stations.isEmpty && !discovery.loading)
          const Text(
              'No petrol pumps loaded for this area. Use your location, search an area or try another filter.'),
        for (final station in stations) _stationCard(station),
      ]);
    }
    final bottomInset =
        widget.fullscreen ? MediaQuery.paddingOf(context).bottom + 16.0 : 112.0;
    final mapActive =
        widget.active && (ModalRoute.of(context)?.isCurrent ?? true);
    final mapTheme = ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: 'Inter',
        colorScheme: const ColorScheme.dark(
            primary: Color(0xFFE9C85A), surface: Color(0xFF181D23)),
        inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFF242A31),
            hintStyle: const TextStyle(color: Colors.white60),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none)),
        chipTheme: const ChipThemeData(
            backgroundColor: Color(0xFF242A31),
            selectedColor: Color(0xFF3A4549),
            labelStyle: TextStyle(color: Colors.white),
            checkmarkColor: Colors.white));
    return Theme(
        data: mapTheme,
        child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Stack(fit: StackFit.expand, children: [
              if (mapActive)
                ref.watch(stationMapBuilderProvider)(StationMapRequest(
                    stations: stations,
                    fuelType: _fuelType,
                    position: _position,
                    searchArea: discovery.area,
                    onSearchArea: _searchArea,
                    bottomInset: bottomInset,
                    onSelect: _showStation,
                    onUnlistedPlace: _resolveMapPlace,
                    onShowList: () => setState(() => _showMap = false))),
              Positioned(
                  top: 8,
                  left: 12,
                  right: 12,
                  child: SafeArea(
                      bottom: false,
                      child: Material(
                          color:
                              const Color(0xFF181D23).withValues(alpha: 0.97),
                          elevation: 3,
                          borderRadius: BorderRadius.circular(22),
                          child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(children: [
                                      if (widget.fullscreen)
                                        IconButton(
                                            tooltip: 'Close full screen',
                                            onPressed: () => context.canPop()
                                                ? context.pop()
                                                : context.go('/stations'),
                                            icon: const Icon(Icons.arrow_back)),
                                      Expanded(child: _searchField()),
                                      IconButton(
                                          tooltip: 'Use my location',
                                          onPressed: _locating ? null : _locate,
                                          icon: _locating
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                          strokeWidth: 2))
                                              : const Icon(Icons.my_location)),
                                      if (!widget.fullscreen)
                                        IconButton(
                                            tooltip: 'Full screen map',
                                            onPressed: () =>
                                                context.push('/station-map'),
                                            icon: const Icon(Icons.fullscreen)),
                                    ]),
                                    _filters(),
                                  ]))))),
              Positioned(
                  bottom: bottomInset + 30,
                  left: 12,
                  right: 72,
                  child: Material(
                      color: const Color(0xFF181D23).withValues(alpha: 0.97),
                      elevation: 2,
                      borderRadius: BorderRadius.circular(18),
                      child: ConstrainedBox(
                          constraints: BoxConstraints(
                              maxHeight:
                                  MediaQuery.sizeOf(context).height * 0.30),
                          child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              child: _discoveryStatus(discovery))))),
            ])));
  }
}

class _AreaSearchDialog extends StatefulWidget {
  const _AreaSearchDialog();
  @override
  State<_AreaSearchDialog> createState() => _AreaSearchDialogState();
}

class _AreaSearchDialogState extends State<_AreaSearchDialog> {
  final query = TextEditingController();
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('Find pumps in another area'),
          content: TextField(
              controller: query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration:
                  const InputDecoration(hintText: 'City, locality or PIN code'),
              onSubmitted: (value) => Navigator.pop(context, value)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, query.text),
                child: const Text('Find pumps'))
          ]);
}
