@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/config/app_config.dart';
import 'package:web_socket_channel/io.dart';

import '../helpers/file_token_store.dart';
import '../helpers/shipped_config.dart';

/// Tries the `ms.application.start` launch method, which we had never sent.
///
///   flutter test test/live/app_start_probe_test.dart --dart-define=TV_IP=...
///       --dart-define=APP_ID=org.tizen.netflix-app
///
/// This is a different message from `ed.apps.launch` (which this TV ignores):
/// the ollo69/ha-samsungtv-smart client prefers it, so it may work where the
/// emit does not. The payload is theirs, verbatim: the tizen app id in both a
/// top-level `id` and `params.id`, over the control socket, no token.
const tvIp = String.fromEnvironment('TV_IP');
const appId = String.fromEnvironment(
  'APP_ID',
  defaultValue: 'org.tizen.netflix-app',
);

void main() {
  requireRealNetworking();

  if (tvIp.isEmpty) {
    test(
      'app start probe (skipped — pass --dart-define=TV_IP)',
      () {},
      skip: 'No TV_IP supplied',
    );
    return;
  }

  test('launch via ms.application.start', () async {
    final config = await loadShippedConfig('samsung');
    final tokens = FileTokenStore('.dart_tool/totalmote_live_tv_token.json');
    final token = await tokens.read(config.brand, tvIp);

    final client = HttpClient()..badCertificateCallback = (_, _, _) => true;
    final channel = IOWebSocketChannel.connect(
      Uri.parse(
        config.connection.buildUri(
          ipAddress: tvIp,
          appName: AppConfig.appName,
          token: token,
        ),
      ),
      customClient: client,
    );
    await channel.ready;

    channel.stream.listen((raw) {
      final text = raw as String;
      stdout.writeln(
        '  <- ${text.length > 300 ? '${text.substring(0, 300)}…' : text}',
      );
    });

    // Wait for the handshake before launching.
    await Future.delayed(const Duration(seconds: 3));

    final command = {
      'id': appId,
      'method': 'ms.application.start',
      'params': {'id': appId},
    };
    stdout.writeln('  -> ${jsonEncode(command)}');
    channel.sink.add(jsonEncode(command));

    // Also ask for its status the same way, which the client does too.
    await Future.delayed(const Duration(seconds: 2));
    final status = {
      'id': appId,
      'method': 'ms.application.get',
      'params': {'id': appId},
    };
    stdout.writeln('  -> ${jsonEncode(status)}');
    channel.sink.add(jsonEncode(status));

    await Future.delayed(const Duration(seconds: 6));
    await channel.sink.close();
    stdout.writeln('  done — check DIAL and the screen');
  }, timeout: const Timeout(Duration(seconds: 30)));
}
