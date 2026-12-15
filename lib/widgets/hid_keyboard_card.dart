import 'dart:async';

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/hid_keyboard_service.dart';
import '../services/hid_keycodes.dart';
import 'remote_card.dart';

/// Types into apps that ignore the TV's remote protocol.
///
/// Netflix, Disney+ and the like draw their own on-screen keyboard and discard
/// text sent as remote commands — measured, not assumed. Pairing the phone as
/// a Bluetooth keyboard is the only way in, because the TV cannot tell it from
/// a keyboard plugged into its USB port.
class HidKeyboardCard extends StatefulWidget {
  const HidKeyboardCard({super.key, this.service});

  /// Injectable for tests; defaults to the real platform channel.
  final HidKeyboardService? service;

  @override
  State<HidKeyboardCard> createState() => _HidKeyboardCardState();
}

class _HidKeyboardCardState extends State<HidKeyboardCard> {
  late final HidKeyboardService _hid = widget.service ?? HidKeyboardService();
  final TextEditingController _text = TextEditingController();

  StreamSubscription<HidState>? _states;
  bool _supported = false;
  bool _checked = false;
  bool _busy = false;
  List<HidDevice> _devices = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  @override
  void dispose() {
    _states?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final supported = await _hid.isSupported();
    if (!mounted) return;
    setState(() {
      _supported = supported;
      _checked = true;
    });
    // Only now subscribe: on a platform without the native channel (Linux,
    // web, iOS) listening to the event stream throws MissingPluginException.
    if (supported) {
      _states = _hid.stateChanges.listen((_) {
        if (mounted) setState(() {});
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enable() => _run(() async {
    if (!await _hid.hasPermission()) {
      await _hid.requestPermission();
      if (!await _hid.hasPermission()) {
        throw 'Bluetooth permission is needed to act as a keyboard';
      }
    }
    await _hid.register();
    final devices = await _hid.pairedDevices();
    if (mounted) setState(() => _devices = devices);
  });

  Future<void> _connect(HidDevice device) =>
      _run(() => _hid.connect(device.address));

  Future<void> _send({bool submit = false}) => _run(() async {
    final text = _text.text;
    if (text.isEmpty) return;
    final sent = await _hid.sendText(text);
    if (submit) await _hid.tapKey(hidKeyEnter);
    if (!mounted) return;
    if (sent < text.length) {
      setState(
        () => _error =
            'Only $sent of ${text.length} characters could be typed — '
            'a US keyboard has no key for the rest',
      );
    }
    _text.clear();
  });

  @override
  Widget build(BuildContext context) {
    if (!_checked) {
      return const RemoteCard(
        title: 'Bluetooth keyboard',
        children: [SizedBox(height: 4), LinearProgressIndicator()],
      );
    }

    if (!_supported) {
      return const RemoteCard(
        title: 'Bluetooth keyboard',
        children: [
          Text(
            'This phone cannot act as a Bluetooth keyboard. It needs '
            'Android 9 or newer; iOS gives apps no access to the keyboard '
            'profile at all.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ],
      );
    }

    return RemoteCard(
      title: 'Bluetooth keyboard',
      children: [
        Text(
          _hid.isConnected
              ? 'Typing on ${_hid.connectedDevice ?? 'the TV'} — this reaches '
                    'Netflix and other apps that ignore the remote.'
              : 'Pair the TV in the phone\'s Bluetooth settings first, then '
                    'enable the keyboard here.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.danger),
          ),
          const SizedBox(height: 8),
        ],
        if (_hid.isConnected) ..._typing() else ..._setup(),
      ],
    );
  }

  List<Widget> _setup() => [
    ElevatedButton.icon(
      onPressed: _busy ? null : _enable,
      icon: const Icon(Icons.keyboard),
      label: Text(_devices.isEmpty ? 'Enable keyboard' : 'Refresh TV list'),
      style: ElevatedButton.styleFrom(backgroundColor: AppColors.keyboard),
    ),
    if (_devices.isNotEmpty) ...[
      const SizedBox(height: 8),
      ..._devices.map(
        (device) => ListTile(
          dense: true,
          leading: const Icon(Icons.tv, size: 20),
          title: Text(device.name, style: const TextStyle(fontSize: 13)),
          subtitle: Text(
            device.address,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
          onTap: _busy ? null : () => _connect(device),
        ),
      ),
    ],
  ];

  List<Widget> _typing() => [
    TextField(
      controller: _text,
      autofocus: false,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _send(submit: true),
      decoration: const InputDecoration(
        hintText: 'Type here, it appears on the TV',
        border: OutlineInputBorder(),
        isDense: true,
      ),
    ),
    const SizedBox(height: 8),
    Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: _busy ? null : () => _send(),
            child: const Text('Send'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: _busy ? null : () => _send(submit: true),
            icon: const Icon(Icons.search, size: 18),
            label: const Text('Search'),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.confirm),
          ),
        ),
      ],
    ),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      alignment: WrapAlignment.center,
      children: [
        _key('⌫', hidKeyBackspace),
        _key('Enter', hidKeyEnter),
        _key('Esc', hidKeyEscape),
      ],
    ),
  ];

  Widget _key(String label, HidKey key) => OutlinedButton(
    onPressed: _busy ? null : () => _run(() => _hid.tapKey(key)),
    child: Text(label),
  );
}
