@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/config/app_config.dart';
import 'package:totalmote/models/tv_config_model.dart';
import 'package:totalmote/services/tv_rest_client.dart';
import 'package:totalmote/services/ws_tv_service.dart';

import '../helpers/file_token_store.dart';
import '../helpers/shipped_config.dart';

/// Live check against a real Samsung TV on the network.
///
/// Skipped unless an IP is supplied, so `flutter test` and CI stay offline:
///
///   flutter test test/live/real_tv_test.dart --dart-define=TV_IP=192.168.1.132
///
/// It drives the SHIPPED assets/samsung.yaml through the real WSTVService —
/// the same code path the app uses — so it verifies the config too, not just
/// the Dart. The first run makes the TV show its pairing prompt: accept it on
/// screen and the test continues; every later run must connect silently.
const tvIp = String.fromEnvironment('TV_IP');

/// Set to false to skip the steps that visibly change the TV.
const runSideEffects = bool.fromEnvironment(
  'TV_SIDE_EFFECTS',
  defaultValue: true,
);

/// App launched by the side-effect step.
const launchApp = String.fromEnvironment('TV_APP', defaultValue: 'netflix');

void main() {
  // Deliberately NO TestWidgetsFlutterBinding: it stubs HttpClient so that
  // every request returns 400 and nothing reaches the network.
  requireRealNetworking();

  if (tvIp.isEmpty) {
    test(
      'live TV checks (skipped — pass --dart-define=TV_IP=<address>)',
      () {},
      skip: 'No TV_IP supplied',
    );
    return;
  }

  late TVConfig config;
  late FileTokenStore tokens;
  final services = <WSTVService>[];

  /// The one shared connection. Each extra connect makes the TV ask the user
  /// to allow the app again, so the suite opens exactly two: this one, and
  /// the second one whose whole point is proving the token suppresses it.
  WSTVService? shared;

  /// Milliseconds the last successful handshake took. A connection the TV
  /// accepts from a stored token lands in well under a second; anything
  /// measured in seconds means a human pressed Allow on screen.
  var lastConnectMs = 0;

  WSTVService newService() {
    final service = WSTVService(
      config,
      appName: AppConfig.appName,
      tokenStore: tokens,
    );
    services.add(service);
    return service;
  }

  /// Connects, retrying while the pairing prompt sits unanswered on the TV.
  Future<WSTVService> connect({int attempts = 4}) async {
    for (var attempt = 1; attempt <= attempts; attempt++) {
      final stopwatch = Stopwatch()..start();
      final service = newService();
      final statuses = <String>[];
      service.onStatusChanged = statuses.add;

      await service.connectToTV(tvIp, 'Live TV');

      // Wait for the handshake, which only lands once the user approves.
      final deadline = DateTime.now().add(
        Duration(seconds: config.connection.timeoutSeconds + 2),
      );
      while (!service.isConnected && DateTime.now().isBefore(deadline)) {
        await Future.delayed(const Duration(milliseconds: 200));
      }

      if (service.isConnected) {
        lastConnectMs = stopwatch.elapsedMilliseconds;
        return service;
      }

      stdout.writeln(
        '  attempt $attempt/$attempts did not connect '
        '(${statuses.isEmpty ? 'no status' : statuses.last}).\n'
        '  -> If the TV shows "Allow TotalMote to connect?", accept it now.',
      );
      service.dispose();
    }
    fail(
      'Could not connect to $tvIp. Approve the prompt on the TV and re-run.',
    );
  }

  setUpAll(() async {
    config = await loadShippedConfig('samsung');
    tokens = FileTokenStore('.dart_tool/totalmote_live_tv_token.json');
  });

  /// Opens the shared connection on first use.
  Future<WSTVService> session() async => shared ??= await connect();

  tearDownAll(() {
    for (final service in services) {
      service.dispose();
    }
  });

  test('the TV answers the REST device endpoint', () async {
    final uri = config.rest!.buildUri('device_info', ipAddress: tvIp)!;
    final info = await TvRestClient(
      ignoreSslCert: config.connection.ignoreSslCert,
    ).get(uri);

    expect(info, isNotNull, reason: 'No answer from $uri — is the TV on?');

    final device = info!['device'] as Map<String, dynamic>;
    stdout.writeln('  TV: ${device['name']} (${device['modelName']})');
    stdout.writeln(
      '  power=${device['PowerState']} '
      'tokenAuth=${device['TokenAuthSupport']} '
      'imeSynced=${device['ImeSyncedSupport']}',
    );

    expect(device['PowerState'], 'on', reason: 'Turn the TV on first');
  });

  test('connects over the shipped config and stores a pairing token', () async {
    final service = await session();

    expect(service.isConnected, isTrue);

    final stored = await tokens.read(config.brand, tvIp);
    expect(
      stored,
      isNotNull,
      reason: 'TokenAuthSupport is true, so the TV should have sent a token',
    );
    stdout.writeln('  token stored: ${stored!.substring(0, 4)}...');
  });

  test('reconnects silently, replaying the stored token', () async {
    final before = await tokens.read(config.brand, tvIp);
    expect(before, isNotNull, reason: 'Run the previous test first');

    // Close the shared session and open it again. With a token the TV honours
    // there must be no prompt, so this is the one deliberate second connect.
    shared?.disconnect();
    shared = null;
    await Future.delayed(const Duration(milliseconds: 500));

    final service = await session();

    expect(service.isConnected, isTrue);
    stdout.writeln(
      '  reconnected in ${lastConnectMs}ms — under ~1500ms means the TV '
      'accepted the token without asking again',
    );
    expect(
      lastConnectMs,
      lessThan(1500),
      reason: 'The TV prompted again, so the stored token was not honoured',
    );
  });

  test('a key press reaches the TV', () async {
    final service = await session();

    // Volume up then down, so the TV ends exactly where it started.
    service.sendKey('volume_up');
    await Future.delayed(const Duration(milliseconds: 600));
    service.sendKey('volume_down');
    await Future.delayed(const Duration(milliseconds: 600));

    // The TV does not acknowledge keys; staying connected is the signal that
    // it accepted the payload rather than closing the channel on a bad one.
    expect(service.isConnected, isTrue);
    stdout.writeln('  sent volume_up + volume_down, channel still open');
  }, skip: runSideEffects ? null : 'TV_SIDE_EFFECTS=false');

  test('launches an app', () async {
    final service = await session();
    final appId = config.getKeyCode(launchApp)!;

    // Ask the TV itself whether the app is up, over DIAL on port 8080, which
    // reports real running/stopped state with a plain GET. 'YouTube' and
    // 'Netflix' are the names DIAL registers.
    final dialName = launchApp == 'youtube' ? 'YouTube' : 'Netflix';
    expect(
      await dialState(dialName),
      'stopped',
      reason: 'start from a known state; close $dialName on the TV first',
    );

    await service.openApp(launchApp);

    // Poll DIAL rather than sleeping a fixed time; the app takes a few seconds.
    var state = 'stopped';
    for (var i = 0; i < 15 && state != 'running'; i++) {
      await Future.delayed(const Duration(seconds: 1));
      state = await dialState(dialName) ?? 'unknown';
    }

    expect(service.isConnected, isTrue);
    expect(
      state,
      'running',
      reason: 'openApp($launchApp) -> id $appId should launch it over REST',
    );
    stdout.writeln('  $dialName launched via REST (id $appId), DIAL: running');
  }, skip: runSideEffects ? null : 'TV_SIDE_EFFECTS=false');
}

/// The DIAL-reported state of [app] ('running' / 'stopped'), or null.
Future<String?> dialState(String app) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final request = await client.getUrl(
      Uri.parse('http://$tvIp:8080/ws/app/${Uri.encodeComponent(app)}'),
    );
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
