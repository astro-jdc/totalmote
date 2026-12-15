@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/config/app_config.dart';
import 'package:web_socket_channel/io.dart';

import '../helpers/file_token_store.dart';
import '../helpers/shipped_config.dart';

/// Asks the TV for its installed applications.
///
///   flutter test test/live/installed_apps_probe_test.dart --dart-define=TV_IP=...
///
/// Two things at once. If the TV answers at all, the control channel is not
/// write-only after all and it can reply to requests — the IME listener only
/// proved it volunteers nothing. And the reply carries the real application
/// ids, which would explain a launch that silently does nothing: the ids in
/// assets/samsung.yaml are from a different firmware generation.
const tvIp = String.fromEnvironment('TV_IP');

void main() {
  requireRealNetworking();

  if (tvIp.isEmpty) {
    test(
      'installed apps probe (skipped — pass --dart-define=TV_IP)',
      () {},
      skip: 'No TV_IP supplied',
    );
    return;
  }

  test(
    'ask the TV for its installed apps',
    () async {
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

      final frames = <String>[];
      final subscription = channel.stream.listen((raw) {
        frames.add(raw as String);
        stdout.writeln(
          '  <- ${raw.length > 400 ? '${raw.substring(0, 400)}…' : raw}',
        );
      });

      // Wait for the handshake before asking for anything.
      await Future.delayed(const Duration(seconds: 3));

      for (final request in [
        // The template already in the shipped config.
        config.generatePayload('get_app_info', params: {}),
        // The same event with no data at all, in case the empty map is the
        // reason it is ignored.
        {
          'method': 'ms.channel.emit',
          'params': {'event': 'ed.installedApp.get', 'to': 'host'},
        },
      ]) {
        stdout.writeln('  -> ${jsonEncode(request)}');
        channel.sink.add(jsonEncode(request));
        await Future.delayed(const Duration(seconds: 6));
      }

      await subscription.cancel();
      await channel.sink.close();

      stdout.writeln('  ── ${frames.length} frame(s) total ──');
      final listed = frames.where((f) => f.contains('installedApp')).toList();
      stdout.writeln(
        listed.isEmpty
            ? '  The TV never answered ed.installedApp.get.'
            : '  App list received: ${listed.length} frame(s)',
      );
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
