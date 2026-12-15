@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/config/app_config.dart';
import 'package:totalmote/services/ws_tv_service.dart';

import '../helpers/file_token_store.dart';
import '../helpers/shipped_config.dart';

/// Sends an arbitrary key sequence to the TV, for mapping the Smart Hub.
///
///   flutter test test/live/navigate_probe_test.dart \
///     --dart-define=TV_IP=192.168.1.132 \
///     --dart-define=KEYS=home,left,left,left,left,left,left,up,up,up,up,up,up
///
/// Why: no programmatic launch path exists on 2022 firmware (REST 404,
/// ed.apps.launch ignored, ed.installedApp.get unanswered, DIAL POST 403, app
/// key codes inert), so reaching an app means driving the on-screen UI. Focus
/// clamps at the edges, so pressing left and up enough times gives a
/// deterministic origin to count steps from — this tool is how that origin and
/// the step counts get mapped, with a human reading the screen.
///
/// Keys are config key names ('home', 'left', 'enter', 'key_code:a'), comma
/// separated. Pacing comes from send_delay_ms in the config.
const tvIp = String.fromEnvironment('TV_IP');
const keys = String.fromEnvironment('KEYS');

/// Optional text to deliver with SendInputString after the key sequence, to
/// test whether a field accepts the TV's own text input.
const text = String.fromEnvironment('TEXT');

/// Extra milliseconds between keys, on top of send_delay_ms, so the TV's
/// animations can settle while a human watches.
const stepMs = int.fromEnvironment('STEP_MS', defaultValue: 700);

void main() {
  requireRealNetworking();

  if (tvIp.isEmpty || (keys.isEmpty && text.isEmpty)) {
    test(
      'navigate probe (skipped — pass TV_IP and KEYS)',
      () {},
      skip: 'No TV_IP / KEYS / TEXT supplied',
    );
    return;
  }

  test('send a key sequence', () async {
    final config = await loadShippedConfig('samsung');
    final service = WSTVService(
      config,
      appName: AppConfig.appName,
      tokenStore: FileTokenStore('.dart_tool/totalmote_live_tv_token.json'),
    );
    addTearDown(service.dispose);

    await service.connectToTV(tvIp, 'Navigate probe');
    for (var i = 0; i < 50 && !service.isConnected; i++) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    expect(service.isConnected, isTrue, reason: 'Could not reach the TV');

    final sequence = keys
        .split(',')
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty);
    for (final key in sequence) {
      final resolved = config.getKeyCode(key);
      if (resolved == null) {
        stdout.writeln('  SKIPPED "$key" — not in the Samsung key map');
        continue;
      }
      stdout.writeln('  -> $key ($resolved)');
      service.sendKey(key);
      await Future.delayed(Duration(milliseconds: stepMs));
    }

    if (text.isNotEmpty) {
      stdout.writeln('  -> SendInputString "$text"');
      service.sendText(text);
      await Future.delayed(const Duration(seconds: 3));
    }

    expect(service.isConnected, isTrue);
    stdout.writeln('  done — LOOK AT THE SCREEN and report what has focus');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
