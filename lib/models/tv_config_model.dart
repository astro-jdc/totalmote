import 'dart:convert';

/// Marker returned by [TVConfig._substitute] when a placeholder has no value.
///
/// The surrounding map or list drops the entry instead of shipping the literal
/// `"{placeholder}"` to the TV, which is what silently broke app launching.
const Object _unresolved = Object();

class TVConfig {
  final String brand;
  final String modelName;
  final String protocol;
  final String description;
  final ConnectionConfig connection;
  final AuthenticationConfig authentication;
  final ScanConfig scan;
  final Map<String, dynamic> commands;
  final Map<String, dynamic> payloads;
  final Map<String, dynamic> keys;
  final FeaturesConfig features;
  final RestConfig? rest;
  final Map<String, dynamic>? registration;

  TVConfig({
    required this.brand,
    required this.modelName,
    required this.protocol,
    required this.description,
    required this.connection,
    required this.authentication,
    required this.scan,
    required this.commands,
    required this.payloads,
    required this.keys,
    required this.features,
    this.rest,
    this.registration,
  });

  factory TVConfig.fromYaml(Map<dynamic, dynamic> yaml) {
    return TVConfig(
      brand: yaml['brand'] as String,
      modelName: yaml['model_name'] as String,
      protocol: yaml['protocol'] as String,
      description: yaml['description'] as String,
      connection: ConnectionConfig.fromYaml(yaml['connection']),
      authentication: AuthenticationConfig.fromYaml(yaml['authentication']),
      scan: ScanConfig.fromYaml(yaml['scan']),
      commands: yaml['commands'] != null
          ? Map<String, dynamic>.from(yaml['commands'])
          : {},
      payloads: yaml['payloads'] != null
          ? Map<String, dynamic>.from(yaml['payloads'])
          : {},
      keys: Map<String, dynamic>.from(yaml['keys']),
      features: FeaturesConfig.fromYaml(yaml['features']),
      rest: yaml['rest'] != null ? RestConfig.fromYaml(yaml['rest']) : null,
      registration: yaml['registration'] != null
          ? Map<String, dynamic>.from(yaml['registration'])
          : null,
    );
  }

  String? getKeyCode(String key) {
    if (key.contains(':')) {
      final idx = key.indexOf(':');
      final pattern = key.substring(0, idx);
      final arg = key.substring(idx + 1);
      final template = keys[pattern]?.toString();
      if (template == null) return null;
      return template.replaceAll('{arg}', arg.toUpperCase());
    }
    return keys[key]?.toString();
  }

  /// Fills the named payload template from `payloads:` with [params].
  ///
  /// One entry point for every payload — `remote_key`, `text_input`,
  /// `launch_app` — since they only ever differed by the template name.
  Map<String, dynamic> generatePayload(
    String templateName, {
    required Map<String, dynamic> params,
  }) {
    final template = payloads[templateName];
    if (template == null) {
      throw ArgumentError(
        'Payload template "$templateName" not found in $brand config.',
      );
    }

    final result = _substitute(_yamlToMap(template), params);
    return Map<String, dynamic>.from(result as Map);
  }

  /// True when the config declares a payload template with this name.
  bool hasPayload(String templateName) => payloads.containsKey(templateName);

  /// Recursively walks the template and substitutes `{placeholder}` strings.
  ///
  /// Returns [_unresolved] for a placeholder with no matching value; callers
  /// strip those keys so the TV never receives a raw `"{placeholder}"`.
  dynamic _substitute(dynamic templateValue, Map<String, dynamic> params) {
    // 1. Maps — recurse, dropping entries that could not be resolved.
    if (templateValue is Map) {
      final result = <String, dynamic>{};
      templateValue.forEach((key, value) {
        final substituted = _substitute(value, params);
        if (!identical(substituted, _unresolved)) {
          result[key.toString()] = substituted;
        }
      });
      return result;
    }
    // 2. Lists — recurse, dropping items that could not be resolved.
    else if (templateValue is List) {
      return templateValue
          .map((item) => _substitute(item, params))
          .where((item) => !identical(item, _unresolved))
          .toList();
    }
    // 3. Strings — where substitution happens.
    else if (templateValue is String) {
      final match = RegExp(r'^\{(.+)\}$').firstMatch(templateValue.trim());
      if (match == null) return templateValue;

      final placeholderKey = match.group(1)!;

      // a) Base64 encoding, e.g. {text_base64}
      if (placeholderKey.endsWith('_base64')) {
        final originalKey = placeholderKey.substring(
          0,
          placeholderKey.length - '_base64'.length,
        );
        final value = params[originalKey];
        if (value is String) return base64Encode(utf8.encode(value));
        return _unresolved;
      }

      // b) Timestamp, e.g. {timestamp}
      if (placeholderKey == 'timestamp') {
        return DateTime.now().millisecondsSinceEpoch.toString();
      }

      // c) Regular substitution — a missing or null value drops the key.
      final value = params[placeholderKey];
      return value ?? _unresolved;
    }

    // 4. Anything else (int, bool, …) passes through untouched.
    return templateValue;
  }

  // Helper to convert YamlMap to Map<String, dynamic>
  dynamic _yamlToMap(dynamic yaml) {
    if (yaml is Map) {
      return Map<String, dynamic>.fromEntries(
        yaml.entries.map(
          (e) => MapEntry(e.key.toString(), _yamlToMap(e.value)),
        ),
      );
    } else if (yaml is List) {
      return yaml.map(_yamlToMap).toList();
    }
    return yaml;
  }
}

class ConnectionConfig {
  final String protocol;
  final int port;
  final int? fallbackPort;
  final String? path;
  final String? uriTemplate;
  final int timeoutSeconds;
  final int? pingIntervalSeconds;

  /// Milliseconds to leave between consecutive commands. Samsung drops keys
  /// that arrive back to back, which is what makes fast typing lose letters.
  final int sendDelayMs;
  final bool requiresSsl;
  final bool ignoreSslCert;

  ConnectionConfig({
    required this.protocol,
    required this.port,
    this.fallbackPort,
    this.path,
    this.uriTemplate,
    required this.timeoutSeconds,
    this.pingIntervalSeconds,
    this.sendDelayMs = 0,
    required this.requiresSsl,
    required this.ignoreSslCert,
  });

  factory ConnectionConfig.fromYaml(Map<dynamic, dynamic> yaml) {
    return ConnectionConfig(
      protocol: yaml['protocol'] as String,
      port: yaml['port'] as int,
      fallbackPort: yaml['fallback_port'] as int?,
      path: yaml['path'] as String?,
      uriTemplate: yaml['uri_template'] as String?,
      timeoutSeconds: yaml['timeout_seconds'] as int,
      pingIntervalSeconds: yaml['ping_interval_seconds'] as int?,
      sendDelayMs: yaml['send_delay_ms'] as int? ?? 0,
      requiresSsl: yaml['requires_ssl'] as bool? ?? false,
      ignoreSslCert: yaml['ignore_ssl_cert'] as bool? ?? false,
    );
  }

  /// Builds the connection URI. [token] is the stored pairing token, injected
  /// through the `{token_query}` placeholder when the config declares one.
  String buildUri({required String ipAddress, String? appName, String? token}) {
    if (uriTemplate != null && uriTemplate!.isNotEmpty) {
      // Use template
      String uri = uriTemplate!
          .replaceAll('{protocol}', protocol)
          .replaceAll('{ip}', ipAddress)
          .replaceAll('{port}', port.toString())
          .replaceAll('{path}', path ?? '');

      // Handle app name encoding if needed
      if (appName != null && uri.contains('{app_name_base64}')) {
        final encodedName = base64.encode(utf8.encode(appName));
        uri = uri.replaceAll('{app_name_base64}', encodedName);
      }

      uri = uri.replaceAll(
        '{token_query}',
        (token == null || token.isEmpty) ? '' : '&token=$token',
      );

      return uri;
    }

    // Fallback to manual construction
    return '$protocol://$ipAddress:$port${path ?? ''}';
  }
}

class AuthenticationConfig {
  final String type;
  final bool requiresPairing;
  final bool pairingPromptOnTv;
  final String? appNameEncoding;
  final bool? clientKeyStorage;
  final bool? requiresDeveloperMode;

  /// Message the TV sends once it accepts the connection. When set, the
  /// service stays "connecting" until it arrives instead of assuming the open
  /// socket means the user already approved the pairing prompt.
  final String? readyEvent;

  /// Dot path to the pairing token inside that message, e.g. `data.token`.
  final String? tokenField;

  /// Message the TV sends when the user rejects the pairing prompt.
  final String? unauthorizedEvent;

  /// Message the TV sends when nobody answered the prompt in time.
  final String? timeoutEvent;

  AuthenticationConfig({
    required this.type,
    required this.requiresPairing,
    required this.pairingPromptOnTv,
    this.appNameEncoding,
    this.clientKeyStorage,
    this.requiresDeveloperMode,
    this.readyEvent,
    this.tokenField,
    this.unauthorizedEvent,
    this.timeoutEvent,
  });

  factory AuthenticationConfig.fromYaml(Map<dynamic, dynamic> yaml) {
    return AuthenticationConfig(
      type: yaml['type'] as String,
      requiresPairing: yaml['requires_pairing'] as bool? ?? false,
      pairingPromptOnTv: yaml['pairing_prompt_on_tv'] as bool? ?? false,
      appNameEncoding: yaml['app_name_encoding'] as String?,
      clientKeyStorage: yaml['client_key_storage'] as bool?,
      requiresDeveloperMode: yaml['requires_developer_mode'] as bool?,
      readyEvent: yaml['ready_event'] as String?,
      tokenField: yaml['token_field'] as String?,
      unauthorizedEvent: yaml['unauthorized_event'] as String?,
      timeoutEvent: yaml['timeout_event'] as String?,
    );
  }
}

class ScanConfig {
  final List<int> ports;
  final int timeoutMs;

  ScanConfig({required this.ports, required this.timeoutMs});

  factory ScanConfig.fromYaml(Map<dynamic, dynamic> yaml) {
    return ScanConfig(
      ports: (yaml['ports'] as List).map((e) => e as int).toList(),
      timeoutMs: yaml['timeout_ms'] as int,
    );
  }
}

class FeaturesConfig {
  final bool supportsTextInput;
  final bool supportsMouse;
  final bool supportsVoice;
  final bool supportsApps;
  final bool supportsPowerOn;

  FeaturesConfig({
    required this.supportsTextInput,
    required this.supportsMouse,
    required this.supportsVoice,
    required this.supportsApps,
    required this.supportsPowerOn,
  });

  factory FeaturesConfig.fromYaml(Map<dynamic, dynamic> yaml) {
    return FeaturesConfig(
      supportsTextInput: yaml['supports_text_input'] as bool? ?? false,
      supportsMouse: yaml['supports_mouse'] as bool? ?? false,
      supportsVoice: yaml['supports_voice'] as bool? ?? false,
      supportsApps: yaml['supports_apps'] as bool? ?? false,
      supportsPowerOn: yaml['supports_power_on'] as bool? ?? false,
    );
  }
}

/// Optional REST side of a TV API, used for the calls the WebSocket channel
/// cannot serve (app launching on 2021+ Samsung sets, device identification
/// during a network scan).
class RestConfig {
  final String scheme;
  final int port;
  final Map<String, String> endpoints;

  RestConfig({
    required this.scheme,
    required this.port,
    required this.endpoints,
  });

  factory RestConfig.fromYaml(Map<dynamic, dynamic> yaml) {
    final endpoints = <String, String>{};
    final rawEndpoints = yaml['endpoints'];
    if (rawEndpoints is Map) {
      rawEndpoints.forEach((key, value) {
        endpoints[key.toString()] = value.toString();
      });
    }

    return RestConfig(
      scheme: yaml['scheme'] as String? ?? 'http',
      port: yaml['port'] as int,
      endpoints: endpoints,
    );
  }

  /// Builds the URI for a named endpoint, or null when the config does not
  /// declare it. Path placeholders are filled from [params].
  Uri? buildUri(
    String endpoint, {
    required String ipAddress,
    Map<String, String> params = const {},
  }) {
    var path = endpoints[endpoint];
    if (path == null) return null;

    params.forEach((key, value) {
      path = path!.replaceAll('{$key}', Uri.encodeComponent(value));
    });

    return Uri.parse('$scheme://$ipAddress:$port$path');
  }
}
