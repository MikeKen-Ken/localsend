import 'dart:async';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:common/isolate.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// 本地头像版本号：0 表示无本地头像，>0 表示存在且每次保存递增（用于刷新网络 URL 缓存）。
final avatarLocalProvider = NotifierProvider<AvatarLocalService, int>(
  (ref) => AvatarLocalService(),
);

/// 本地头像 PNG 字节缓存，仅在保存/清除/启动加载时更新，避免 UI 重建时重复读盘闪烁。
final avatarLocalBytesProvider = NotifierProvider<AvatarLocalBytesService, Uint8List?>(
  (ref) => AvatarLocalBytesService(),
);

/// 解析后的头像 URL（本地文件优先，否则使用外部 URL）。
final avatarResolvedUrlProvider = ViewProvider<String?>(
  (ref) {
    final revision = ref.watch(avatarLocalProvider);
    final firstIp = ref.watch(localIpProvider.select((s) => s.localIps.firstOrNull));
    final serverMeta = ref.watch(serverProvider.select((s) => s == null ? null : (s.port, s.https)));
    final (externalUrl, https) = ref.watch(settingsProvider.select((s) => (s.avatarUrl, s.https)));
    return AvatarService.resolveAvatarUrl(
      externalAvatarUrl: externalUrl,
      hasLocalAvatar: revision > 0,
      localAvatarRevision: revision,
      localIp: firstIp,
      port: serverMeta?.$1,
      https: serverMeta?.$2 ?? https,
    );
  },
  onChanged: (_, next, ref) {
    _syncResolvedAvatarUrl(ref, resolvedAvatarUrl: next);
    final syncState = ref.read(parentIsolateProvider).syncState;
    if (syncState.serverRunning) {
      ref.redux(parentIsolateProvider).dispatch(IsolateSendMulticastAnnouncementAction());
    }
  },
);

class AvatarLocalService extends Notifier<int> {
  @override
  int init() {
    if (ref.read(avatarLocalBytesProvider) != null) {
      return 1;
    }
    unawaited(_refresh());
    return 0;
  }

  Future<void> _refresh() async {
    final exists = await AvatarService.hasLocalAvatar();
    state = exists ? 1 : 0;
    if (exists) {
      ref.notifier(avatarLocalBytesProvider).setBytes(await AvatarService.readLocalAvatarBytes());
    } else {
      ref.notifier(avatarLocalBytesProvider).clear();
    }
    _triggerMulticast(ref);
  }

  Future<void> saveCropped(Uint8List pngBytes, Ref ref) async {
    await AvatarService.saveCroppedAvatar(pngBytes);
    ref.notifier(avatarLocalBytesProvider).setBytes(pngBytes);
    state = state > 0 ? state + 1 : 1;
    _triggerMulticast(ref);
  }

  Future<void> clear(Ref ref) async {
    await AvatarService.clearLocalAvatar();
    ref.notifier(avatarLocalBytesProvider).clear();
    state = 0;
    _triggerMulticast(ref);
  }

  void _triggerMulticast(Ref ref) {
    _syncCurrentResolvedAvatarUrl(ref);
    final syncState = ref.read(parentIsolateProvider).syncState;
    if (syncState.serverRunning) {
      ref.redux(parentIsolateProvider).dispatch(IsolateSendMulticastAnnouncementAction());
    }
  }
}

class AvatarLocalBytesService extends Notifier<Uint8List?> {
  @override
  Uint8List? init() => null;

  void setBytes(Uint8List? bytes) {
    state = bytes;
  }

  void clear() {
    state = null;
  }
}

void _syncCurrentResolvedAvatarUrl(Ref ref) {
  _syncResolvedAvatarUrl(ref, resolvedAvatarUrl: ref.read(avatarResolvedUrlProvider));
}

void _syncResolvedAvatarUrl(Ref ref, {required String? resolvedAvatarUrl}) {
  final syncState = ref.read(parentIsolateProvider).syncState;
  if (syncState.avatarUrl == resolvedAvatarUrl) {
    return;
  }

  ref.redux(parentIsolateProvider).dispatch(
        IsolateSyncServerStateAction(
          alias: syncState.alias,
          avatarUrl: resolvedAvatarUrl,
          port: syncState.port,
          protocol: syncState.protocol,
          serverRunning: syncState.serverRunning,
          download: syncState.download,
        ),
      );
}
