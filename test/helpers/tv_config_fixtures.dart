import 'package:totalmote/models/tv_config_model.dart';

/// Builds a minimal [TVConfig] for use in tests.
/// [extraKeys] merges additional key entries on top of the defaults.
/// [payloads] and [rest] default to the real Samsung templates when omitted.
TVConfig makeSamsungConfig({
  Map<String, dynamic>? extraKeys,
  Map<String, dynamic>? payloads,
  RestConfig? rest,
  String? uriTemplate,
  String? wsProtocol,
  int port = 8002,
  int restPort = 8001,
  int timeoutSeconds = 10,
  int sendDelayMs = 0,
  bool supportsApps = true,
}) {
  return TVConfig(
    brand: 'Samsung',
    modelName: 'Test TV',
    protocol: 'websocket',
    description: 'Test Samsung config',
    connection: ConnectionConfig(
      protocol: wsProtocol ?? 'wss',
      port: port,
      path: '/api/v2/channels/samsung.remote.control',
      uriTemplate:
          uriTemplate ??
          '{protocol}://{ip}:{port}{path}?name={app_name_base64}{token_query}',
      timeoutSeconds: timeoutSeconds,
      sendDelayMs: sendDelayMs,
      requiresSsl: false,
      ignoreSslCert: false,
    ),
    authentication: AuthenticationConfig(
      type: 'basic',
      requiresPairing: false,
      pairingPromptOnTv: false,
      readyEvent: 'ms.channel.connect',
      tokenField: 'data.token',
      unauthorizedEvent: 'ms.channel.unauthorized',
      timeoutEvent: 'ms.channel.timeOut',
    ),
    scan: ScanConfig(ports: [8002], timeoutMs: 500),
    commands: {},
    payloads: payloads ?? samsungPayloads,
    keys: {
      // Parameterized pattern — the change under test
      'key_code': 'KEY_{arg}',
      // Named keys
      'power': 'KEY_POWER',
      'volume_up': 'KEY_VOLUP',
      'volume_down': 'KEY_VOLDOWN',
      'mute': 'KEY_MUTE',
      'up': 'KEY_UP',
      'down': 'KEY_DOWN',
      'left': 'KEY_LEFT',
      'right': 'KEY_RIGHT',
      'enter': 'KEY_ENTER',
      'back': 'KEY_RETURN',
      'backspace': 'KEY_BACKSPACE',
      'space': 'KEY_SPACE',
      ...?extraKeys,
    },
    features: FeaturesConfig(
      supportsTextInput: true,
      supportsMouse: false,
      supportsVoice: false,
      supportsApps: supportsApps,
      supportsPowerOn: false,
    ),
    rest:
        rest ??
        RestConfig(
          scheme: 'http',
          port: restPort,
          endpoints: const {
            'device_info': '/api/v2/',
            'launch_app': '/api/v2/applications/{app_id}',
          },
        ),
  );
}

/// The payload templates as they appear in assets/samsung.yaml.
const samsungPayloads = <String, dynamic>{
  'remote_key': {
    'method': 'ms.remote.control',
    'params': {
      'Cmd': 'Click',
      'DataOfCmd': '{key}',
      'Option': 'false',
      'TypeOfRemote': 'SendRemoteKey',
    },
  },
  'text_input': {
    'method': 'ms.remote.control',
    'params': {
      'Cmd': '{text}',
      'DataOfCmd': '{text_base64}',
      'Option': 'false',
      'TypeOfRemote': 'SendInputString',
    },
  },
  'launch_app': {
    'method': 'ms.channel.emit',
    'params': {
      'event': 'ed.apps.launch',
      'to': 'host',
      'data': {
        'appId': '{app_id}',
        'action_type': '{action_type}',
        'metaTag': '{meta_tag}',
      },
    },
  },
};
