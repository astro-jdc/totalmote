import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/models/tv_config_model.dart';
import 'package:totalmote/services/ws_tv_service.dart';

import '../helpers/fake_samsung_tv.dart';
import '../helpers/tv_config_fixtures.dart';

void main() {
  late FakeSamsungTV tv;
  late InMemoryTokenStore tokens;
  WSTVService? service;

  /// Config pointing at the fake TV. One server answers both the control
  /// channel and the REST API, so both ports are the same.
  TVConfig configFor(
    FakeSamsungTV tv, {
    int timeoutSeconds = 5,
    int sendDelayMs = 0,
  }) {
    return makeSamsungConfig(
      wsProtocol: 'ws',
      port: tv.port,
      restPort: tv.port,
      timeoutSeconds: timeoutSeconds,
      sendDelayMs: sendDelayMs,
      extraKeys: const {
        'browser': 'org.tizen.browser',
        'netflix': 'org.tizen.netflix-app',
      },
    );
  }

  WSTVService buildService(TVConfig config) {
    final s = WSTVService(config, appName: 'TotalMote', tokenStore: tokens);
    service = s;
    return s;
  }

  setUp(() async {
    tv = FakeSamsungTV();
    tokens = InMemoryTokenStore();
    await tv.start();
  });

  tearDown(() async {
    service?.dispose();
    service = null;
    await tv.stop();
  });

  group('handshake', () {
    test('stays disconnected until the TV accepts, then connects', () async {
      tv.handshake = FakeTvHandshake.silent;
      final s = buildService(configFor(tv));

      final statuses = <String>[];
      s.onStatusChanged = statuses.add;

      await s.connectToTV(tv.host, 'Fake TV');

      // Socket is open, but the TV has not accepted — commands must not fly.
      expect(s.isConnected, isFalse);
      expect(statuses.last, contains('Waiting for the TV'));

      tv.send({
        'event': 'ms.channel.connect',
        'data': {'token': 'abc123'},
      });
      await _settle();

      expect(s.isConnected, isTrue);
      expect(statuses.last, contains('Connected'));
    });

    test(
      'a rejected pairing reports the rejection and stays disconnected',
      () async {
        tv.handshake = FakeTvHandshake.reject;
        final s = buildService(configFor(tv));

        final statuses = <String>[];
        s.onStatusChanged = statuses.add;

        await s.connectToTV(tv.host, 'Fake TV');
        await _settle();

        expect(s.isConnected, isFalse);
        expect(statuses.last, contains('rejected'));
      },
    );

    test('an unanswered prompt is reported as such', () async {
      tv.handshake = FakeTvHandshake.promptIgnored;
      final s = buildService(configFor(tv));

      final statuses = <String>[];
      s.onStatusChanged = statuses.add;

      await s.connectToTV(tv.host, 'Fake TV');
      await _settle();

      expect(s.isConnected, isFalse);
      expect(statuses.last, contains('Nobody accepted'));
    });

    test('gives up when the TV never answers', () async {
      tv.handshake = FakeTvHandshake.silent;
      final s = buildService(configFor(tv, timeoutSeconds: 1));

      final statuses = <String>[];
      s.onStatusChanged = statuses.add;

      await s.connectToTV(tv.host, 'Fake TV');
      expect(s.isConnected, isFalse);

      await Future.delayed(const Duration(milliseconds: 1300));

      expect(s.isConnected, isFalse);
      expect(statuses.last, contains('never accepted'));
    });
  });

  group('pairing token', () {
    test('is stored from the handshake', () async {
      tv.token = 'token-from-tv';
      final s = buildService(configFor(tv));

      await s.connectToTV(tv.host, 'Fake TV');
      await _settle();

      expect(s.isConnected, isTrue);
      expect(tokens.tokens['Samsung@${tv.host}'], 'token-from-tv');
      // First connection carries no token — the TV had not paired yet.
      expect(tv.connections.first.queryParameters['token'], isNull);
    });

    test('is replayed on the next connection', () async {
      tv.token = 'token-from-tv';
      final first = buildService(configFor(tv));
      await first.connectToTV(tv.host, 'Fake TV');
      await _settle();
      first.disconnect();

      final second = buildService(configFor(tv));
      await second.connectToTV(tv.host, 'Fake TV');
      await _settle();

      expect(tv.connections.length, 2);
      expect(tv.connections.last.queryParameters['token'], 'token-from-tv');
    });

    test('a TV that sends no token still connects', () async {
      tv.handshake = FakeTvHandshake.acceptWithoutToken;
      final s = buildService(configFor(tv));

      await s.connectToTV(tv.host, 'Fake TV');
      await _settle();

      expect(s.isConnected, isTrue);
      expect(tokens.tokens, isEmpty);
    });
  });

  group('commands', () {
    late WSTVService s;

    setUp(() async {
      s = buildService(configFor(tv));
      await s.connectToTV(tv.host, 'Fake TV');
      await _settle();
      expect(s.isConnected, isTrue);
    });

    test('a key press arrives as the documented remote payload', () async {
      s.sendKey('volume_up');
      await _settle();

      expect(tv.payloads, hasLength(1));
      expect(tv.payloads.single, {
        'method': 'ms.remote.control',
        'params': {
          'Cmd': 'Click',
          'DataOfCmd': 'KEY_VOLUP',
          'Option': 'false',
          'TypeOfRemote': 'SendRemoteKey',
        },
      });
    });

    test('an unknown key sends nothing and says so', () async {
      final statuses = <String>[];
      s.onStatusChanged = statuses.add;

      s.sendKey('ejector_seat');
      await _settle();

      expect(tv.payloads, isEmpty);
      expect(statuses.last, contains('not supported'));
    });

    test('commands sent before the handshake are never delivered', () async {
      // A fresh service whose TV stays silent.
      tv.handshake = FakeTvHandshake.silent;
      final pending = WSTVService(
        configFor(tv),
        appName: 'TotalMote',
        tokenStore: tokens,
      );
      addTearDown(pending.dispose);

      await pending.connectToTV(tv.host, 'Fake TV');
      final before = tv.payloads.length;
      pending.sendKey('volume_up');
      await _settle();

      expect(tv.payloads.length, before);
    });

    test('typing key by key delivers every letter, in order', () async {
      s.sendTextAsKeys('hola 7');
      await _settle();

      expect(tv.payloads.map((p) => p['params']['DataOfCmd']).toList(), [
        'KEY_H',
        'KEY_O',
        'KEY_L',
        'KEY_A',
        'KEY_SPACE',
        'KEY_7',
      ]);
    });

    test('a paced queue still delivers every letter, in order', () async {
      final paced = WSTVService(
        configFor(tv, sendDelayMs: 20),
        appName: 'TotalMote',
        tokenStore: tokens,
      );
      addTearDown(paced.dispose);

      await paced.connectToTV(tv.host, 'Fake TV');
      await _settle();

      paced.sendTextAsKeys('abc');
      await Future.delayed(const Duration(milliseconds: 200));

      expect(tv.payloads.map((p) => p['params']['DataOfCmd']).toList(), [
        'KEY_A',
        'KEY_B',
        'KEY_C',
      ]);
    });

    test('text input goes out base64 encoded for the TV IME', () async {
      s.sendText('hola');
      await _settle();

      expect(tv.payloads.single['params']['TypeOfRemote'], 'SendInputString');
      expect(tv.payloads.single['params']['DataOfCmd'], 'aG9sYQ==');
    });
  });

  group('app launching', () {
    late WSTVService s;

    setUp(() async {
      s = buildService(configFor(tv));
      await s.connectToTV(tv.host, 'Fake TV');
      await _settle();
    });

    test('is refused when the TV cannot launch apps', () async {
      // The shipped Samsung config sets supports_apps: false because every
      // launch path is closed on 2022 firmware; the app must say so instead of
      // silently doing nothing.
      final unable = WSTVService(
        makeSamsungConfig(
          wsProtocol: 'ws',
          port: tv.port,
          restPort: tv.port,
          supportsApps: false,
          extraKeys: const {'netflix': 'org.tizen.netflix-app'},
        ),
        appName: 'TotalMote',
        tokenStore: tokens,
      );
      addTearDown(unable.dispose);

      final statuses = <String>[];
      unable.onStatusChanged = statuses.add;
      await unable.connectToTV(tv.host, 'Fake TV');
      await _settle();

      await unable.openApp('netflix');
      await _settle();

      expect(tv.launchedApps, isEmpty);
      expect(tv.payloads, isEmpty);
      expect(statuses.last, contains('cannot launch apps'));
    });

    test('goes over REST, not the control channel', () async {
      await s.openApp('netflix');

      expect(tv.launchedApps, ['org.tizen.netflix-app']);
      expect(tv.payloads, isEmpty);
    });

    test('falls back to the control channel when REST refuses', () async {
      tv.failAppLaunch = true;

      await s.openApp('netflix');
      await _settle();

      expect(tv.payloads, hasLength(1));
      final data = tv.payloads.single['params']['data'] as Map;
      expect(data['appId'], 'org.tizen.netflix-app');
      // The regression that broke app launching.
      expect(data.containsKey('metaTag'), isFalse);
    });

    test('the browser with a URL carries the metaTag', () async {
      await s.openBrowser(url: 'https://example.com');
      await _settle();

      final data = tv.payloads.single['params']['data'] as Map;
      expect(data['action_type'], 'NATIVE_LAUNCH');
      expect(data['metaTag'], {'url': 'https://example.com'});
    });

    test('the browser without a URL is a plain REST launch', () async {
      await s.openBrowser();

      expect(tv.launchedApps, ['org.tizen.browser']);
      expect(tv.payloads, isEmpty);
    });
  });

  group('connection loss', () {
    test('a TV that goes away reports a disconnect', () async {
      final s = buildService(configFor(tv));
      final connections = <bool>[];
      s.onConnectionChanged = connections.add;

      await s.connectToTV(tv.host, 'Fake TV');
      await _settle();
      expect(connections.last, isTrue);

      await tv.dropConnection();
      await _settle();

      expect(s.isConnected, isFalse);
      expect(connections.last, isFalse);
    });
  });
}

/// Lets queued socket traffic reach the other end.
Future<void> _settle() => Future.delayed(const Duration(milliseconds: 80));
