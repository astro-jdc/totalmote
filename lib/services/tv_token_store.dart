import '../utils/app_preferences.dart';

/// Persistence for the pairing token a TV hands back after the user approves
/// the connection. Without it the TV re-prompts on every connect.
abstract class TVTokenStore {
  Future<String?> read(String brand, String ipAddress);

  Future<void> write(String brand, String ipAddress, String token);
}

/// Default implementation, backed by [AppPreferences].
class PrefsTokenStore implements TVTokenStore {
  const PrefsTokenStore();

  @override
  Future<String?> read(String brand, String ipAddress) =>
      AppPreferences.loadToken(brand: brand, ipAddress: ipAddress);

  @override
  Future<void> write(String brand, String ipAddress, String token) =>
      AppPreferences.saveToken(
        brand: brand,
        ipAddress: ipAddress,
        token: token,
      );
}
