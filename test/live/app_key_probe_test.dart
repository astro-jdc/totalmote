@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/config/app_config.dart';
import 'package:totalmote/services/ws_tv_service.dart';

import '../helpers/file_token_store.dart';
import '../helpers/shipped_config.dart';

/// Finds which remote key codes actually open an app on this TV.
///
///   flutter test test/live/app_key_probe_test.dart --dart-define=TV_IP=...
///
/// Needed because every programmatic launch path is closed on 2022 firmware:
/// REST /api/v2/applications answers 404, the WebSocket ed.apps.launch event
/// does nothing, and DIAL refuses POST with 403. Samsung remotes do carry
/// dedicated app buttons, and this TV accepts undocumented key codes (the
/// letter keys are undocumented too), so the buttons are worth probing.
///
/// The oracle is DIAL on port 8080, which reports real app state over a plain
/// GET: a `state` element reading `running` or `stopped`.
const tvIp = String.fromEnvironment('TV_IP');

/// Key codes to try: `key_code:netflix` resolves to `KEY_NETFLIX`.
/// Kept deliberately short and app-related: each one is a real button press on
/// someone's TV, so nothing here should be able to change inputs or power.
const candidates = <String>[
  'netflix',
  'amazon',
  'disneyplus',
  'apps',
  'app_list',
];

/// DIAL names to watch, in the order they are reported.
const watched = <String>['Netflix', 'YouTube', 'Prime Video', 'Disney+'];

Future<String?> dialState(String app) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final uri = Uri.parse(
      'http://$tvIp:8080/ws/app/${Uri.encodeComponent(app)}',
    );
    final request = await client.getUrl(uri);
    final response = await request.close();
    if (response.statusCode != 200) return null;
    final body = await response
        .transform(const SystemEncoding().decoder)
        .join();
    return RegExp(r'<state>(\w+)</state>').firstMatch(body)?.group(1);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

Future<Map<String, String?>> snapshot() async {
  final states = <String, String?>{};
  for (final app in watched) {
    states[app] = await dialState(app);
  }
  return states;
}

void main() {
  requireRealNetworking();

  if (tvIp.isEmpty) {
    test(
      'app key probe (skipped — pass --dart-define=TV_IP=<address>)',
      () {},
      skip: 'No TV_IP supplied',
    );
    return;
  }

  test('which key codes open an app', () async {
    final config = await loadShippedConfig('samsung');
    final tokens = FileTokenStore('.dart_tool/totalmote_live_tv_token.json');
    final service = WSTVService(
      config,
      appName: AppConfig.appName,
      tokenStore: tokens,
    );
    addTearDown(service.dispose);

    await service.connectToTV(tvIp, 'Key probe');
    for (var i = 0; i < 50 && !service.isConnected; i++) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    expect(service.isConnected, isTrue, reason: 'Could not reach the TV');

    final before = await snapshot();
    stdout.writeln('  baseline: $before');
    stdout.writeln('  ── probing ${candidates.length} key code(s) ──');

    final results = <String, String>{};

    for (final candidate in candidates) {
      final keyCode = config.getKeyCode('key_code:$candidate');
      service.sendKey('key_code:$candidate');
      await Future.delayed(const Duration(seconds: 6));

      final after = await snapshot();
      final changed = <String>[];
      for (final app in watched) {
        if (before[app] != after[app] && after[app] != null) {
          changed.add('$app ${before[app]} -> ${after[app]}');
        }
      }

      results[keyCode!] = changed.isEmpty ? 'no change' : changed.join(', ');
      stdout.writeln('  $keyCode -> ${results[keyCode]}');

      // Back to a neutral screen before the next candidate.
      service.sendKey('home');
      await Future.delayed(const Duration(seconds: 3));
    }

    stdout.writeln('  ── summary ──');
    results.forEach((key, outcome) => stdout.writeln('    $key: $outcome'));
    final working = results.entries.where((e) => e.value != 'no change');
    stdout.writeln(
      working.isEmpty
          ? '  NO key code opened an app — the apps card cannot work this way.'
          : '  WORKING: ${working.map((e) => e.key).join(', ')}',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
