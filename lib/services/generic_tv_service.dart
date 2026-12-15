import '../models/tv_config_model.dart';
import '../models/tv_device.dart';

abstract class GenericTVService {
  final TVConfig config;
  final String appName;

  Function(String)? onStatusChanged;
  Function(bool)? onConnectionChanged;

  GenericTVService(this.config, {required this.appName});

  bool get isConnected;

  Future<List<TVDevice>> scanForTVs(Function(String) onProgress);

  Future<void> connectToTV(String ipAddress, String tvName);

  void disconnect([String? message]);

  void sendKey(String key);

  /// Sends [text] through the TV's own input method. Only works where the TV
  /// itself owns the text field (its search, the browser) — inside Netflix,
  /// Disney+ and friends the app owns the field and never sees it.
  void sendText(String text);

  /// Types [text] one remote key at a time instead, which those apps do see.
  ///
  /// Pacing is the transport's job: implementations queue the keys so the TV
  /// does not drop them.
  void sendTextAsKeys(String text) {
    for (final character in text.split('')) {
      final key = keyNameForCharacter(character);
      if (key != null) sendKey(key);
    }
  }

  /// Maps a single character to the key name used in the `keys:` config.
  /// Returns null for characters no remote key can produce.
  static String? keyNameForCharacter(String character) {
    if (RegExp(r'^[0-9]$').hasMatch(character)) {
      return 'key_code:$character';
    }
    if (RegExp(r'^[a-zA-Z]$').hasMatch(character)) {
      return 'key_code:${character.toLowerCase()}';
    }
    return const {
      ' ': 'space',
      '.': 'period',
      '-': 'dash',
      '_': 'dash',
      '/': 'slash',
      ':': 'colon',
      ';': 'semicolon',
    }[character];
  }

  /// Async because some TVs launch apps over REST rather than the control
  /// socket, and the caller needs to know whether it worked.
  Future<void> openApp(String appId);

  Future<void> openBrowser({String? url});

  void dispose();
}
