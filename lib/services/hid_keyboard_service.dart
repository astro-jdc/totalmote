import 'dart:async';

import 'package:flutter/services.dart';

import 'hid_keycodes.dart';

/// A TV the phone has been paired with in the system Bluetooth settings.
class HidDevice {
  const HidDevice({required this.name, required this.address});

  final String name;
  final String address;

  @override
  String toString() => '$name ($address)';
}

/// How the phone's keyboard currently stands with the TV.
enum HidState {
  /// The phone has not offered itself as a keyboard yet.
  idle,

  /// Registered as a keyboard, but no TV has accepted it.
  registered,

  connecting,

  /// A TV is listening; keys sent now arrive as if typed on a real keyboard.
  connected,

  disconnected,
}

/// Lets the phone act as a Bluetooth keyboard for the TV.
///
/// This exists because Netflix, Disney+ and the like draw their own on-screen
/// keyboard and discard text sent over a TV's remote protocol — measured on a
/// Samsung QN65Q80BAPXPA, where neither letter key codes nor SendInputString
/// reach the Netflix search box, while both work in the TV's own search. A TV
/// cannot tell this apart from a keyboard plugged into its USB port.
///
/// Android only: iOS gives no application access to the HID device profile.
class HidKeyboardService {
  HidKeyboardService({MethodChannel? methodChannel, EventChannel? eventChannel})
    : _methods =
          methodChannel ??
          const MethodChannel('com.totalmote.app/hid_keyboard'),
      _events =
          eventChannel ??
          const EventChannel('com.totalmote.app/hid_keyboard_events');

  final MethodChannel _methods;
  final EventChannel _events;

  HidState _state = HidState.idle;
  HidState get state => _state;

  String? _connectedDevice;

  /// Name of the TV currently accepting keystrokes, if any.
  String? get connectedDevice => _connectedDevice;

  bool get isConnected => _state == HidState.connected;

  Stream<HidState>? _stateStream;

  /// Connection state as the platform reports it.
  Stream<HidState> get stateChanges {
    return _stateStream ??= _events.receiveBroadcastStream().map((event) {
      final map = (event as Map).cast<String, dynamic>();
      _connectedDevice = map['device'] as String?;
      _state = switch (map['state'] as String?) {
        'registered' => HidState.registered,
        'connecting' => HidState.connecting,
        'connected' => HidState.connected,
        'disconnecting' || 'disconnected' => HidState.disconnected,
        _ => HidState.idle,
      };
      return _state;
    }).asBroadcastStream();
  }

  /// Whether this phone can act as a keyboard at all (Android 9+ with
  /// Bluetooth). False on iOS and on older Android.
  Future<bool> isSupported() async {
    try {
      return await _methods.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> hasPermission() async {
    try {
      return await _methods.invokeMethod<bool>('hasPermission') ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> requestPermission() =>
      _methods.invokeMethod<void>('requestPermission');

  /// TVs already paired in the phone's Bluetooth settings. Pairing itself is
  /// left to the system: it needs a PIN shown on the TV, which an app cannot
  /// and should not try to handle.
  Future<List<HidDevice>> pairedDevices() async {
    final raw = await _methods.invokeMethod<List<Object?>>('pairedDevices');
    return (raw ?? [])
        .map((entry) => (entry! as Map).cast<String, dynamic>())
        .map(
          (map) => HidDevice(
            name: map['name'] as String? ?? '?',
            address: map['address'] as String? ?? '',
          ),
        )
        .toList();
  }

  /// Offers the phone to the system as a keyboard. Must succeed before
  /// [connect].
  Future<bool> register() async =>
      await _methods.invokeMethod<bool>('register') ?? false;

  Future<bool> connect(String address) async =>
      await _methods.invokeMethod<bool>('connect', {'address': address}) ??
      false;

  Future<void> disconnect() => _methods.invokeMethod<void>('disconnect');

  /// Types [text] on the TV. Returns how many characters actually went out —
  /// fewer than [text] has when a character has no key on a US layout, which
  /// is what a physical keyboard would also fail to produce.
  Future<int> sendText(String text) => _send(keysForText(text));

  /// Presses one named key, such as [hidKeyEnter] to submit a search.
  Future<int> tapKey(HidKey key) => _send([key]);

  Future<int> _send(List<HidKey> keys) async {
    if (keys.isEmpty) return 0;
    final payload = keys.map((key) => [key.modifiers, key.usage]).toList();
    return await _methods.invokeMethod<int>('sendKeys', {'keys': payload}) ?? 0;
  }
}
