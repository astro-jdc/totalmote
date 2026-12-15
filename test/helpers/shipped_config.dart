import 'dart:io';

import 'package:totalmote/models/tv_config_model.dart';
import 'package:yaml/yaml.dart';

/// Loads a shipped `assets/<brand>.yaml` straight from disk.
///
/// The app reads these through `rootBundle`, which needs
/// `TestWidgetsFlutterBinding` — and that binding installs a mock HTTP client
/// that answers 400 to everything and never touches the network. Live tests
/// need real sockets, so they must not initialise the binding, and therefore
/// cannot use rootBundle. The parsing below is the same `TVConfig.fromYaml`
/// the app uses, so the shipped config is still what gets exercised.
Future<TVConfig> loadShippedConfig(String brand) async {
  final file = File('assets/${brand.toLowerCase()}.yaml');
  if (!file.existsSync()) {
    throw StateError('No shipped config at ${file.absolute.path}');
  }
  return TVConfig.fromYaml(loadYaml(await file.readAsString()));
}

/// Fails loudly if the Flutter test binding has stubbed out networking.
///
/// Without this, a stray `TestWidgetsFlutterBinding.ensureInitialized()`
/// turns every live check into a confusing "HTTP 400" against a TV that was
/// never contacted.
void requireRealNetworking() {
  if (HttpOverrides.current != null) {
    throw StateError(
      'HTTP is stubbed by the Flutter test binding: every request would '
      'return 400 and nothing would reach the network. Remove any '
      'TestWidgetsFlutterBinding.ensureInitialized() from this live test.',
    );
  }
}
