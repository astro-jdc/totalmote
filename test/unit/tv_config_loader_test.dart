import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/config/tv_config_loader.dart';

void main() {
  // Assets are read through rootBundle, which needs the test binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(TVConfigLoader.clearCache);

  test('every shipped YAML config parses', () async {
    final brands = await TVConfigLoader.getAvailableBrands();
    expect(brands, containsAll(['android_tv', 'lg_webos', 'samsung']));

    for (final brand in brands) {
      final config = await TVConfigLoader.loadConfig(brand);
      expect(config.brand, isNotEmpty, reason: '$brand has no brand name');
      expect(config.protocol, isNotEmpty, reason: '$brand has no protocol');
      expect(config.keys, isNotEmpty, reason: '$brand declares no keys');
    }
  });

  test('samsung config carries the handshake and REST wiring', () async {
    final config = await TVConfigLoader.loadConfig('samsung');

    expect(config.authentication.readyEvent, 'ms.channel.connect');
    expect(config.authentication.tokenField, 'data.token');
    expect(config.connection.uriTemplate, contains('{token_query}'));

    expect(config.rest, isNotNull);
    expect(
      config.rest!.buildUri('device_info', ipAddress: '10.0.0.5').toString(),
      'http://10.0.0.5:8001/api/v2/',
    );
    // VERIFIED launching over this endpoint on a 2022 QN65Q80BA with the
    // numeric Samsung content id.
    expect(
      config.rest!
          .buildUri(
            'launch_app',
            ipAddress: '10.0.0.5',
            params: {'app_id': '3201907018807'},
          )
          .toString(),
      'http://10.0.0.5:8001/api/v2/applications/3201907018807',
    );
  });
}
