import 'dart:async';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/webrtc/signaling_peer_filter.dart';
import 'package:localsend_app/provider/network/webrtc/webrtc_receiver.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/security_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/rust/api/model.dart' as rust;
import 'package:localsend_app/rust/api/webrtc.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';

part 'signaling_provider.mapper.dart';

final _logger = Logger('SignalingService');

typedef SignalingConnectFn =
    Stream<WsServerMessage> Function({
      required String uri,
      required ProposingClientInfo info,
      required String privateKey,
      required FutureOr<void> Function(LsSignalingConnection) onConnection,
    });

@visibleForTesting
String? normalizeSignalingServerUri(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null) {
    return null;
  }
  if (uri.scheme != 'ws' && uri.scheme != 'wss') {
    return null;
  }
  if (!uri.hasAuthority || uri.host.isEmpty) {
    return null;
  }
  return uri.toString();
}

@MappableClass()
class SignalingState with SignalingStateMappable {
  final List<String> signalingServers;
  final List<String> stunServers;
  final Map<String, LsSignalingConnection> connections;

  SignalingState({
    required this.signalingServers,
    required this.stunServers,
    required this.connections,
  });
}

final signalingProvider = ReduxProvider<SignalingService, SignalingState>((ref) {
  return SignalingService(
    persistence: ref.read(persistenceProvider),
    isWebrtcEnabled: () => ref.read(settingsProvider).enableWebrtc,
  );
});

class SignalingService extends ReduxNotifier<SignalingState> {
  final PersistenceService _persistence;
  final SignalingConnectFn _connectFn;
  final bool Function() _isWebrtcEnabled;
  final Map<String, StreamSubscription<WsServerMessage>> _subscriptions = {};
  final Map<String, Completer<void>> _completers = {};
  final Map<String, int> _connectingServerEpochs = {};
  int _connectionEpoch = 0;

  SignalingService({
    required PersistenceService persistence,
    SignalingConnectFn? connectFn,
    bool Function()? isWebrtcEnabled,
  }) : _persistence = persistence,
       _connectFn = connectFn ?? connect,
       _isWebrtcEnabled = isWebrtcEnabled ?? persistence.isWebrtcEnabled;

  bool get isEnabled => _isWebrtcEnabled();

  SignalingConnectFn get connectFn => _connectFn;

  int get connectionEpoch => _connectionEpoch;

  bool isServerConnecting(String signalingServer) => _connectingServerEpochs.containsKey(signalingServer);

  void markConnecting(String signalingServer, int epoch) => _connectingServerEpochs[signalingServer] = epoch;

  void unmarkConnecting(String signalingServer, int epoch) {
    if (_connectingServerEpochs[signalingServer] == epoch) {
      _connectingServerEpochs.remove(signalingServer);
    }
  }

  void registerSubscription(
    String signalingServer,
    StreamSubscription<WsServerMessage> subscription, {
    Completer<void>? completer,
  }) {
    _subscriptions[signalingServer] = subscription;
    if (completer != null) {
      _completers[signalingServer] = completer;
    }
  }

  void unregisterSubscription(
    String signalingServer,
    StreamSubscription<WsServerMessage> subscription,
  ) {
    if (identical(_subscriptions[signalingServer], subscription)) {
      _subscriptions.remove(signalingServer);
      _completers.remove(signalingServer);
    }
  }

  Future<void> cancelAllSubscriptions() async {
    _connectionEpoch++;
    _connectingServerEpochs.clear();
    final subs = _subscriptions.values.toList();
    final completers = _completers.values.toList();
    _subscriptions.clear();
    _completers.clear();

    for (final completer in completers) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
    for (final sub in subs) {
      await sub.cancel();
    }
  }

  @override
  SignalingState init() {
    return SignalingState(
      signalingServers: _persistence.getSignalingServers() ?? ['wss://public.localsend.org/v1/ws'],
      stunServers: _persistence.getStunServers() ?? ['stun:stun.localsend.org:5349'],
      connections: {},
    );
  }
}

class SetupSignalingConnection extends ReduxAction<SignalingService, SignalingState> with GlobalActions {
  final bool force;

  SetupSignalingConnection({this.force = false});

  @override
  SignalingState reduce() {
    if (!force && !notifier.isEnabled) {
      return state;
    }

    final epoch = notifier.connectionEpoch;
    for (final signalingServer in state.signalingServers) {
      if (state.connections.containsKey(signalingServer) || notifier.isServerConnecting(signalingServer)) {
        continue;
      }
      notifier.markConnecting(signalingServer, epoch);
      // ignore: discarded_futures
      global.dispatchAsync(
        _SetupSignalingConnection(
          signalingServer: signalingServer,
          force: force,
          expectedEpoch: epoch,
        ),
      );
    }
    return state;
  }
}

/// Starts an endless running action.
class _SetupSignalingConnection extends AsyncGlobalAction {
  final String signalingServer;
  final bool force;
  final int expectedEpoch;

  _SetupSignalingConnection({
    required this.signalingServer,
    required this.expectedEpoch,
    this.force = false,
  });

  @override
  Future<void> reduce() async {
    final signalingService = ref.notifier(signalingProvider);
    final epoch = expectedEpoch;

    if (signalingService.connectionEpoch != epoch || (!force && !ref.read(settingsProvider).enableWebrtc)) {
      signalingService.unmarkConnecting(signalingServer, epoch);
      return state;
    }

    final targetUri = normalizeSignalingServerUri(signalingServer);
    if (targetUri == null) {
      _logger.warning('Skipping invalid signaling server URI: $signalingServer');
      signalingService.unmarkConnecting(signalingServer, epoch);
      return state;
    }

    final settings = ref.read(settingsProvider);
    final deviceInfo = ref.read(deviceInfoProvider);
    final persistence = ref.read(persistenceProvider);
    final key = await persistence.getOrCreateSignalingKeyPair();

    if (signalingService.connectionEpoch != epoch || (!force && !ref.read(settingsProvider).enableWebrtc)) {
      signalingService.unmarkConnecting(signalingServer, epoch);
      return state;
    }

    if (kDebugMode) {
      print('signaling public key: ${key.publicKey}');
    }

    final completer = Completer<void>();
    LsSignalingConnection? connection;
    ClientInfo? selfClient;
    StreamSubscription<WsServerMessage>? sub;

    try {
      final stream = signalingService.connectFn(
        uri: targetUri,
        info: ProposingClientInfo(
          alias: settings.alias,
          version: protocolVersion,
          deviceModel: deviceInfo.deviceModel,
          deviceType: deviceInfo.deviceType.toRustDeviceType(),
        ),
        privateKey: key.privateKey,
        onConnection: (c) {
          if (signalingService.connectionEpoch != epoch ||
              completer.isCompleted ||
              (!force && !ref.read(settingsProvider).enableWebrtc)) {
            return;
          }
          connection = c;

          ref
              .redux(signalingProvider)
              .dispatch(
                _SetConnectionAction(
                  signalingServer: signalingServer,
                  connection: c,
                  epoch: epoch,
                ),
              );
        },
      );

      late final StreamSubscription<WsServerMessage> activeSub;
      activeSub = stream.listen(
        (message) async {
          if (completer.isCompleted || signalingService.connectionEpoch != epoch) {
            return;
          }
          activeSub.pause();
          try {
            switch (message) {
              case WsServerMessage_Hello():
                selfClient = message.client;
                for (final d in message.peers) {
                  if (completer.isCompleted || signalingService.connectionEpoch != epoch) {
                    break;
                  }
                  if (await isSelfSignalingPeer(
                    peer: d,
                    selfClient: selfClient,
                    publicKey: key.publicKey,
                  )) {
                    continue;
                  }
                  if (completer.isCompleted || signalingService.connectionEpoch != epoch) {
                    break;
                  }
                  ref
                      .redux(nearbyDevicesProvider)
                      .dispatch(
                        RegisterSignalingDeviceAction(
                          d.toDevice(signalingServer),
                        ),
                      );
                }
                break;
              case WsServerMessage_Join(peer: final peer):
              case WsServerMessage_Update(peer: final peer):
                if (await isSelfSignalingPeer(
                  peer: peer,
                  selfClient: selfClient,
                  publicKey: key.publicKey,
                )) {
                  break;
                }
                if (completer.isCompleted || signalingService.connectionEpoch != epoch) {
                  break;
                }
                ref
                    .redux(nearbyDevicesProvider)
                    .dispatch(
                      RegisterSignalingDeviceAction(
                        peer.toDevice(signalingServer),
                      ),
                    );
                break;
              case WsServerMessage_Left():
                ref
                    .redux(nearbyDevicesProvider)
                    .dispatch(
                      UnregisterSignalingDeviceAction(
                        message.peerId.uuid,
                      ),
                    );
                break;
              case WsServerMessage_Offer():
                final activeConnection = connection;
                if (activeConnection == null) {
                  break;
                }
                final provider = ReduxProvider<WebRTCReceiveService, WebRTCReceiveState>((ref) {
                  return WebRTCReceiveService(
                    signalingServer: signalingServer,
                    stunServers: ref.read(signalingProvider).stunServers,
                    connection: activeConnection,
                    offer: message.field0,
                    settings: ref.read(settingsProvider),
                    favorites: ref.read(favoritesProvider),
                    key: ref.read(securityProvider),
                  );
                });

                await ref.redux(provider).dispatchAsync(AcceptOfferAction());
                break;
              case WsServerMessage_Answer():
              case WsServerMessage_Error():
            }
          } catch (e, st) {
            _logger.warning('Error handling signaling message from $targetUri', e, st);
          } finally {
            activeSub.resume();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          _logger.warning('Signaling stream error for $targetUri', error, stackTrace);
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onDone: () {
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        cancelOnError: true,
      );
      sub = activeSub;

      signalingService.registerSubscription(signalingServer, activeSub, completer: completer);
      await completer.future;
    } finally {
      if (sub != null) {
        signalingService.unregisterSubscription(signalingServer, sub);
        await sub.cancel();
      }
      signalingService.unmarkConnecting(signalingServer, epoch);
      if (signalingService.connectionEpoch == epoch) {
        ref.redux(signalingProvider).dispatch(_RemoveConnectionAction(signalingServer: signalingServer, epoch: epoch));
      }
    }

    return state;
  }
}

class DisconnectSignalingAction extends AsyncGlobalAction {
  @override
  Future<void> reduce() async {
    final signalingService = ref.notifier(signalingProvider);
    await signalingService.cancelAllSubscriptions();
    ref.redux(signalingProvider).dispatch(_ClearConnectionsAction());

    final signalingDevices = ref.read(nearbyDevicesProvider).signalingDevices.values.expand((s) => s).toList();
    for (final device in signalingDevices) {
      final signalingId = device.signalingId;
      if (signalingId != null) {
        ref.redux(nearbyDevicesProvider).dispatch(UnregisterSignalingDeviceAction(signalingId));
      }
    }
    return state;
  }
}

class _ClearConnectionsAction extends ReduxAction<SignalingService, SignalingState> {
  @override
  SignalingState reduce() {
    return state.copyWith(connections: {});
  }
}

class _SetConnectionAction extends ReduxAction<SignalingService, SignalingState> {
  final String signalingServer;
  final LsSignalingConnection connection;
  final int epoch;

  _SetConnectionAction({
    required this.signalingServer,
    required this.connection,
    required this.epoch,
  });

  @override
  SignalingState reduce() {
    if (notifier.connectionEpoch != epoch) {
      return state;
    }
    return state.copyWith(
      connections: {
        ...state.connections,
        signalingServer: connection,
      },
    );
  }
}

class _RemoveConnectionAction extends ReduxAction<SignalingService, SignalingState> {
  final String signalingServer;
  final int epoch;

  _RemoveConnectionAction({
    required this.signalingServer,
    required this.epoch,
  });

  @override
  SignalingState reduce() {
    if (notifier.connectionEpoch != epoch) {
      return state;
    }
    return state.copyWith(
      connections: {
        for (final entry in state.connections.entries)
          if (entry.key != signalingServer) entry.key: entry.value,
      },
    );
  }
}

extension ClientInfoExt on ClientInfo {
  Device toDevice(String signalingServer) {
    return Device(
      signalingId: id.uuid,
      ip: null,
      version: version,
      port: -1,
      https: false,
      fingerprint: token,
      alias: alias,
      deviceModel: deviceModel,
      avatarUrl: null,
      deviceType: deviceType?.toDeviceType() ?? DeviceType.desktop,
      download: false,
      discoveryMethods: {
        SignalingDiscovery(
          signalingServer: signalingServer,
        ),
      },
    );
  }
}

extension on rust.DeviceType {
  DeviceType toDeviceType() {
    return switch (this) {
      rust.DeviceType.mobile => DeviceType.mobile,
      rust.DeviceType.desktop => DeviceType.desktop,
      rust.DeviceType.web => DeviceType.web,
      rust.DeviceType.headless => DeviceType.headless,
      rust.DeviceType.server => DeviceType.server,
    };
  }
}

extension on DeviceType {
  rust.DeviceType toRustDeviceType() {
    return switch (this) {
      DeviceType.mobile => rust.DeviceType.mobile,
      DeviceType.desktop => rust.DeviceType.desktop,
      DeviceType.web => rust.DeviceType.web,
      DeviceType.headless => rust.DeviceType.headless,
      DeviceType.server => rust.DeviceType.server,
    };
  }
}
