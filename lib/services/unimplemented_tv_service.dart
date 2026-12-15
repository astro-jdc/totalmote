import '../models/tv_device.dart';
import '../utils/app_logger.dart';
import 'generic_tv_service.dart';

/// Stand-in for protocols a config declares but the app cannot speak yet
/// (REST, Google TV, ADB).
///
/// Replaces the two byte-identical empty stubs that used to exist per
/// protocol, and — unlike the previous factory — keeps selecting such a brand
/// from crashing, telling the user plainly what is missing instead.
class UnimplementedTVService extends GenericTVService {
  UnimplementedTVService(super.config, {required super.appName});

  String get _message =>
      '${config.brand}: ${config.protocol.toUpperCase()} support is not implemented yet';

  @override
  bool get isConnected => false;

  @override
  Future<List<TVDevice>> scanForTVs(Function(String) onProgress) async {
    logger.w(_message);
    onProgress(_message);
    return [];
  }

  @override
  Future<void> connectToTV(String ipAddress, String tvName) async {
    logger.w(_message);
    onStatusChanged?.call(_message);
  }

  @override
  void disconnect([String? message]) => onStatusChanged?.call(_message);

  @override
  void sendKey(String key) => onStatusChanged?.call(_message);

  @override
  void sendText(String text) => throw Exception(_message);

  @override
  Future<void> openApp(String appId) async => onStatusChanged?.call(_message);

  @override
  Future<void> openBrowser({String? url}) async =>
      onStatusChanged?.call(_message);

  @override
  void dispose() {}
}
