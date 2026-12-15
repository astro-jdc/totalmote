import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/services/hid_keyboard_service.dart';
import 'package:totalmote/services/hid_keycodes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.totalmote.app/hid_keyboard');
  final calls = <MethodCall>[];
  Object? reply;
  Object? Function(MethodCall)? handler;

  late HidKeyboardService service;

  setUp(() {
    calls.clear();
    reply = null;
    handler = null;
    service = HidKeyboardService();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (handler != null) return handler!(call);
          return reply;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('sendText', () {
    test('sends one [modifiers, usage] pair per character', () async {
      reply = 4;

      expect(await service.sendText('casa'), 4);

      expect(calls.single.method, 'sendKeys');
      final keys = (calls.single.arguments as Map)['keys'] as List;
      expect(keys, [
        [0, keyForCharacter('c')!.usage],
        [0, keyForCharacter('a')!.usage],
        [0, keyForCharacter('s')!.usage],
        [0, keyForCharacter('a')!.usage],
      ]);
    });

    test('marks shift on the characters that need it', () async {
      reply = 2;

      await service.sendText('Hi');

      final keys = (calls.single.arguments as Map)['keys'] as List;
      expect(keys.first, [hidModifierShift, keyForCharacter('h')!.usage]);
      expect(keys.last, [0, keyForCharacter('i')!.usage]);
    });

    test('does not reach the platform when nothing is typeable', () async {
      expect(await service.sendText('€'), 0);
      expect(await service.sendText(''), 0);
      expect(calls, isEmpty);
    });

    test('reports how many characters the platform actually sent', () async {
      // The native side stops early if the link drops mid-word; the caller
      // needs to know the search box holds only part of the text.
      reply = 2;
      expect(await service.sendText('casa'), 2);
    });
  });

  test('tapKey sends a single key', () async {
    reply = 1;

    await service.tapKey(hidKeyEnter);

    final keys = (calls.single.arguments as Map)['keys'] as List;
    expect(keys, [
      [0, hidKeyEnter.usage],
    ]);
  });

  group('isSupported', () {
    test('is false when the platform side is missing, as on iOS', () async {
      handler = (_) => throw MissingPluginException();
      expect(await service.isSupported(), isFalse);
    });

    test('is false when the platform refuses rather than crashing', () async {
      handler = (_) => throw PlatformException(code: 'unsupported');
      expect(await service.isSupported(), isFalse);
    });

    test('passes the platform answer through', () async {
      reply = true;
      expect(await service.isSupported(), isTrue);
    });
  });

  test('pairedDevices parses what the platform lists', () async {
    reply = [
      {'name': 'Samsung Q80BA', 'address': 'AA:BB:CC:DD:EE:FF'},
      {'address': '11:22:33:44:55:66'},
    ];

    final devices = await service.pairedDevices();

    expect(devices.first.name, 'Samsung Q80BA');
    expect(devices.first.address, 'AA:BB:CC:DD:EE:FF');
    expect(devices.last.name, '?', reason: 'a nameless device still shows up');
  });

  test('connect passes the address the user picked', () async {
    reply = true;

    expect(await service.connect('AA:BB:CC:DD:EE:FF'), isTrue);
    expect(calls.single.arguments, {'address': 'AA:BB:CC:DD:EE:FF'});
  });

  test('starts idle and not connected', () {
    expect(service.state, HidState.idle);
    expect(service.isConnected, isFalse);
    expect(service.connectedDevice, isNull);
  });
}
