import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/tv_device.dart';
import '../utils/app_logger.dart';
import 'generic_tv_service.dart';
import 'tv_rest_client.dart';
import 'tv_token_store.dart';

class WSTVService extends GenericTVService {
  final TVTokenStore _tokenStore;
  final TvRestClient _rest;

  WebSocketChannel? _channel;
  Timer? _handshakeTimeout;
  final List<({Map<String, dynamic> payload, String description})> _sendQueue =
      [];
  bool _pumping = false;
  bool _isConnected = false;
  String _ipAddress = '';
  String _tvName = '';
  String _clientKey = ''; // For LG TVs

  WSTVService(super.config, {required super.appName, TVTokenStore? tokenStore})
    : _tokenStore = tokenStore ?? const PrefsTokenStore(),
      _rest = TvRestClient(ignoreSslCert: config.connection.ignoreSslCert);

  @override
  bool get isConnected => _isConnected;

  // ───────────────────────────────────────────────────────────── discovery ──

  @override
  Future<List<TVDevice>> scanForTVs(Function(String) onProgress) async {
    List<TVDevice> discoveredTVs = [];

    try {
      final interfaces = await NetworkInterface.list();
      String? localIP;

      // Sort interfaces to prioritize wlan and en
      final sortedInterfaces = _sortInterfacesByPriority(interfaces);

      for (var interface in sortedInterfaces) {
        logger.i('Interface: ${interface.name}');

        if (interface.name.toLowerCase().contains('lo')) continue;

        for (var addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            if (addr.address.startsWith('192.168.') ||
                addr.address.startsWith('10.') ||
                addr.address.startsWith('172.')) {
              localIP = addr.address;
              break;
            }
          }
        }
        if (localIP != null) break;
      }

      if (localIP == null) {
        onProgress('Could not determine local IP address');
        logger.w('Could not determine local IP address');
        return discoveredTVs;
      }

      final parts = localIP.split('.');
      final subnet = '${parts[0]}.${parts[1]}.${parts[2]}';

      onProgress('Scanning $subnet.0/24 for ${config.brand} TVs...');
      logger.i('Scanning subnet: $subnet.0/24');

      final futures = <Future>[];
      for (int i = 1; i <= 254; i++) {
        final ip = '$subnet.$i';
        futures.add(_checkTVAtIP(ip, discoveredTVs));
      }

      await Future.wait(futures);
      logger.i('Scan complete. Found ${discoveredTVs.length} TV(s)');
    } catch (e) {
      onProgress('Scan error: $e');
      logger.e('Scan error', error: e);
    }

    return discoveredTVs;
  }

  // Sort interfaces to prioritize wlan and en (WiFi and Ethernet)
  List<NetworkInterface> _sortInterfacesByPriority(
    List<NetworkInterface> interfaces,
  ) {
    final priorityInterfaces = <NetworkInterface>[];
    final otherInterfaces = <NetworkInterface>[];

    for (var interface in interfaces) {
      final name = interface.name.toLowerCase();
      if (name.startsWith('wlan') || name.startsWith('en')) {
        priorityInterfaces.add(interface);
      } else {
        otherInterfaces.add(interface);
      }
    }

    // Return priority interfaces first, then others
    return [...priorityInterfaces, ...otherInterfaces];
  }

  Future<void> _checkTVAtIP(String ip, List<TVDevice> discoveredTVs) async {
    for (var port in config.scan.ports) {
      try {
        final socket = await Socket.connect(
          ip,
          port,
          timeout: Duration(milliseconds: config.scan.timeoutMs),
        );

        socket.destroy();
        discoveredTVs.add(
          TVDevice(name: config.modelName, ipAddress: ip, port: port),
        );
        logger.d('Found ${config.brand} TV at: $ip:$port');
        break; // Found one, no need to check other ports
      } catch (e) {
        // Not reachable on this port
      }
    }
  }

  // ──────────────────────────────────────────────────────────── connection ──

  @override
  Future<void> connectToTV(String ipAddress, String tvName) async {
    logger.i('═══════════════════════════════════════════════════════');
    logger.i('Starting ${config.brand} connection to $ipAddress');
    logger.i('═══════════════════════════════════════════════════════');

    if (ipAddress.isEmpty) {
      logger.w('IP address is empty');
      onStatusChanged?.call('Please enter TV IP address');
      return;
    }

    _ipAddress = ipAddress;
    _tvName = tvName;

    if (ipAddress == 'demo' || ipAddress == '0.0.0.0') {
      logger.d('Demo mode activated');
      _isConnected = true;
      onConnectionChanged?.call(true);
      onStatusChanged?.call('Demo Mode - No real TV connection');
      return;
    }

    // A previously stored pairing token keeps the TV from prompting again.
    final token = await _tokenStore.read(config.brand, ipAddress);
    if (token != null && token.isNotEmpty) {
      logger.i('Reusing stored pairing token for $ipAddress');
    }

    final uriString = config.connection.buildUri(
      ipAddress: ipAddress,
      appName: appName,
      token: token,
    );
    final Uri uri = Uri.parse(uriString);

    onStatusChanged?.call('Connecting...');
    logger.i('Connecting to: $uriString');

    try {
      final WebSocketChannel channel = _openChannel(uri);
      await channel.ready;
      _channel = channel;

      logger.i('✓ WebSocket connection established');

      // Listen before any handshake so the accept message cannot be missed.
      channel.stream.listen(
        _handleTVMessage,
        // Both fire after our own disconnect() closes the sink. It clears
        // _channel, so this guard keeps the real reason (a rejected pairing,
        // a handshake timeout) from being overwritten by a generic one.
        onError: (error) {
          if (_channel == null) return;
          logger.e('WebSocket error', error: error);
          disconnect('Connection error: ${error.toString()}');
        },
        onDone: () {
          if (_channel == null) return;
          logger.i('WebSocket connection closed by TV');
          disconnect('Disconnected from TV.');
        },
      );

      if (config.registration != null) {
        // LG: pair explicitly, then wait for the "registered" reply.
        _sendLGRegistration();
        _awaitHandshake('Waiting for the TV to accept the pairing request...');
      } else if (config.authentication.readyEvent != null) {
        // Samsung: an open socket is not an accepted connection — the TV only
        // starts honouring commands after it emits its ready event.
        _awaitHandshake('Waiting for the TV to accept this device...');
      } else {
        _markConnected();
      }
    } catch (e) {
      logger.e('Failed to connect to TV', error: e);
      disconnect('Failed to connect. Check IP, Port, and Network. Error: $e');
    }
  }

  WebSocketChannel _openChannel(Uri uri) {
    final pingInterval = config.connection.pingIntervalSeconds != null
        ? Duration(seconds: config.connection.pingIntervalSeconds!)
        : null;

    if (config.connection.requiresSsl && config.connection.ignoreSslCert) {
      return IOWebSocketChannel.connect(
        uri,
        customClient: _insecureHttpClient(),
        pingInterval: pingInterval,
      );
    }

    return IOWebSocketChannel.connect(uri, pingInterval: pingInterval);
  }

  /// Samsung sets serve the remote API over a self-signed certificate.
  HttpClient _insecureHttpClient() {
    final client = HttpClient();
    if (config.connection.ignoreSslCert) {
      client.badCertificateCallback = (_, _, _) => true;
    }
    return client;
  }

  /// Holds the UI in "connecting" until the TV confirms, and gives up after
  /// the configured timeout instead of waiting forever.
  void _awaitHandshake(String message) {
    onStatusChanged?.call(message);

    _handshakeTimeout?.cancel();
    _handshakeTimeout = Timer(
      Duration(seconds: config.connection.timeoutSeconds),
      () {
        if (_isConnected) return;
        logger.w(
          'Handshake timed out after ${config.connection.timeoutSeconds}s',
        );
        disconnect(
          'The TV never accepted the connection. Approve the prompt '
          'on screen and try again.',
        );
      },
    );
  }

  void _markConnected() {
    _handshakeTimeout?.cancel();
    _handshakeTimeout = null;
    _isConnected = true;
    onConnectionChanged?.call(true);
    onStatusChanged?.call(
      _tvName.isEmpty ? 'Connected!' : 'Connected to $_tvName!',
    );
  }

  void _sendLGRegistration() {
    if (config.registration == null) return;

    final registrationPayload = Map<String, dynamic>.from(config.registration!);

    if (_clientKey.isNotEmpty) {
      registrationPayload['payload']['client-key'] = _clientKey;
    }

    _channel!.sink.add(jsonEncode(registrationPayload));
    logger.d('Sent LG registration request');
  }

  Future<void> _handleTVMessage(dynamic data) async {
    logger.d('TV Message: $data');

    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(data);
      if (decoded is! Map<String, dynamic>) return;
      message = decoded;
    } catch (e) {
      logger.w('Could not parse TV message: $e');
      return;
    }

    final auth = config.authentication;

    // The TV accepted us — persist the token it handed back, if any.
    if (auth.readyEvent != null && message['event'] == auth.readyEvent) {
      final token = _extractToken(message);
      if (token != null && token.isNotEmpty) {
        await _tokenStore.write(config.brand, _ipAddress, token);
        logger.i('Stored pairing token for $_ipAddress');
      }
      logger.i('TV accepted the connection');
      _markConnected();
      return;
    }

    if (auth.timeoutEvent != null && message['event'] == auth.timeoutEvent) {
      logger.w('Nobody answered the pairing prompt on the TV');
      disconnect(
        'Nobody accepted the prompt on the TV. Press Connect again and '
        'approve it on screen.',
      );
      return;
    }

    if (auth.unauthorizedEvent != null &&
        message['event'] == auth.unauthorizedEvent) {
      logger.w('TV rejected this device');
      disconnect(
        'The TV rejected this device. Remove it from the TV\'s device '
        'manager and try again.',
      );
      return;
    }

    // LG registration reply.
    if (message['type'] == 'registered') {
      _clientKey = message['payload']?['client-key'] ?? '';
      logger.i('Registration successful. Client key: $_clientKey');
      if (_clientKey.isNotEmpty) {
        await _tokenStore.write(config.brand, _ipAddress, _clientKey);
      }
      _markConnected();
      return;
    }

    if (message['type'] == 'error') {
      logger.e('TV error: ${message['error']}');
      onStatusChanged?.call('Error: ${message['error']}');
    }
  }

  /// Reads the token from the message using the dot path in the config
  /// (`token_field: data.token`).
  String? _extractToken(Map<String, dynamic> message) {
    final path = config.authentication.tokenField;
    if (path == null) return null;

    dynamic value = message;
    for (final segment in path.split('.')) {
      if (value is Map && value.containsKey(segment)) {
        value = value[segment];
      } else {
        return null;
      }
    }
    return value?.toString();
  }

  @override
  void disconnect([String? message]) {
    _handshakeTimeout?.cancel();
    _handshakeTimeout = null;
    _sendQueue.clear();
    _channel?.sink.close(1000, 'User Disconnected');
    _isConnected = false;
    onConnectionChanged?.call(false);
    onStatusChanged?.call(message ?? 'Disconnected');
    _channel = null;
    logger.i('Disconnected from ${config.brand} TV');
  }

  // ────────────────────────────────────────────────────────────── commands ──

  @override
  void sendKey(String key) {
    if (!_ensureConnected('send command')) return;

    final keyCode = config.getKeyCode(key);
    if (keyCode == null) {
      logger.w('Unknown key: $key for ${config.brand}');
      onStatusChanged?.call('Key "$key" not supported by ${config.brand}');
      return;
    }

    _send('remote_key', {'key': keyCode}, description: 'key "$key"');
  }

  @override
  void sendText(String text) {
    if (_channel == null || !_isConnected) {
      logger.w('Cannot send text - not connected to TV');
      throw Exception('Not connected to TV');
    }

    if (!config.features.supportsTextInput) {
      logger.w('${config.brand} does not support text input');
      throw Exception('Text input not supported');
    }

    _send('text_input', {'text': text}, description: 'text "$text"');
  }

  @override
  Future<void> openApp(String appKey) async {
    if (!_ensureConnected('launch app')) return;

    if (!config.features.supportsApps) {
      logger.w('${config.brand} cannot launch apps over the network');
      onStatusChanged?.call(
        '${config.brand} cannot launch apps over the network',
      );
      return;
    }

    final appId = config.getKeyCode(appKey);
    if (appId == null) {
      logger.w('Unknown app: $appKey for ${config.brand}');
      onStatusChanged?.call('App "$appKey" not supported by ${config.brand}');
      return;
    }

    // 2021+ Samsung sets ignore the WebSocket launch event; REST is the path
    // that actually starts an app. Fall back to the socket for older models.
    final restUri = config.rest?.buildUri(
      'launch_app',
      ipAddress: _ipAddress,
      params: {'app_id': appId},
    );

    if (restUri != null) {
      final response = await _rest.post(restUri);
      if (response != null) {
        logger.d('Launched $appKey ($appId) over REST');
        return;
      }
      logger.w('REST launch of $appKey failed, falling back to WebSocket');
    }

    _send('launch_app', {
      'app_id': appId,
      'action_type': 'DEEP_LINK',
    }, description: 'app launch $appKey -> $appId');
  }

  @override
  Future<void> openBrowser({String? url}) async {
    if (!_ensureConnected('launch browser')) return;

    final appId = config.getKeyCode('browser');
    if (appId == null) {
      logger.w('No browser app configured for ${config.brand}');
      onStatusChanged?.call('${config.brand} has no browser configured');
      return;
    }

    // Opening a plain browser is a normal app launch; only a deep link to a
    // URL needs the WebSocket payload that carries the metaTag.
    if (url == null || url.isEmpty) {
      await openApp('browser');
      return;
    }

    _send('launch_app', {
      'app_id': appId,
      'action_type': 'NATIVE_LAUNCH',
      'meta_tag': {'url': url},
    }, description: 'browser at $url');
  }

  /// Builds a payload from the named template and queues it for sending.
  void _send(
    String template,
    Map<String, dynamic> params, {
    required String description,
  }) {
    if (!config.hasPayload(template)) {
      logger.w('${config.brand} config has no "$template" payload');
      onStatusChanged?.call('${config.brand} does not support this command');
      return;
    }

    _sendQueue.add((
      payload: config.generatePayload(template, params: params),
      description: description,
    ));
    _pumpQueue();
  }

  /// Drains the queue, leaving `send_delay_ms` between commands.
  ///
  /// Samsung silently drops keys that arrive back to back, which is what makes
  /// a typed word lose letters. With a delay of 0 the first command still goes
  /// out synchronously, so single presses stay immediate.
  Future<void> _pumpQueue() async {
    if (_pumping) return;
    _pumping = true;

    final delay = Duration(milliseconds: config.connection.sendDelayMs);

    try {
      while (_sendQueue.isNotEmpty) {
        final channel = _channel;
        if (channel == null || !_isConnected) {
          logger.w(
            'Dropped ${_sendQueue.length} queued command(s): '
            'connection went away',
          );
          _sendQueue.clear();
          return;
        }

        final command = _sendQueue.removeAt(0);
        logger.d(
          'Sending ${command.description}: ${jsonEncode(command.payload)}',
        );
        channel.sink.add(jsonEncode(command.payload));

        if (_sendQueue.isNotEmpty && delay > Duration.zero) {
          await Future.delayed(delay);
        }
      }
    } finally {
      _pumping = false;
    }
  }

  bool _ensureConnected(String action) {
    if (_channel != null && _isConnected) return true;

    logger.w('Cannot $action - not connected to TV');
    onStatusChanged?.call('Cannot $action: Not connected.');
    return false;
  }

  @override
  void dispose() {
    _handshakeTimeout?.cancel();
    _channel?.sink.close();
    logger.i('${config.brand} TVService disposed');
  }
}
