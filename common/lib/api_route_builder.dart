import 'package:common/model/device.dart';

const _basePath = '/api/localsend';

/// Type-safe API paths
enum ApiRoute {
  info('info'),
  register('register'),
  prepareUpload('prepare-upload', 'send-request'),
  upload('upload', 'send'),
  uploadStatus('upload-status'),
  uploadChunk('upload-chunk'),
  uploadFinish('upload-finish'),
  pause('pause'),
  cancel('cancel'),
  show('show'),
  prepareDownload('prepare-download'),
  download('download'),
  avatar('avatar'),
  ;

  const ApiRoute(String path, [String? legacy])
      : v1 = '$_basePath/v1/${legacy ?? path}',
        v2 = '$_basePath/v2/$path';

  /// The server url for v1
  final String v1;

  /// The server url for v2
  final String v2;

  /// The client url
  String target(Device target, {Map<String, String>? query}) {
    final host = target.ip == null ? null : _stripZoneId(target.ip!.trim());
    return Uri(
      scheme: target.https ? 'https' : 'http',
      host: host,
      port: target.port,
      path: target.version == '1.0' ? v1 : v2,
      queryParameters: query,
    ).toString();
  }

  /// The client url for polling
  String targetRaw(String ip, int port, bool https, String version) {
    final protocol = https ? 'https' : 'http';
    final route = version == '1.0' ? v1 : v2;
    return '$protocol://${_formatHost(ip)}:$port$route';
  }
}

String _stripZoneId(String ip) {
  final zoneIdx = ip.indexOf('%');
  return zoneIdx >= 0 ? ip.substring(0, zoneIdx) : ip;
}

String _formatHost(String rawIp) {
  final clean = _stripZoneId(rawIp.trim());
  if (clean.contains(':')) {
    if (clean.startsWith('[') && clean.endsWith(']')) {
      return clean;
    }
    return '[$clean]';
  }
  return clean;
}
