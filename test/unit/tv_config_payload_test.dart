import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/tv_config_fixtures.dart';

void main() {
  group('TVConfig.generatePayload — unresolved placeholders', () {
    final config = makeSamsungConfig();

    test('drops a key whose placeholder has no value', () {
      final payload = config.generatePayload(
        'launch_app',
        params: {'app_id': 'org.tizen.browser', 'action_type': 'DEEP_LINK'},
      );

      final data = payload['params']['data'] as Map<String, dynamic>;

      // The regression: metaTag used to ship the literal "{meta_tag}", which
      // made the TV reject the launch.
      expect(data.containsKey('metaTag'), isFalse);
      expect(jsonEncode(payload), isNot(contains('{meta_tag}')));
      expect(data['appId'], 'org.tizen.browser');
      expect(data['action_type'], 'DEEP_LINK');
    });

    test('drops a key whose placeholder is explicitly null', () {
      final payload = config.generatePayload(
        'launch_app',
        params: {
          'app_id': 'org.tizen.browser',
          'action_type': 'NATIVE_LAUNCH',
          'meta_tag': null,
        },
      );

      final data = payload['params']['data'] as Map<String, dynamic>;
      expect(data.containsKey('metaTag'), isFalse);
    });

    test('keeps a nested map value when the placeholder resolves', () {
      final payload = config.generatePayload(
        'launch_app',
        params: {
          'app_id': 'org.tizen.browser',
          'action_type': 'NATIVE_LAUNCH',
          'meta_tag': {'url': 'https://example.com'},
        },
      );

      final data = payload['params']['data'] as Map<String, dynamic>;
      expect(data['metaTag'], {'url': 'https://example.com'});
    });

    test('base64 placeholders encode their source value', () {
      final payload = config.generatePayload(
        'text_input',
        params: {'text': 'hola'},
      );

      final params = payload['params'] as Map<String, dynamic>;
      expect(params['Cmd'], 'hola');
      expect(params['DataOfCmd'], base64Encode(utf8.encode('hola')));
    });

    test('throws for a template the config does not declare', () {
      expect(
        () => config.generatePayload('does_not_exist', params: {}),
        throwsArgumentError,
      );
      expect(config.hasPayload('remote_key'), isTrue);
      expect(config.hasPayload('does_not_exist'), isFalse);
    });
  });

  group('ConnectionConfig.buildUri — pairing token', () {
    test('omits the token query when no token is stored', () {
      final uri = makeSamsungConfig().connection.buildUri(
        ipAddress: '192.168.1.50',
        appName: 'TotalMote',
      );

      expect(uri, isNot(contains('token=')));
      expect(uri, isNot(contains('{token_query}')));
      expect(uri, contains('name=${base64Encode(utf8.encode('TotalMote'))}'));
    });

    test('appends the token query when a token is stored', () {
      final uri = makeSamsungConfig().connection.buildUri(
        ipAddress: '192.168.1.50',
        appName: 'TotalMote',
        token: '12345678',
      );

      expect(uri, endsWith('&token=12345678'));
    });
  });

  group('RestConfig.buildUri', () {
    final rest = makeSamsungConfig().rest!;

    test('substitutes path parameters', () {
      expect(
        rest
            .buildUri(
              'launch_app',
              ipAddress: '192.168.1.50',
              params: {'app_id': '3201606009684'},
            )
            .toString(),
        'http://192.168.1.50:8001/api/v2/applications/3201606009684',
      );
    });

    test('returns null for an endpoint the config does not declare', () {
      expect(rest.buildUri('reboot', ipAddress: '192.168.1.50'), isNull);
    });
  });
}
