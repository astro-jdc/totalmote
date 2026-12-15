import 'package:shared_preferences/shared_preferences.dart';
import '../utils/app_logger.dart';

class AppPreferences {
  static const String _keyLastTVBrand = 'last_tv_brand';
  static const String _keyLastTVIP = 'last_tv_ip';
  static const String _keyLastTVName = 'last_tv_name';
  static const String _keyTokenPrefix = 'tv_token';

  static SharedPreferences? _prefs;

  /// Initialize preferences
  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    logger.d('App preferences initialized');
  }

  /// Save last used TV configuration
  static Future<void> saveLastTV({
    required String brand,
    required String ipAddress,
    String? tvName,
  }) async {
    if (_prefs == null) await init();

    await _prefs!.setString(_keyLastTVBrand, brand);
    await _prefs!.setString(_keyLastTVIP, ipAddress);
    if (tvName != null) {
      await _prefs!.setString(_keyLastTVName, tvName);
    }

    logger.i('Saved last TV: $brand at $ipAddress');
  }

  /// Get last used TV brand
  static String? getLastTVBrand() {
    return _prefs?.getString(_keyLastTVBrand);
  }

  /// Get last used TV IP address
  static String? getLastTVIP() {
    return _prefs?.getString(_keyLastTVIP);
  }

  /// Get last used TV name
  static String? getLastTVName() {
    return _prefs?.getString(_keyLastTVName);
  }

  /// Check if there's a saved TV configuration
  static bool hasSavedTV() {
    final brand = getLastTVBrand();
    final ip = getLastTVIP();
    return brand != null && brand.isNotEmpty && ip != null && ip.isNotEmpty;
  }

  /// Clear saved TV configuration, including the pairing token of that TV.
  static Future<void> clearLastTV() async {
    if (_prefs == null) await init();

    final brand = getLastTVBrand();
    final ip = getLastTVIP();
    if (brand != null && ip != null) {
      await _prefs!.remove(_tokenKey(brand, ip));
    }

    await _prefs!.remove(_keyLastTVBrand);
    await _prefs!.remove(_keyLastTVIP);
    await _prefs!.remove(_keyLastTVName);

    logger.i('Cleared last TV configuration');
  }

  /// Store the pairing token a TV returned, so it stops asking the user to
  /// authorise this device on every connection.
  static Future<void> saveToken({
    required String brand,
    required String ipAddress,
    required String token,
  }) async {
    if (_prefs == null) await init();

    await _prefs!.setString(_tokenKey(brand, ipAddress), token);
    logger.i('Saved pairing token for $brand at $ipAddress');
  }

  /// Read the stored pairing token for a TV, or null if it was never paired.
  static Future<String?> loadToken({
    required String brand,
    required String ipAddress,
  }) async {
    if (_prefs == null) await init();

    return _prefs!.getString(_tokenKey(brand, ipAddress));
  }

  /// Tokens are per brand *and* per TV — one phone may pair with several sets.
  static String _tokenKey(String brand, String ipAddress) =>
      '${_keyTokenPrefix}_${brand}_$ipAddress';
}
