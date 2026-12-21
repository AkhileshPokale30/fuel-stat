import 'package:ev_stat/core/config/logger.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Environment configuration management
class Environment {
  static String _apiUrl = 'https://api.dev.fuelpay.app/v1';
  static String _razorpayKeyId = 'rzp_test_xxxxx';
  static String _mapsApiKey = '';
  static bool _isProduction = false;

  static Future<void> init() async {
    var loaded = false;
    try {
      await dotenv.load(fileName: '.env');
      loaded = true;
      AppLogger.info('Loaded .env file');
    } catch (e, st) {
      AppLogger.warning(
          'Environment file ".env" not found; continuing with defaults', e, st);
    }

    final env = loaded ? dotenv.env : <String, String>{};

    _apiUrl = env['API_URL'] ?? _apiUrl;
    _razorpayKeyId = env['RAZORPAY_KEY_ID'] ?? _razorpayKeyId;
    _mapsApiKey = env['MAPS_API_KEY'] ?? _mapsApiKey;
    _isProduction = (env['ENV'] ?? '') == 'production';
  }

  static String get apiUrl => _apiUrl;
  static String get razorpayKeyId => _razorpayKeyId;
  static String get mapsApiKey => _mapsApiKey;
  static bool get isProduction => _isProduction;
  static bool get isDevelopment => !_isProduction;
}
