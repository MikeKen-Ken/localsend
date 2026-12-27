import 'package:flutter/material.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/pages/web_receive_upload_page.dart';
import 'package:localsend_app/pages/web_share_download_page.dart';
import 'package:localsend_app/provider/network/server/controller/web_workspace_controller.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/short_code_client.dart';
import 'package:localsend_app/util/web_share_url.dart';
import 'package:routerino/routerino.dart';
import 'package:url_launcher/url_launcher.dart';

class DirectLinkTarget {
  final ShortCodeTargetMode mode;
  final String scheme;
  final String host;
  final int port;
  final String? token; // null allowed only for legacy tokenless `/` send links
  final String? pin;

  const DirectLinkTarget({
    required this.mode,
    required this.scheme,
    required this.host,
    required this.port,
    this.token,
    this.pin,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DirectLinkTarget &&
          mode == other.mode &&
          scheme == other.scheme &&
          host == other.host &&
          port == other.port &&
          token == other.token &&
          pin == other.pin;

  @override
  int get hashCode => Object.hash(mode, scheme, host, port, token, pin);
}

class DirectLinkRouter {
  DirectLinkRouter._();

  static DirectLinkTarget? tryParse(String rawInput) {
    final direct = ShortCodeClient.tryParseDirectLink(rawInput);
    if (direct != null) {
      return DirectLinkTarget(
        mode: direct.mode,
        scheme: direct.scheme,
        host: direct.host,
        port: direct.port,
        token: direct.token,
        pin: direct.pin,
      );
    }

    final legacyWebShare = WebShareUrl.tryParse(rawInput);
    if (legacyWebShare != null) {
      return DirectLinkTarget(
        mode: ShortCodeTargetMode.send,
        scheme: legacyWebShare.scheme,
        host: legacyWebShare.host,
        port: legacyWebShare.port,
        token: legacyWebShare.token,
        pin: legacyWebShare.pin,
      );
    }

    return null;
  }

  static Future<void> navigate({
    required BuildContext context,
    required DirectLinkTarget target,
    required List<CrossFile> initialFiles,
    Future<bool> Function(Uri)? externalLauncher,
  }) async {
    switch (target.mode) {
      case ShortCodeTargetMode.workspace:
        final uri = Uri(
          scheme: target.scheme,
          host: stripIpv6ZoneId(target.host),
          port: target.port,
          path: webWorkspacePageRoute,
          queryParameters: {
            if (target.token != null && target.token!.isNotEmpty) 'token': target.token!,
            if (target.pin != null) 'pin': target.pin!,
          },
        );
        final launcher = externalLauncher ?? ((u) => launchUrl(u, mode: LaunchMode.externalApplication));
        await launcher(uri);
        return;
      case ShortCodeTargetMode.send:
        await context.push(
          () => WebShareDownloadPage(
            url: WebShareUrl(
              scheme: target.scheme,
              host: target.host,
              port: target.port,
              token: (target.token?.isEmpty ?? true) ? null : target.token,
              pin: target.pin,
            ),
          ),
        );
        return;
      case ShortCodeTargetMode.receive:
        await context.push(
          () => WebReceiveUploadPage(
            scheme: target.scheme,
            host: target.host,
            port: target.port,
            token: target.token ?? '',
            initialFiles: initialFiles,
          ),
        );
        return;
    }
  }
}
