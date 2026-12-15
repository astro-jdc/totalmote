import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:totalmote/services/tv_token_store.dart';

/// How the fake TV answers a client that opens the control channel.
enum FakeTvHandshake {
  /// Emits `ms.channel.connect` with a token, like a TV the user approved.
  accept,

  /// Emits `ms.channel.connect` without a token (older firmware).
  acceptWithoutToken,

  /// Emits `ms.channel.unauthorized`, like a TV the user denied.
  reject,

  /// Says nothing at all — the pairing prompt is sitting on screen unanswered.
  silent,

  /// Emits `ms.channel.timeOut`, like a prompt nobody answered in time.
  promptIgnored,
}

/// A stand-in for a Samsung Tizen TV: one HTTP server that speaks both the
/// WebSocket control channel and the REST application API, recording
/// everything it receives.
///
/// Lets the whole connect → handshake → command path run against real sockets
/// in `flutter test`, with no TV on the network.
class FakeSamsungTV {
  FakeSamsungTV({
    this.handshake = FakeTvHandshake.accept,
    this.token = 'fake-token-1234',
    this.failAppLaunch = false,
  });

  /// Behaviour of the next handshake; can be changed between connections.
  FakeTvHandshake handshake;

  /// Token handed out on an accepted handshake.
  String token;

  /// When true the REST application endpoint answers 403, so the caller's
  /// fallback path can be exercised.
  bool failAppLaunch;

  HttpServer? _server;
  WebSocket? _socket;

  /// Control-channel URIs clients connected with, in order — use these to
  /// assert on the `name=` and `token=` query parameters.
  final List<Uri> connections = [];

  /// Every JSON payload received over the control channel, decoded.
  final List<Map<String, dynamic>> payloads = [];

  /// Every REST request received, in order.
  final List<({String method, Uri uri})> restRequests = [];

  final _payloadController = StreamController<Map<String, dynamic>>.broadcast();

  int get port => _server!.port;

  String get host => _server!.address.address;

  /// Payloads as they arrive, for tests that need to await the next one.
  Stream<Map<String, dynamic>> get payloadStream => _payloadController.stream;

  /// App ids launched over REST (`POST /api/v2/applications/<id>`).
  List<String> get launchedApps => restRequests
      .where((r) => r.method == 'POST' && r.uri.path.contains('/applications/'))
      .map((r) => r.uri.pathSegments.last)
      .toList();

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest);
  }

  Future<void> stop() async {
    await _socket?.close();
    await _server?.close(force: true);
    await _payloadController.close();
    _server = null;
  }

  /// Pushes an arbitrary message down the open control channel, for tests that
  /// drive the handshake by hand.
  void send(Map<String, dynamic> message) => _socket?.add(jsonEncode(message));

  /// Drops the connection the way a TV does when it is switched off.
  Future<void> dropConnection() async => _socket?.close();

  Future<void> _handleRequest(HttpRequest request) async {
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      connections.add(request.uri);
      _socket = await WebSocketTransformer.upgrade(request);
      _answerHandshake();
      _socket!.listen((data) {
        final decoded = jsonDecode(data as String);
        if (decoded is Map<String, dynamic>) {
          payloads.add(decoded);
          _payloadController.add(decoded);
        }
      });
      return;
    }

    restRequests.add((method: request.method, uri: request.uri));
    await _answerRest(request);
  }

  void _answerHandshake() {
    switch (handshake) {
      case FakeTvHandshake.accept:
        send({
          'event': 'ms.channel.connect',
          'data': {
            'token': token,
            'clients': [
              {'attributes': {}, 'id': 'fake', 'isHost': false},
            ],
            'id': 'fake',
          },
        });
      case FakeTvHandshake.acceptWithoutToken:
        send({
          'event': 'ms.channel.connect',
          'data': {'clients': [], 'id': 'fake'},
        });
      case FakeTvHandshake.reject:
        send({'event': 'ms.channel.unauthorized'});
      case FakeTvHandshake.promptIgnored:
        send({'event': 'ms.channel.timeOut'});
      case FakeTvHandshake.silent:
        break;
    }
  }

  Future<void> _answerRest(HttpRequest request) async {
    final isAppLaunch =
        request.method == 'POST' && request.uri.path.contains('/applications/');
    final isDeviceInfo = request.uri.path == '/api/v2/';

    if (isAppLaunch) {
      request.response.statusCode = failAppLaunch ? 403 : 200;
      request.response.write(failAppLaunch ? '{"error":"forbidden"}' : '{}');
    } else if (isDeviceInfo) {
      request.response.statusCode = 200;
      request.response.write(
        jsonEncode({
          'device': {
            'name': 'Fake Q80BA',
            'modelName': 'QN65Q80BA',
            'wifiMac': 'aa:bb:cc:dd:ee:ff',
          },
        }),
      );
    } else {
      request.response.statusCode = 404;
    }

    await request.response.close();
  }
}

/// Token store that keeps tokens in memory, so tests can assert what was
/// persisted without touching shared_preferences.
class InMemoryTokenStore implements TVTokenStore {
  final Map<String, String> tokens = {};

  @override
  Future<String?> read(String brand, String ipAddress) =>
      Future.value(tokens['$brand@$ipAddress']);

  @override
  Future<void> write(String brand, String ipAddress, String token) async {
    tokens['$brand@$ipAddress'] = token;
  }
}
