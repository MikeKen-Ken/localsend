import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:common/constants.dart';
import 'package:common/isolate.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/file_conflict_strategy.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/server/web_workspace_state.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/receive_controller.dart';
import 'package:localsend_app/provider/network/server/controller/send_controller.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_workspace_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/security_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/alias_generator.dart';
import 'package:localsend_app/util/native/rust_dual_gateway.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:uuid/uuid.dart';

final _logger = Logger('Server');

/// This provider runs the server and provides the current server state.
/// It is a singleton provider, so only one server can be running at a time.
/// The server state is null if the server is not running.
/// The server can receive files (since v1) and send files (since v2).
final serverProvider = NotifierProvider<ServerService, ServerState?>(
  (ref) {
    return ServerService();
  },
  onChanged: (_, next, ref) {
    final settings = ref.read(settingsProvider);
    final syncState = ref.read(parentIsolateProvider).syncState;
    final resolvedAvatarUrl = AvatarService.resolveAvatarUrl(
      externalAvatarUrl: settings.avatarUrl,
      hasLocalAvatar: ref.read(avatarLocalProvider) > 0,
      localAvatarRevision: ref.read(avatarLocalProvider),
      localIp: ref.read(localIpProvider).localIps.firstOrNull,
      port: next?.port ?? settings.port,
      https: next?.https ?? settings.https,
    );
    final syncStatePrev = (syncState.alias, syncState.avatarUrl, syncState.port, syncState.protocol, syncState.serverRunning, syncState.download);
    final syncStateNext = (
      next?.alias ?? settings.alias,
      resolvedAvatarUrl,
      next?.port ?? settings.port,
      (next?.https ?? settings.https) ? ProtocolType.https : ProtocolType.http,
      next != null,
      next?.webSendState != null,
    );

    if (syncStatePrev == syncStateNext) {
      return;
    }

    ref
        .redux(parentIsolateProvider)
        .dispatch(
          IsolateSyncServerStateAction(
            alias: syncStateNext.$1,
            avatarUrl: syncStateNext.$2,
            port: syncStateNext.$3,
            protocol: syncStateNext.$4,
            serverRunning: syncStateNext.$5,
            download: syncStateNext.$6,
          ),
        );
  },
);

class ServerService extends Notifier<ServerState?> {
  late final _serverUtils = ServerUtils(
    refFunc: () => ref,
    getState: () => state!,
    getStateOrNull: () => state,
    setState: (builder) => state = builder(state),
  );

  late final _receiveController = ReceiveController(_serverUtils);
  late final _sendController = SendController(_serverUtils);
  late final _webReceiveController = WebReceiveController(_serverUtils);
  late final _webWorkspaceController = WebWorkspaceController(_serverUtils);
  late final _shortCodeController = ShortCodeController(
    _serverUtils,
    getHttpSharePort: () => state?.dualProtocolEnabled == true ? state?.port : _sendController.httpSharePort,
    getHttpReceivePort: () => state?.dualProtocolEnabled == true ? state?.port : _webReceiveController.httpReceivePort,
    getHttpWorkspacePort: () => state?.dualProtocolEnabled == true ? state?.port : _webWorkspaceController.httpWorkspacePort,
  );

  RustDualGatewayHandle? _dualGatewayHandle;

  ServerService();

  @override
  ServerState? init() {
    return null;
  }

  /// Starts the server from user settings.
  Future<ServerState?> startServerFromSettings() async {
    final settings = ref.read(settingsProvider);
    return startServer(
      alias: settings.alias,
      port: settings.port,
      https: settings.https,
    );
  }

    var _lifecycleTail = Future<void>.value();

  Future<T> _enqueueLifecycle<T>(Future<T> Function() op) {
    final completer = Completer<T>();
    _lifecycleTail = _lifecycleTail.then((_) async {
      try {
        completer.complete(await op());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Starts the server.
  Future<ServerState?> startServer({
    required String alias,
    required int port,
    required bool https,
  }) =>
      _enqueueLifecycle(() => _startServerImpl(alias: alias, port: port, https: https));

  Future<ServerState?> _startServerImpl({
    required String alias,
    required int port,
    required bool https,
  }) async {
    if (state != null) {
      _logger.info('Server already running.');
      return null;
    }

    alias = alias.trim();
    if (alias.isEmpty) {
      alias = generateRandomAlias();
    }

    if (port < 0 || port > 65535) {
      port = defaultPort;
    }

    final router = SimpleServerRouteBuilder();
    final fingerprint = ref.read(securityProvider).certificateHash;
    _receiveController.installRoutes(
      router: router,
      alias: alias,
      port: port,
      https: https,
      fingerprint: fingerprint,
      showToken: ref.read(settingsProvider).showToken,
    );
    _sendController.installRoutes(
      router: router,
      alias: alias,
      fingerprint: fingerprint,
      installRootRoute: false,
    );
    _webReceiveController.installRoutes(
      router: router,
      alias: alias,
    );
    _webWorkspaceController.installRoutes(
      router: router,
      alias: alias,
    );
    _shortCodeController.installRoutes(
      router: router,
      alias: alias,
      scope: ShortCodeScope.all,
    );

    _logger.info('Starting server...');

    SimpleServer? server;
    var boundPort = port;
    var dualProtocolEnabled = false;

    if (https) {
      final securityContext = ref.read(securityProvider);
      final proxySecret = const Uuid().v4();
      final loopbackHttp = await bindDualStackHttpServer(
        port: 0,
        addressOverride: InternetAddress.loopbackIPv4,
      );
      final loopbackSimple = SimpleServer.start(
        server: loopbackHttp,
        routes: router,
        trustedProxySecret: proxySecret,
      );

      final gatewayHandle = await RustDualGateway.tryStart(
        listenPort: port,
        upstreamPort: loopbackHttp.port,
        proxySecret: proxySecret,
        certPem: securityContext.certificate,
        keyPem: securityContext.privateKey,
      );

      if (gatewayHandle != null) {
        _dualGatewayHandle = gatewayHandle;
        server = loopbackSimple;
        boundPort = gatewayHandle.boundPort;
        dualProtocolEnabled = true;
        _logger.info(
          'Rust dual-protocol gateway started. (Port: $boundPort, HTTP+HTTPS same port, ipv6: ${gatewayHandle.ipv6Enabled}, upstream: ${loopbackHttp.port})',
        );
      } else {
        await loopbackSimple.close();
      }
    }

    if (server == null) {
      final HttpServer httpServer;
      if (https) {
        final securityContext = ref.read(securityProvider);
        httpServer = await bindDualStackHttpServer(
          port: port,
          securityContext: SecurityContext()
            ..usePrivateKeyBytes(securityContext.privateKey.codeUnits)
            ..useCertificateChainBytes(securityContext.certificate.codeUnits),
        );
        boundPort = httpServer.port;
        _logger.info('Server started. (Port: $boundPort, HTTPS dual-stack)');
      } else {
        httpServer = await bindDualStackHttpServer(port: port);
        boundPort = httpServer.port;
        _logger.info('Server started. (Port: $boundPort, HTTP dual-stack)');
      }
      server = SimpleServer.start(server: httpServer, routes: router);
    }

    final newServerState = ServerState(
      httpServer: server,
      alias: alias,
      port: boundPort,
      https: https,
      session: null,
      webSendState: null,
      dualProtocolEnabled: dualProtocolEnabled,
      pinAttempts: {},
    );

    state = newServerState;
    return newServerState;
  }

  Future<void> stopServer() => _enqueueLifecycle(_stopServerImpl);

  Future<void> _stopServerImpl() async {
    _logger.info('Stopping server...');
    await _webWorkspaceController.clearWebWorkspace();
    await _webReceiveController.clearWebReceive();
    await _sendController.clearWebSend();
    await _dualGatewayHandle?.stop();
    _dualGatewayHandle = null;
    await state?.httpServer.close();
    state = null;
    _logger.info('Server stopped.');
  }

  Future<ServerState?> restartServerFromSettings() => _enqueueLifecycle(() async {
        await _stopServerImpl();
        return await _startServerImpl(
          alias: ref.read(settingsProvider).alias,
          port: ref.read(settingsProvider).port,
          https: ref.read(settingsProvider).https,
        );
      });

  Future<ServerState?> restartServer({required String alias, required int port, required bool https}) =>
      _enqueueLifecycle(() async {
        await _stopServerImpl();
        return await _startServerImpl(alias: alias, port: port, https: https);
      });

  void acceptFileRequest(Map<String, String> fileNameMap) {
    _receiveController.acceptFileRequest(fileNameMap);
  }

  void declineFileRequest() {
    _receiveController.declineFileRequest();
  }

  /// Updates the destination directory for the current session.
  void setSessionDestinationDir(String destinationDirectory) {
    _receiveController.setSessionDestinationDir(destinationDirectory);
  }

  /// Updates the save to gallery setting for the current session.
  void setSessionSaveToGallery(bool saveToGallery) {
    _receiveController.setSessionSaveToGallery(saveToGallery);
  }

  /// Updates the file conflict strategy for the current receive session.
  void setSessionConflictStrategy(FileConflictStrategy strategy) {
    _receiveController.setSessionConflictStrategy(strategy);
  }

  /// In addition to [closeSession], this method also cancels incoming requests.
  void cancelSession() {
    _receiveController.cancelSession();
  }

  /// Clears the session.
  void closeSession() {
    _receiveController.closeSession();
  }

  /// Initializes the web send state.
  Future<void> initializeWebSend(
    List<CrossFile> files, {
    int? maxUses,
    bool quickShare = false,
    Duration? expiry,
  }) =>
      _enqueueLifecycle(
        () => _sendController.initializeWebSend(
          files: files,
          maxUses: maxUses,
          quickShare: quickShare,
          expiry: expiry,
        ),
      );

  /// Plain-HTTP port for browser QR downloads when the main server uses HTTPS.
  int? get httpSharePort => _sendController.httpSharePort;

  /// Clears the web send state without stopping the server.
  void clearWebSend() {
    unawaited(_enqueueLifecycle(_sendController.clearWebSend));
  }

  /// Updates the web send pin.
  void setWebSendPin(String? pin) {
    state = state?.copyWith(
      webSendState: state?.webSendState?.copyWith(
        pin: pin,
      ),
    );
  }

  /// Updates the auto accept setting for web send.
  void setWebSendAutoAccept(bool autoAccept) {
    state = state?.copyWith(
      webSendState: state?.webSendState?.copyWith(
        autoAccept: autoAccept,
      ),
    );
  }

  /// Updates the max uses limit for web send without rotating token or short code.
  void setWebSendMaxUses(int? maxUses) {
    final current = state?.webSendState;
    if (current == null) {
      return;
    }
    state = state?.copyWith(
      webSendState: current.copyWith(
        maxUses: maxUses,
      ),
    );
  }

  /// Accepts the web send request.
  void acceptWebSendRequest(String sessionId) {
    _sendController.acceptRequest(sessionId);
  }

  /// Declines the web send request.
  void declineWebSendRequest(String sessionId) {
    _sendController.declineRequest(sessionId);
  }

  /// Plain-HTTP port for browser uploads when the main server uses HTTPS.
  int? get httpReceivePort => _webReceiveController.httpReceivePort;

  /// Initializes a temporary token-protected web receive session.
  Future<void> initializeWebReceive({
    int? maxUses = defaultWebReceiveMaxUses,
    Duration? expiry = defaultWebReceiveExpiry,
    bool autoAccept = false,
    String? pin,
  }) =>
      _enqueueLifecycle(
        () => _webReceiveController.initializeWebReceive(
          maxUses: maxUses,
          expiry: expiry,
          autoAccept: autoAccept,
          pin: pin,
        ),
      );

  /// Closes the web receive session and its companion HTTP server if any.
  Future<void> clearWebReceive() => _enqueueLifecycle(_webReceiveController.clearWebReceive);

  /// Rotates the share token, immediately invalidating previously shared links.
  void regenerateWebReceiveToken({Duration? expiry}) {
    _webReceiveController.regenerateWebReceiveToken(expiry: expiry);
  }

  /// Rotates only the 6-digit short code for web receive without invalidating QR/link tokens.
  void regenerateWebReceiveShortCode() {
    _webReceiveController.regenerateWebReceiveShortCode();
  }

  /// Rotates only the 6-digit short code for web send without invalidating QR/link tokens.
  void regenerateWebSendShortCode() {
    _sendController.regenerateWebSendShortCode();
  }

  void setWebReceivePin(String? pin) {
    _webReceiveController.setWebReceivePin(pin);
  }

  void setWebReceiveAutoAccept(bool autoAccept) {
    _webReceiveController.setWebReceiveAutoAccept(autoAccept);
  }

  void setWebReceiveMaxUses(int? maxUses) {
    _webReceiveController.setWebReceiveMaxUses(maxUses);
  }

  void setWebReceiveExpiry(Duration? expiry) {
    _webReceiveController.setWebReceiveExpiry(expiry);
  }

  void acceptWebReceiveRequest(String sessionId) {
    _webReceiveController.acceptWebReceiveRequest(sessionId);
  }

  void declineWebReceiveRequest(String sessionId) {
    _webReceiveController.declineWebReceiveRequest(sessionId);
  }

  void cancelWebReceiveSession(String sessionId) {
    _webReceiveController.cancelWebReceiveSession(sessionId);
  }

  /// Plain-HTTP port for Web Workspace when main server uses HTTPS.
  int? get httpWorkspacePort => _webWorkspaceController.httpWorkspacePort;

  Future<void> initializeWebWorkspace({
    List<CrossFile> initialFiles = const [],
    Duration? expiry = defaultWebWorkspaceExpiry,
    bool autoCopyClipboard = true,
    bool autoAcceptUploads = true,
    String? pin,
  }) =>
      _enqueueLifecycle(
        () => _webWorkspaceController.initializeWebWorkspace(
          initialFiles: initialFiles,
          expiry: expiry,
          autoCopyClipboard: autoCopyClipboard,
          autoAcceptUploads: autoAcceptUploads,
          pin: pin,
        ),
      );

  Future<void> clearWebWorkspace() => _enqueueLifecycle(_webWorkspaceController.clearWebWorkspace);

  void addWebWorkspaceSharedFiles(List<CrossFile> files) {
    _webWorkspaceController.addSharedFiles(files);
  }

  void removeWebWorkspaceSharedFile(String fileId) {
    _webWorkspaceController.removeSharedFile(fileId);
  }

  void clearWebWorkspaceSharedFiles() {
    _webWorkspaceController.clearSharedFiles();
  }

  void pushWebWorkspaceClipboard(String text) {
    _webWorkspaceController.pushHostClipboard(text);
  }

  void clearWebWorkspaceClipboard() {
    _webWorkspaceController.clearClipboardEntries();
  }

  void setWebWorkspaceAutoCopyClipboard(bool enabled) {
    _webWorkspaceController.setAutoCopyClipboard(enabled);
  }

  void setWebWorkspaceAutoAcceptUploads(bool enabled) {
    _webWorkspaceController.setAutoAcceptUploads(enabled);
  }

  void setWebWorkspacePin(String? pin) {
    _webWorkspaceController.setPin(pin);
  }

  void setWebWorkspaceDestinationDir(String directoryPath) {
    _webWorkspaceController.setDestinationDirectory(directoryPath);
  }

  void regenerateWebWorkspaceShortCode() {
    _webWorkspaceController.regenerateShortCode();
  }

  Future<void> regenerateWebWorkspaceToken({Duration? expiry}) async {
    await _webWorkspaceController.regenerateToken(expiry: expiry);
  }

  void acceptWebWorkspaceUpload(String fileId) {
    _webWorkspaceController.acceptUpload(fileId);
  }

  void declineWebWorkspaceUpload(String fileId) {
    _webWorkspaceController.declineUpload(fileId);
  }

  void setWebWorkspacePermission(WebWorkspacePermission permission) {
    _webWorkspaceController.setPermission(permission);
  }

  void setWebWorkspaceExpiry(Duration? expiry) {
    _webWorkspaceController.setExpiry(expiry);
  }

  Future<void> kickWebWorkspaceClient(String clientId) async {
    await _webWorkspaceController.kickClient(clientId);
  }
}

// Below is a first prototype of mTLS (mutual TLS).
// Problem:
// - we cannot request client certificates while ignoring errors

// Future<HttpServer> _startServer({
//   required Router router,
//   required int port,
//   required SecurityContext? securityContext,
// }) async {
//   const address = '0.0.0.0';
//   final server = await (securityContext == null
//       ? HttpServer.bind(address, port)
//       : HttpServer.bindSecure(
//     address,
//     port,
//     securityContext,
//     requestClientCertificate: true,
//   ));
//
//   final stream = server.map((request) {
//     print('Request Cert: ${request.certificate?.pem}');
//     return request;
//   });
//
//   serveRequests(stream, router);
//   return server;
// }
