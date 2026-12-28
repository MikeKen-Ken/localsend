import 'dart:async';
import 'dart:collection';

import 'package:collection/collection.dart';
import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/state/nearby_devices_state.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// This provider is responsible for:
/// - Scanning the network for other LocalSend instances
/// - Keeping track of all found devices (they are only stored in RAM)
///
/// Use [scanProvider] to have a high-level API to perform discovery operations.
final nearbyDevicesProvider =
    ReduxProvider<NearbyDevicesService, NearbyDevicesState>((ref) {
      return NearbyDevicesService(
        isolateController: ref.notifier(parentIsolateProvider),
        favoriteService: ref.notifier(favoritesProvider),
        discoveryLogs: ref.notifier(discoveryLoggerProvider),
      );
    });

class NearbyDevicesService extends ReduxNotifier<NearbyDevicesState> {
  static const Duration noAvatarNegativeTtl = Duration(minutes: 5);
  static const int _maxNegativeCacheEntries = 256;

  final IsolateController _isolateController;
  final FavoritesService _favoriteService;
  final DiscoveryLogger _discoveryLogger;
  final DateTime Function() _now;
  final Set<String> _runningInfoRefreshIps = {};
  final LinkedHashMap<String, DateTime> _noAvatarNegativeCacheUntil = LinkedHashMap();

  /// Survives [ClearFoundDevicesAction] so a refresh does not drop known avatars.
  final Map<String, String> avatarUrlByFingerprint = {};

  NearbyDevicesService({
    required IsolateController isolateController,
    required FavoritesService favoriteService,
    required DiscoveryLogger discoveryLogs,
    DateTime Function()? now,
  }) : _discoveryLogger = discoveryLogs,
       _isolateController = isolateController,
       _favoriteService = favoriteService,
       _now = now ?? DateTime.now;

  String? _negativeCacheKey(Device device) {
    final ip = device.ip;
    if (ip == null || ip.isEmpty || ip == '-' || device.port <= 0) {
      return null;
    }
    final fp = device.fingerprint.trim();
    return fp.isNotEmpty ? '$fp|$ip:${device.port}' : '$ip:${device.port}';
  }

  bool _isNegativelyCached(Device device) {
    final key = _negativeCacheKey(device);
    if (key == null) {
      return false;
    }
    final expiry = _noAvatarNegativeCacheUntil[key];
    if (expiry == null) {
      return false;
    }
    if (!_now().isBefore(expiry)) {
      _noAvatarNegativeCacheUntil.remove(key);
      return false;
    }
    return true;
  }

  void _recordNegativeCache(Device device) {
    final key = _negativeCacheKey(device);
    if (key == null) {
      return;
    }
    _noAvatarNegativeCacheUntil.remove(key);
    _noAvatarNegativeCacheUntil[key] = _now().add(noAvatarNegativeTtl);
    while (_noAvatarNegativeCacheUntil.length > _maxNegativeCacheEntries) {
      _noAvatarNegativeCacheUntil.remove(_noAvatarNegativeCacheUntil.keys.first);
    }
  }

  void _clearNegativeCache(Device device) {
    final key = _negativeCacheKey(device);
    if (key != null) {
      _noAvatarNegativeCacheUntil.remove(key);
    }
  }

  @override
  NearbyDevicesState init() => const NearbyDevicesState(
    runningFavoriteScan: false,
    runningIps: {},
    devices: {},
    signalingDevices: {},
  );
}

/// Binds the UDP port and listens for incoming announcements.
/// This should run forever as long as the app is running.
class StartMulticastListener
    extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  @override
  Future<NearbyDevicesState> reduce() async {
    await for (final device
        in notifier
            ._isolateController
            .state
            .multicastDiscovery!
            .receiveFromIsolate) {
      await dispatchAsync(RegisterDeviceAction(device));
      if (device.avatarUrl == null) {
        unawaited(dispatchAsync(RefreshDeviceInfoAction(device)));
      }
      notifier._discoveryLogger.addLog(
        '[DISCOVER/UDP] ${device.alias} (${device.ip}, model: ${device.deviceModel})',
      );
    }
    return state;
  }
}

/// Removes all found devices from the state.
class ClearFoundDevicesAction
    extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  @override
  NearbyDevicesState reduce() {
    return state.copyWith(devices: {});
  }
}

/// Registers a device in the state.
/// It will override any existing device with the same IP.
class RegisterDeviceAction
    extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final Device device;

  RegisterDeviceAction(this.device);

  @override
  bool get trackOrigin => false;

  @override
  Future<NearbyDevicesState> reduce() async {
    assert(device.ip?.isNotEmpty ?? false, 'IP must not be empty');

    final favoriteDevice = notifier._favoriteService.state.firstWhereOrNull(
      (e) => e.fingerprint == device.fingerprint,
    );
    if (favoriteDevice != null && !favoriteDevice.customAlias) {
      // Update existing favorite with new alias
      await external(notifier._favoriteService).dispatchAsync(
        UpdateFavoriteAction(favoriteDevice.copyWith(alias: device.alias)),
      );
    } else {
      await Future.microtask(() {});
    }
    final existing = state.devices[device.ip!];
    final withCachedAvatar = applyLastKnownAvatar(device, notifier.avatarUrlByFingerprint);
    final mergedRaw = existing != null
        ? mergeDiscoveredDevices(withCachedAvatar, existing)
        : withCachedAvatar;
    final merged = mergedRaw.copyWith(
      capabilities: mergedRaw.capabilities ?? existing?.capabilities,
    );
    rememberDeviceAvatarUrl(merged, notifier.avatarUrlByFingerprint);
    if (merged.avatarUrl != null) {
      notifier._clearNegativeCache(merged);
    }
    unawaited(AvatarService.persistDeviceAvatar(merged));
    return state.copyWith(devices: {...state.devices, device.ip!: merged});
  }
}

/// 补全 UDP 发现可能缺失的设备详情，例如头像 URL。
class RefreshDeviceInfoAction
    extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final Device device;

  RefreshDeviceInfoAction(this.device);

  @override
  bool get trackOrigin => false;

  @override
  Future<NearbyDevicesState> reduce() async {
    final ip = device.ip;
    if (ip == null || ip.isEmpty || ip == '-' || device.port <= 0) {
      await Future.microtask(() {});
      return state;
    }

    if (state.devices[ip]?.avatarUrl != null ||
        notifier._runningInfoRefreshIps.contains(ip) ||
        notifier._isNegativelyCached(device)) {
      await Future.microtask(() {});
      return state;
    }

    notifier._runningInfoRefreshIps.add(ip);
    var gotAvatar = false;
    try {
      final stream = external(notifier._isolateController).dispatchTakeResult(
        IsolateFavoriteHttpDiscoveryAction(
          favorites: [(ip, device.port)],
          https: device.https,
        ),
      );

      await for (final refreshedDevice in stream) {
        if (refreshedDevice.avatarUrl != null) {
          gotAvatar = true;
        }
        notifier._discoveryLogger.addLog(
          '[DISCOVER/TCP] ${refreshedDevice.alias} (${refreshedDevice.ip}, model: ${refreshedDevice.deviceModel})',
        );
        await dispatchAsync(RegisterDeviceAction(refreshedDevice));
      }
      if (gotAvatar) {
        notifier._clearNegativeCache(device);
      } else {
        notifier._recordNegativeCache(device);
      }
    } finally {
      notifier._runningInfoRefreshIps.remove(ip);
    }

    return state;
  }
}

/// Registers a new device found via signaling.
class RegisterSignalingDeviceAction
    extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final Device device;

  RegisterSignalingDeviceAction(this.device);

  @override
  NearbyDevicesState reduce() {
    final Set<Device> existingDevices =
        state.signalingDevices[device.fingerprint]?.toSet() ?? {};
    final existingDevice = existingDevices.firstWhereOrNull(
      (e) => e.signalingId == device.signalingId,
    );
    if (existingDevice != null) {
      existingDevices.remove(existingDevice);
    }
    existingDevices.add(device);

    return state.copyWith(
      signalingDevices: {
        ...state.signalingDevices,
        device.fingerprint: existingDevices,
      },
    );
  }
}

class UnregisterSignalingDeviceAction
    extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final String signalingId;

  UnregisterSignalingDeviceAction(this.signalingId);

  @override
  NearbyDevicesState reduce() {
    return state.copyWith(
      signalingDevices: {
        for (final entry in state.signalingDevices.entries)
          entry.key: entry.value
              .where((e) => e.signalingId != signalingId)
              .toSet(),
      },
    );
  }
}

/// It does not really "scan".
/// It just sends an announcement which will cause a response on every other LocalSend member of the network.
class StartMulticastScan
    extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  @override
  NearbyDevicesState reduce() {
    external(
      notifier._isolateController,
    ).dispatch(IsolateSendMulticastAnnouncementAction());
    return state;
  }
}

/// Scans one particular subnet with traditional HTTP/TCP discovery.
/// This method awaits until the scan is finished.
class StartLegacyScan
    extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final int port;
  final String localIp;
  final bool https;

  StartLegacyScan({
    required this.port,
    required this.localIp,
    required this.https,
  });

  @override
  Future<NearbyDevicesState> reduce() async {
    if (state.runningIps.contains(localIp)) {
      // already running for the same localIp
      await Future.microtask(() {});
      return state;
    }

    dispatch(_SetRunningIpsAction({...state.runningIps, localIp}));

    final stream = external(notifier._isolateController).dispatchTakeResult(
      IsolateInterfaceHttpDiscoveryAction(
        networkInterface: localIp,
        port: port,
        https: https,
      ),
    );

    await for (final device in stream) {
      notifier._discoveryLogger.addLog(
        '[DISCOVER/TCP] ${device.alias} (${device.ip}, model: ${device.deviceModel})',
      );
      await dispatchAsync(RegisterDeviceAction(device));
    }

    return state.copyWith(
      runningIps: state.runningIps.where((ip) => ip != localIp).toSet(),
    );
  }
}

class StartFavoriteScan
    extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final List<FavoriteDevice> devices;
  final bool https;

  StartFavoriteScan({required this.devices, required this.https});

  @override
  Future<NearbyDevicesState> reduce() async {
    if (devices.isEmpty) {
      return state;
    }
    dispatch(_SetRunningFavoriteScanAction(true));

    final stream = external(notifier._isolateController).dispatchTakeResult(
      IsolateFavoriteHttpDiscoveryAction(
        favorites: devices.map((e) => (e.ip, e.port)).toList(),
        https: https,
      ),
    );

    await for (final device in stream) {
      notifier._discoveryLogger.addLog(
        '[DISCOVER/TCP] ${device.alias} (${device.ip}, model: ${device.deviceModel})',
      );
      await dispatchAsync(RegisterDeviceAction(device));
    }

    return state.copyWith(runningFavoriteScan: false);
  }
}

class _SetRunningIpsAction
    extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final Set<String> runningIps;

  _SetRunningIpsAction(this.runningIps);

  @override
  NearbyDevicesState reduce() {
    return state.copyWith(runningIps: runningIps);
  }
}

class _SetRunningFavoriteScanAction
    extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final bool running;

  _SetRunningFavoriteScanAction(this.running);

  @override
  NearbyDevicesState reduce() {
    return state.copyWith(runningFavoriteScan: running);
  }
}

/// Caches probed [PulseDropCapabilities] onto discovered devices so subsequent transfers skip re-probing.
class UpdateDeviceCapabilitiesAction
    extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final String ip;
  final String? fingerprint;
  final PulseDropCapabilities? capabilities;

  UpdateDeviceCapabilitiesAction({
    required this.ip,
    this.fingerprint,
    required this.capabilities,
  });

  @override
  bool get trackOrigin => false;

  @override
  NearbyDevicesState reduce() {
    final existing = state.devices[ip];
    if (existing == null || existing.capabilities == capabilities) {
      return state;
    }
    if (fingerprint != null &&
        fingerprint!.isNotEmpty &&
        existing.fingerprint.isNotEmpty &&
        existing.fingerprint != fingerprint) {
      return state;
    }
    return state.copyWith(
      devices: {
        ...state.devices,
        ip: existing.copyWith(capabilities: capabilities),
      },
    );
  }
}
