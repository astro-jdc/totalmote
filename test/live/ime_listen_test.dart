@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/config/app_config.dart';
import 'package:totalmote/services/tv_rest_client.dart';
import 'package:web_socket_channel/io.dart';

import '../helpers/file_token_store.dart';
import '../helpers/shipped_config.dart';

/// Diagnostic listener: opens ONE control channel and prints every frame the
/// TV sends while you drive the TV with its own remote.
///
///   flutter test test/live/ime_listen_test.dart \
///     --dart-define=TV_IP=192.168.1.132 --dart-define=WATCH=90
///
/// What it is for: the Q80BA reports ImeSyncedSupport=true, so the TV should
/// announce when a text field takes focus (ms.remote.imeStart / imeUpdate /
/// imeEnd) and which app owns it. Comparing what arrives while the TV's own
/// search is open against what arrives inside Netflix or YouTube search tells
/// us whether the app-owned field is visible to us at all — which decides
/// whether a key-by-key strategy can ever work there.
///
/// Costs exactly one "Allow TotalMote to connect?" prompt, and only if the
/// stored token is not accepted.
const tvIp = String.fromEnvironment('TV_IP');
const watchSeconds = int.fromEnvironment('WATCH', defaultValue: 90);

void main() {
  // Deliberately NO TestWidgetsFlutterBinding: it stubs HttpClient so that
  // every request returns 400 and nothing reaches the network.
  requireRealNetworking();

  if (tvIp.isEmpty) {
    test(
      'IME listener (skipped — pass --dart-define=TV_IP=<address>)',
      () {},
      skip: 'No TV_IP supplied',
    );
    return;
  }

  test(
    'listen to the control channel',
    () async {
      final config = await loadShippedConfig('samsung');
      final tokens = FileTokenStore('.dart_tool/totalmote_live_tv_token.json');

      // Preflight over REST before anything that makes the TV ask the user to
      // allow the app: it proves the network is really reachable (the Flutter
      // test binding silently answers 400 to everything) and that the TV is on.
      final info = await TvRestClient(
        ignoreSslCert: config.connection.ignoreSslCert,
      ).get(config.rest!.buildUri('device_info', ipAddress: tvIp)!);
      if (info == null) {
        fail(
          'No REST answer from $tvIp. Either the TV is off, or HTTP is stubbed '
          'by the Flutter test binding. Nothing was sent to the TV.',
        );
      }
      final device = info['device'] as Map<String, dynamic>;
      stdout.writeln(
        '  preflight OK: ${device['name']} '
        '(imeSynced=${device['ImeSyncedSupport']})',
      );

      final token = await tokens.read(config.brand, tvIp);
      stdout.writeln(
        token == null
            ? '  no stored token — the TV will ask you to allow the app'
            : '  replaying stored token ${token.substring(0, 4)}...',
      );

      final uri = Uri.parse(
        config.connection.buildUri(
          ipAddress: tvIp,
          appName: AppConfig.appName,
          token: token,
        ),
      );

      final client = HttpClient()..badCertificateCallback = (_, _, _) => true;
      final channel = IOWebSocketChannel.connect(uri, customClient: client);
      await channel.ready;

      final clock = Stopwatch()..start();
      final events = <String, int>{};
      var frames = 0;

      stdout.writeln('''
  ── connected. Now, on the TV, with its own remote: ─────────────────
     1. open the TV's own search (the magnifier in Smart Hub) and type 2-3
        letters, then close it
     2. open Netflix, go to its search, type 2-3 letters
     3. open YouTube, go to its search, type 2-3 letters
     Watching for ${watchSeconds}s...
  ────────────────────────────────────────────────────────────────────''');

      final subscription = channel.stream.listen((raw) {
        frames++;
        final at = clock.elapsed.inMilliseconds;
        String event = 'unparsed';
        try {
          final decoded = jsonDecode(raw as String);
          if (decoded is Map && decoded['event'] != null) {
            event = decoded['event'].toString();
          }
        } catch (_) {}
        events[event] = (events[event] ?? 0) + 1;

        // Print the whole frame: the shape of an IME message is the thing we do
        // not know yet, so nothing gets filtered out here.
        stdout.writeln('  +${at}ms  $raw');
      });

      await Future.delayed(Duration(seconds: watchSeconds));
      await subscription.cancel();
      await channel.sink.close();

      stdout.writeln('  ── summary ─────────────────────────────────────────');
      stdout.writeln('  $frames frame(s)');
      for (final entry in events.entries) {
        stdout.writeln('    ${entry.value}x  ${entry.key}');
      }
      if (events.keys.any((e) => e.contains('ime'))) {
        stdout.writeln('  IME events ARRIVED — the TV reports focused fields.');
      } else {
        stdout.writeln(
          '  NO ime* events — this TV does not announce text '
          'fields on the remote channel.',
        );
      }
    },
    timeout: Timeout(Duration(seconds: watchSeconds + 60)),
  );
}
