import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';
import '../fuel/fuel_models.dart';
import 'city_price_source.dart';

const shellPricePage =
    'https://www.shell.in/shell-fuels/fuel-pricing-in-india.html';
const shellPriceModel =
    'https://www.shell.in/shell-fuels/fuel-pricing-in-india.model.json';

/// Reads Shell's own linked workbook. It is a published city reference, never a
/// current outlet quote. The source's effective date is retained without renewal.
class ShellPriceSource {
  ShellPriceSource(this.client, {DateTime Function()? now})
      : now = now ?? DateTime.now;
  final http.Client client;
  final DateTime Function() now;
  DateTime? _expires;
  Map<String, Map<FuelType, CityFuelReference>> _book = {};
  Future<void>? _pending;

  Future<CityFuelReference?> fetch(
      String city, String state, FuelType fuel) async {
    if (_expires == null || !now().isBefore(_expires!)) {
      await (_pending ??= _refresh().whenComplete(() => _pending = null));
    }
    final quote = _book[normalizeFuelCity(city)]?[fuel];
    return quote != null &&
            normalizeFuelState(quote.regionState) == normalizeFuelState(state)
        ? quote
        : null;
  }

  Future<List<int>> _read(Uri uri, int limit) async {
    final response = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      await response.stream.drain<void>().timeout(const Duration(seconds: 10));
      throw const FormatException('Price source unavailable');
    }
    final bytes = <int>[];
    await for (final chunk
        in response.stream.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > limit) {
        throw const FormatException('Price source too large');
      }
      bytes.addAll(chunk);
    }
    return bytes;
  }

  Future<void> _refresh() async {
    try {
      final model = jsonDecode(
          utf8.decode(await _read(Uri.parse(shellPriceModel), 2000000)));
      final asset = shellWorkbookUri(model);
      if (asset == null) throw const FormatException('No Shell price workbook');
      _book = parseShellPriceWorkbook(await _read(asset, 2000000), now: now());
      _expires = now().add(_book.isEmpty
          ? const Duration(minutes: 2)
          : const Duration(hours: 1));
    } catch (_) {
      // Do not replace a failed Shell lookup with a different company's price.
      _book = {};
      _expires = now().add(const Duration(minutes: 2));
    }
  }
}

Uri? shellWorkbookUri(dynamic model) {
  final urls = <Uri>{};
  void visit(dynamic value) {
    if (value is Map) {
      for (final item in value.values) {
        visit(item);
      }
    } else if (value is List) {
      for (final item in value) {
        visit(item);
      }
    } else if (value is String) {
      final uri = Uri.tryParse(value);
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.host == 'www.shell.in' &&
          uri.userInfo.isEmpty &&
          uri.port == 443 &&
          uri.path.endsWith('/india-price-update.xlsx')) {
        urls.add(uri);
      }
    }
  }

  visit(model);
  return urls.length == 1 ? urls.single : null;
}

// Exact cities from Shell's table, with state validation and no nearest-city substitution.
const _shellCityStates = {
  'ahmedabad': 'gujarat',
  'gandhinagar': 'gujarat',
  'bharuch': 'gujarat',
  'bhavnagar': 'gujarat',
  'bhuj': 'gujarat',
  'jamnagar': 'gujarat',
  'rajkot': 'gujarat',
  'surat': 'gujarat',
  'vadodara': 'gujarat',
  'bangalore': 'karnataka',
  'belgaum': 'karnataka',
  'mangalore': 'karnataka',
  'mysore': 'karnataka',
  'hubli': 'karnataka',
  'chennai': 'tamil-nadu',
  'coimbatore': 'tamil-nadu',
  'madurai': 'tamil-nadu',
  'nasik': 'maharashtra',
  'pune': 'maharashtra',
  'thane': 'maharashtra',
  'mumbai-city': 'maharashtra',
  'pondicherry': 'puducherry',
};

Map<String, Map<FuelType, CityFuelReference>> parseShellPriceWorkbook(
    List<int> bytes,
    {required DateTime now}) {
  try {
    if (bytes.length > 2000000) return {};
    final zip = ZipDecoder().decodeBytes(bytes);
    if (zip.length > 100 || zip.fold<int>(0, (n, f) => n + f.size) > 8000000) {
      return {};
    }
    XmlDocument part(String name) {
      final file = zip.findFile(name);
      if (file == null || file.size > 2000000) {
        throw const FormatException('Missing spreadsheet data');
      }
      return XmlDocument.parse(utf8.decode(file.content));
    }

    final core = part('docProps/core.xml');
    final description = core.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'description')
        .map((e) => e.innerText)
        .join(' ');
    final match = RegExp(r'effective\s+from\s+(\d{1,2})\s+([a-z]+)\s+(\d{4})',
            caseSensitive: false)
        .firstMatch(description);
    if (match == null) return {};
    const months = [
      'january',
      'february',
      'march',
      'april',
      'may',
      'june',
      'july',
      'august',
      'september',
      'october',
      'november',
      'december'
    ];
    final month = months.indexOf(match[2]!.toLowerCase()) + 1;
    final day = int.parse(match[1]!), year = int.parse(match[3]!);
    final date = DateTime.utc(year, month, day);
    final today = now.toUtc().add(const Duration(hours: 5, minutes: 30));
    if (month == 0 ||
        date.day != day ||
        date.month != month ||
        date.year != year ||
        date.isAfter(DateTime.utc(today.year, today.month, today.day)) ||
        today.difference(date).inDays > 366) {
      return {};
    }
    final strings = part('xl/sharedStrings.xml')
        .descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'si')
        .map((e) => e.innerText)
        .toList();
    final rows = part('xl/worksheets/sheet1.xml')
        .descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'row')
        .toList();
    Map<String, String> cells(XmlElement row) => {
          for (final cell
              in row.childElements.where((e) => e.name.local == 'c'))
            (cell.getAttribute('r') ?? '').replaceAll(RegExp(r'\d'), ''): (() {
              if (cell.getAttribute('t') == 'inlineStr') {
                return cell.innerText.trim();
              }
              final value = cell.childElements
                      .where((e) => e.name.local == 'v')
                      .firstOrNull
                      ?.innerText ??
                  '';
              return cell.getAttribute('t') == 's'
                  ? strings[int.parse(value)]
                  : value;
            })()
        };
    if (rows.isEmpty) return {};
    final headers = cells(rows.first);
    String? column(String label) => headers.entries
        .where((e) => e.value.trim().toUpperCase() == label)
        .firstOrNull
        ?.key;
    final cityCol = column('CITY'),
        petrolCol = column('ULP'),
        dieselCol = column('HSD');
    if (cityCol == null || petrolCol == null || dieselCol == null) return {};
    final result = <String, Map<FuelType, CityFuelReference>>{};
    for (final row in rows.skip(1)) {
      final values = cells(row), displayCity = cells(row)[cityCol];
      if (displayCity == null) continue;
      final city = normalizeFuelCity(displayCity),
          state = _shellCityStates[normalizeFuelCity(displayCity)];
      if (state == null) continue;
      final quotes = <FuelType, CityFuelReference>{};
      for (final fuel in FuelType.values) {
        final value = double.tryParse(
            values[fuel == FuelType.petrol ? petrolCol : dieselCol] ?? '');
        if (value == null || !value.isFinite || value < 20 || value > 300) {
          continue;
        }
        quotes[fuel] = CityFuelReference(
            city: displayCity,
            regionState: state,
            fuelType: fuel,
            price: value,
            asOf: date,
            sourceUrl: shellPricePage,
            sourceName: 'Shell India',
            brandKey: 'shell',
            grade: fuel == FuelType.petrol
                ? 'ULP · regular petrol'
                : 'HSD · regular diesel');
      }
      // Ambiguous duplicate cities fail closed rather than taking an arbitrary row.
      if (result.containsKey(city)) return {};
      result[city] = quotes;
    }
    return result;
  } catch (_) {
    return {};
  }
}
