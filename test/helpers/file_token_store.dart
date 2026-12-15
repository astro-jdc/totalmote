import 'dart:convert';
import 'dart:io';

import 'package:totalmote/services/tv_token_store.dart';

/// Token store backed by a JSON file, for the live TV test.
///
/// Keeping the token on disk across runs is the point: the first run makes the
/// TV show its pairing prompt, every run after it must connect silently.
class FileTokenStore implements TVTokenStore {
  FileTokenStore(this.path);

  final String path;

  Map<String, String> get _tokens {
    final file = File(path);
    if (!file.existsSync()) return {};
    final decoded = jsonDecode(file.readAsStringSync());
    return Map<String, String>.from(decoded as Map);
  }

  @override
  Future<String?> read(String brand, String ipAddress) async =>
      _tokens['$brand@$ipAddress'];

  @override
  Future<void> write(String brand, String ipAddress, String token) async {
    final tokens = _tokens..['$brand@$ipAddress'] = token;
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(tokens));
  }
}
