import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:common/api_route_builder.dart';
import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/info_dto.dart';
import 'package:common/model/dto/info_register_dto.dart';
import 'package:common/model/dto/prepare_upload_request_dto.dart';
import 'package:common/model/dto/prepare_upload_response_dto.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:common/model/dto/register_dto.dart';
import 'package:common/model/file_conflict_strategy.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/features/avatar/avatar_server_helper.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/model/state/server/receiving_file.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/pages/progress_page.dart';
import 'package:localsend_app/pages/receive_page.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:localsend_app/provider/network/app_chunked_transfer_client.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/controller/common.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/selection/selected_receiving_files_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/file_saver.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/tray_helper.dart';
import 'package:localsend_app/util/rust.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/widget/dialogs/open_file_dialog.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:uuid/uuid.dart';
import 'package:window_manager/window_manager.dart';

const _uuid = Uuid();

final _logger = Logger('ReceiveController');

class _ReceiveAbortedException implements Exception {
  final String reason;
  const _ReceiveAbortedException(this.reason);
  @override
  String toString() => 'Receive aborted: $reason';
}

class _ReceivePausedException implements Exception {
  const _ReceivePausedException();
}

const PulseDropCapabilities _localPulseCapabilities = PulseDropCapabilities(
  protocol: 1,
  chunkedUpload: true,
  chunkSize: kDefaultWebUploadChunkSize,
  sha256Skip: true,
  emptyDirs: true,
);

String? _sanitizeRelativeEmptyDirectory(String raw) {
  if (raw.isEmpty || raw.contains('\x00') || raw.contains('\\')) {
    return null;
  }
  if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(raw)) {
    return null;
  }
  if (raw.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(raw)) {
    return null;
  }
  final segments = raw.split('/');
  if (segments.isEmpty || segments.length > 16) {
    return null;
  }
  for (final seg in segments) {
    if (seg.isEmpty || seg == '.' || seg == '..' || seg.contains(':')) {
      return null;
    }
    if (RegExp(r'[*?"<>|]').hasMatch(seg)) {
      return null;
    }
  }
  final joined = segments.join('/');
  if (utf8.encode(joined).length > 512) {
    return null;
  }
  return joined;
}

class _PendingReceiveFileUpdate {
  final FileStatus status;
  final String? path;
  final bool savedToGallery;
  final String? errorMessage;

  const _PendingReceiveFileUpdate({
    required this.status,
    required this.path,
    required this.savedToGallery,
    required this.errorMessage,
  });
}

/// Handles all requests for receiving files.
class ReceiveController {
  static const Duration _batchFlushInterval = Duration(milliseconds: 50);

  final ServerUtils server;
  final ChunkedUploadStore _chunkedStore;
  final Future<String> Function() _cacheDirectoryProvider;
  final Set<String> _inFlightUploadFileIds = <String>{};
  final Set<String> _abortedSessionIds = <String>{};
  final Set<String> _pausedSessionIds = <String>{};
  String? _pendingSessionId;
  final Map<String, _PendingReceiveFileUpdate> _pendingUpdates = <String, _PendingReceiveFileUpdate>{};
  Set<String>? _remainingUnfinishedIds;
  Timer? _batchFlushTimer;

  ReceiveController(
    this.server, {
    ChunkedUploadStore? chunkedStore,
    Future<String> Function()? cacheDirectoryProvider,
  })  : _cacheDirectoryProvider = cacheDirectoryProvider ?? getCacheDirectory,
        _chunkedStore = chunkedStore ??
            ChunkedUploadStore(
              cacheDirectoryProvider: cacheDirectoryProvider ?? getCacheDirectory,
            );

  void _ensureSessionTracking(ReceiveSessionState session) {
    if (_pendingSessionId == session.sessionId && _remainingUnfinishedIds != null) {
      return;
    }
    _batchFlushTimer?.cancel();
    _batchFlushTimer = null;
    _pendingUpdates.clear();
    _pendingSessionId = session.sessionId;
    _remainingUnfinishedIds = session.files.values
        .where((f) => f.status == FileStatus.queue || f.status == FileStatus.sending)
        .map((f) => f.file.id)
        .toSet();
  }

  void _flushPendingUpdates(String sessionId) {
    _batchFlushTimer?.cancel();
    _batchFlushTimer = null;
    if (_pendingSessionId != sessionId || _pendingUpdates.isEmpty) {
      return;
    }
    final batch = Map<String, _PendingReceiveFileUpdate>.from(_pendingUpdates);
    _pendingUpdates.clear();
    server.setState((oldState) {
      final currentSession = oldState?.session;
      if (currentSession == null || currentSession.sessionId != sessionId) {
        return oldState;
      }
      final updatedFiles = {...currentSession.files};
      for (final entry in batch.entries) {
        final existing = updatedFiles[entry.key];
        if (existing == null) {
          continue;
        }
        updatedFiles[entry.key] = existing.copyWith(
          status: entry.value.status,
          path: entry.value.path,
          savedToGallery: entry.value.savedToGallery,
          errorMessage: entry.value.errorMessage,
        );
      }
      return oldState!.copyWith(
        session: currentSession.copyWith(files: updatedFiles),
      );
    });
  }

  void _clearBatchBuffers() {
    _batchFlushTimer?.cancel();
    _batchFlushTimer = null;
    _pendingUpdates.clear();
    _remainingUnfinishedIds = null;
    _pendingSessionId = null;
  }

  void _markSessionAborted(String sessionId) {
    if (_abortedSessionIds.length > 128) {
      _abortedSessionIds.remove(_abortedSessionIds.first);
    }
    _abortedSessionIds.add(sessionId);
  }

  Stream<Uint8List> _guardReceiveStream(Stream<Uint8List> source, String sessionId) async* {
    await for (final chunk in source) {
      if (_pausedSessionIds.contains(sessionId) || server.getStateOrNull()?.session?.status == SessionStatus.paused) {
        throw const _ReceivePausedException();
      }
      if (_abortedSessionIds.contains(sessionId)) {
        throw const _ReceiveAbortedException('Session canceled or closed');
      }
      yield chunk;
    }
    if (_pausedSessionIds.contains(sessionId) || server.getStateOrNull()?.session?.status == SessionStatus.paused) {
      throw const _ReceivePausedException();
    }
    if (_abortedSessionIds.contains(sessionId)) {
      throw const _ReceiveAbortedException('Session canceled or closed');
    }
  }

  void _pushReceivePageSync(ViewProvider<ReceivePageVm> receiveProvider) {
    try {
      final ctx = Routerino.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        unawaited(ctx.push(() => ReceivePage(receiveProvider)));
      }
    } catch (_) {}
  }

  Future<void> _pushProgressAfterAccept(String sessionId) async {
    try {
      final ctx = Routerino.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        await ctx.pushAndRemoveUntilImmediately(
          removeUntil: ReceivePage,
          builder: () => ProgressPage(
            showAppBar: false,
            closeSessionOnClose: true,
            sessionId: sessionId,
          ),
        );
      }
    } catch (_) {}
  }

  void _pushQuickSaveProgressSync(String sessionId) {
    try {
      final ctx = Routerino.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        unawaited(
          ctx.pushImmediately(
            () => ProgressPage(
              showAppBar: false,
              closeSessionOnClose: true,
              sessionId: sessionId,
            ),
          ),
        );
      }
    } catch (_) {}
  }

  void _pushHomeAndOpenFileSync({
    String? lastFilePath,
    FileType? lastFileType,
    bool lastSavedToGallery = false,
  }) {
    try {
      final ctx = Routerino.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        unawaited(
          ctx.pushRootImmediately(() => const HomePage(initialTab: HomeTab.receive, appStart: false)),
        );
        if (lastFilePath != null && lastFilePath.isNotEmpty && lastFileType != null) {
          unawaited(
            OpenFileDialog.open(
              ctx,
              filePath: lastFilePath,
              fileType: lastFileType,
              openGallery: lastSavedToGallery,
            ),
          );
        }
      }
    } catch (_) {}
  }

  /// Installs all routes for receiving files.
  void installRoutes({
    required SimpleServerRouteBuilder router,
    required String alias,
    required int port,
    required bool https,
    required String fingerprint,
    required String showToken,
  }) {
    HttpRequestHandler guardHttps(HttpRequestHandler handler) {
      if (!https) {
        return handler;
      }
      return (HttpRequest request) async {
        if (!request.isSecureOrigin) {
          return await request.respondJson(HttpStatus.upgradeRequired, message: 'HTTPS is required.');
        }
        return await handler(request);
      };
    }

    router.get(ApiRoute.info.v1, (HttpRequest request) async {
      return await _infoHandler(request: request, alias: alias, fingerprint: fingerprint);
    });

    router.get(ApiRoute.info.v2, (HttpRequest request) async {
      return await _infoHandler(request: request, alias: alias, fingerprint: fingerprint);
    });

    // An upgraded version of /info
    router.postJson(
      ApiRoute.register.v1,
      guardHttps((HttpRequest request) async {
        return await _registerHandler(request: request, alias: alias, port: port, https: https, fingerprint: fingerprint);
      }),
    );

    router.postJson(
      ApiRoute.register.v2,
      guardHttps((HttpRequest request) async {
        return await _registerHandler(request: request, alias: alias, port: port, https: https, fingerprint: fingerprint);
      }),
    );

    router.postJson(
      ApiRoute.prepareUpload.v1,
      guardHttps((HttpRequest request) async {
        return await _prepareUploadHandler(request: request, port: port, https: https, v2: false);
      }),
    );

    router.postJson(
      ApiRoute.prepareUpload.v2,
      guardHttps((HttpRequest request) async {
        return await _prepareUploadHandler(request: request, port: port, https: https, v2: true);
      }),
    );

    router.post(
      ApiRoute.upload.v1,
      guardHttps((HttpRequest request) async {
        return await _uploadHandler(request: request, v2: false);
      }),
    );

    router.post(
      ApiRoute.upload.v2,
      guardHttps((HttpRequest request) async {
        return await _uploadHandler(request: request, v2: true);
      }),
    );

    router.get(
      ApiRoute.uploadStatus.v2,
      guardHttps((HttpRequest request) async {
        return await _uploadStatusHandler(request);
      }),
    );

    router.post(
      ApiRoute.uploadChunk.v2,
      guardHttps((HttpRequest request) async {
        return await _uploadChunkHandler(request);
      }),
    );

    router.postJson(
      ApiRoute.uploadFinish.v2,
      guardHttps((HttpRequest request) async {
        return await _uploadFinishHandler(request);
      }),
    );

    router.post(
      ApiRoute.pause.v2,
      guardHttps((HttpRequest request) async {
        return await _pauseHandler(request);
      }),
    );

    router.post(
      ApiRoute.cancel.v1,
      guardHttps((HttpRequest request) async {
        return await _cancelHandler(request: request, v2: false);
      }),
    );

    router.post(
      ApiRoute.cancel.v2,
      guardHttps((HttpRequest request) async {
        return await _cancelHandler(request: request, v2: true);
      }),
    );

    router.postJson(
      ApiRoute.show.v1,
      guardHttps((HttpRequest request) async {
        return await _showHandler(request: request, showToken: showToken);
      }),
    );

    router.postJson(
      ApiRoute.show.v2,
      guardHttps((HttpRequest request) async {
        return await _showHandler(request: request, showToken: showToken);
      }),
    );

    router.get(ApiRoute.avatar.v1, (HttpRequest request) async {
      return await _avatarHandler(request);
    });

    router.get(ApiRoute.avatar.v2, (HttpRequest request) async {
      return await _avatarHandler(request);
    });
  }

  Future<void> _avatarHandler(HttpRequest request) async {
    final bytes = await AvatarService.readLocalAvatarBytes();
    if (bytes == null) {
      return request.respondJson(404, message: 'Avatar not found');
    }

    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType('image', 'png')
      ..add(bytes);
    await request.response.close();
  }

  Future<void> _infoHandler({
    required HttpRequest request,
    required String alias,
    required String fingerprint,
  }) async {
    final senderFingerprint = request.uri.queryParameters['fingerprint'];
    if (senderFingerprint == fingerprint) {
      // "I talked to myself lol"
      return await request.respondJson(412, message: 'Self-discovered');
    }

    final deviceInfo = server.ref.read(deviceInfoProvider);
    final avatarUrl = resolveAvatarUrlForServer(server);

    final dto = InfoDto(
      alias: alias,
      version: protocolVersion,
      deviceModel: deviceInfo.deviceModel,
      avatarUrl: avatarUrl,
      deviceType: deviceInfo.deviceType,
      fingerprint: fingerprint,
      download: server.getState().webSendState != null,
      capabilities: _localPulseCapabilities,
    );

    return await request.respondJson(200, body: dto.toJson());
  }

  Future<void> _registerHandler({
    required HttpRequest request,
    required String alias,
    required String fingerprint,
    required int port,
    required bool https,
  }) async {
    final payload = await request.readStringBoundedOrRespond413(64 * 1024);
    if (payload == null) {
      return;
    }
    final RegisterDto requestDto;
    try {
      requestDto = RegisterDto.fromJson(jsonDecode(payload));
    } catch (e) {
      return await request.respondJson(400, message: 'Request body malformed');
    }

    if (requestDto.fingerprint == fingerprint) {
      // "I talked to myself lol"
      return await request.respondJson(412, message: 'Self-discovered');
    }

    // Save device information
    await server.ref
        .redux(nearbyDevicesProvider)
        .dispatchAsync(RegisterDeviceAction(requestDto.toDevice(request.ip, port, https, HttpDiscovery(ip: request.ip))));
    server.ref.notifier(discoveryLoggerProvider).addLog('[DISCOVER/TCP] Received "/register" HTTP request: ${requestDto.alias} (${request.ip})');

    final deviceInfo = server.ref.read(deviceInfoProvider);
    final avatarUrl = resolveAvatarUrlForServer(server);

    final responseDto = InfoDto(
      alias: alias,
      version: protocolVersion,
      deviceModel: deviceInfo.deviceModel,
      avatarUrl: avatarUrl,
      deviceType: deviceInfo.deviceType,
      fingerprint: fingerprint,
      download: server.getState().webSendState != null,
      capabilities: _localPulseCapabilities,
    );

    return await request.respondJson(200, body: responseDto.toJson());
  }

  Future<void> _prepareUploadHandler({
    required HttpRequest request,
    required int port,
    required bool https,
    required bool v2,
  }) async {
    if (server.getState().session != null) {
      // block incoming requests when we are already in a session
      return await request.respondJson(409, message: 'Blocked by another session');
    }

    final pinCorrect = await checkPinWithAtomicUpdate(
      pin: server.ref.read(settingsProvider).receivePin,
      readPinAttempts: () => server.getStateOrNull()?.pinAttempts ?? const {},
      updatePinAttempts: (updater) {
        server.setState(
          (oldState) => oldState?.copyWith(pinAttempts: updater(oldState.pinAttempts)),
        );
      },
      request: request,
    );
    if (!pinCorrect) {
      return;
    }

    final PrepareUploadRequestDto dto;
    try {
      final payload = await request.readStringBoundedOrRespond413(2 * 1024 * 1024);
      if (payload == null) {
        return;
      }
      dto = PrepareUploadRequestDto.fromJson(jsonDecode(payload));
    } catch (e) {
      return await request.respondJson(400, message: 'Request body malformed');
    }

    final requestedEmptyDirs = dto.pulsedrop?.emptyDirectories ?? const <String>[];
    final validatedEmptyDirs = requestedEmptyDirs
        .map(_sanitizeRelativeEmptyDirectory)
        .whereType<String>()
        .toList(growable: false);

    if (dto.files.isEmpty && validatedEmptyDirs.isEmpty) {
      // block empty requests (at least one file or validated empty directory is required)
      return await request.respondJson(400, message: 'Request must contain at least one file');
    }

    final settings = server.ref.read(settingsProvider);
    final destinationDir = settings.destination ?? await getDefaultDestinationDirectory();
    final cacheDir = await _cacheDirectoryProvider();
    final sessionId = _uuid.v4();

    _logger.info('Session Id: $sessionId');
    _logger.info('Destination Directory: $destinationDir');

    final streamController = StreamController<Map<String, String>?>();
    final sender = dto.info.toDevice(request.ip, port, https, null);
    unawaited(AvatarService.persistDeviceAvatar(sender));
    server.setState(
      (oldState) => oldState?.copyWith(
        session: ReceiveSessionState(
          sessionId: sessionId,
          status: SessionStatus.waiting,
          sender: sender,
          senderAlias: server.ref.read(favoritesProvider).firstWhereOrNull((e) => e.fingerprint == dto.info.fingerprint)?.alias ?? dto.info.alias,
          files: {
            for (final file in dto.files.values)
              file.id: ReceivingFile(
                file: file,
                status: FileStatus.queue,
                token: null,
                desiredName: null,
                path: null,
                savedToGallery: false,
                errorMessage: null,
              ),
          },
          startTime: null,
          endTime: null,
          destinationDirectory: destinationDir,
          cacheDirectory: cacheDir,
          saveToGallery: checkPlatformWithGallery() && settings.saveToGallery && dto.files.values.every((f) => !f.fileName.contains('/')),
          createdDirectories: {},
          responseHandler: streamController,
          conflictStrategy: settings.conflictStrategy,
          emptyDirectories: validatedEmptyDirs,
        ),
      ),
    );

    bool quickSave = settings.quickSave && server.getState().session?.message == null;
    final quickSaveFromFavorites = settings.quickSaveFromFavorites && server.getState().session?.message == null;
    if (quickSaveFromFavorites) {
      final bool isFavorite = server.ref.read(favoritesProvider).any((e) => e.fingerprint == dto.info.fingerprint);
      if (isFavorite) {
        quickSave = true;
      }
    }
    final Map<String, String>? selection;
    if (quickSave) {
      // accept all files
      selection = {
        for (final f in dto.files.values) f.id: f.fileName,
      };
    } else {
      if (checkPlatformHasTray()) {
        try {
          if (await windowManager.isMinimized() || !(await windowManager.isVisible()) || !(await windowManager.isFocused())) {
            await showFromTray();
          }
        } catch (_) {}
      }

      final message = server.getState().session?.message;
      if (message != null) {
        final isFavoriteSender = server.ref.read(favoritesProvider).any((e) => e.fingerprint == dto.info.fingerprint);
        if (settings.autoCopyTextFromFavorites && isFavoriteSender) {
          unawaited(
            Clipboard.setData(ClipboardData(text: message)).catchError((_) {}),
          );
        }
        // Message already received
        await server.ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: const Uuid().v4(),
                fileName: message,
                fileType: FileType.text,
                path: null,
                savedToGallery: false,
                isMessage: true,
                fileSize: utf8.encode(message).length,
                senderAlias: server.getState().session!.senderAlias,
                senderFingerprint: server.getState().session!.sender.fingerprint,
                senderAvatarUrl: server.getState().session!.sender.avatarUrl,
                senderDeviceType: server.getState().session!.sender.deviceType,
                timestamp: DateTime.now().toUtc(),
              ),
            );
      }

      final receiveProvider = ViewProvider((ref) {
        final session = ref.watch(serverProvider.select((state) => state?.session));
        return ReceivePageVm(
          status: session?.status,
          sender: session?.sender ?? Device.empty,
          showSenderInfo: true,
          files: session?.files.values.map((f) => f.file).toList() ?? [],
          message: message,
          onAccept: () async {
            if (message != null) {
              // accept nothing
              ref.notifier(serverProvider).acceptFileRequest({});
              return;
            }

            final sessionId = ref.read(serverProvider)?.session?.sessionId;
            if (sessionId == null) {
              return;
            }

            final selectedFiles = ref.read(selectedReceivingFilesProvider);
            ref.notifier(serverProvider).acceptFileRequest(selectedFiles);

            await _pushProgressAfterAccept(sessionId);
          },
          onDecline: () {
            ref.notifier(serverProvider).declineFileRequest();
          },
          onClose: () {
            ref.notifier(serverProvider).closeSession();
          },
        );
      });

      _pushReceivePageSync(receiveProvider);

      // Delayed response (waiting for user's decision)
      selection = await streamController.stream.first;
    }

    final postSelectSession = server.getStateOrNull()?.session;
    if (postSelectSession == null || postSelectSession.sessionId != sessionId) {
      // somehow this state is already disposed
      return await request.respondJson(500, message: 'Server is in invalid state');
    }

    if (selection == null) {
      closeSession();
      return await request.respondJson(403, message: 'File request declined by recipient');
    }

    if (selection.isEmpty && postSelectSession.emptyDirectories.isEmpty) {
      // nothing selected, send this to sender and close session
      // This usually happens for message transfers
      closeSession();
      return await request.respondJson(204);
    }

    // Create validated empty directories safely inside destinationDirectory
    var createdEmptyDirCount = 0;
    final effectiveDestDir = postSelectSession.destinationDirectory;
    if (postSelectSession.emptyDirectories.isNotEmpty && !effectiveDestDir.startsWith('content://')) {
      final normalizedRoot = p.normalize(effectiveDestDir);
      for (final relDir in postSelectSession.emptyDirectories) {
        final parts = relDir.split('/');
        final targetDir = p.joinAll([normalizedRoot, ...parts]);
        if (!p.isWithin(normalizedRoot, targetDir)) {
          continue;
        }
        try {
          await Directory(targetDir).create(recursive: true);
          postSelectSession.createdDirectories.add(targetDir);
          createdEmptyDirCount++;
        } catch (e) {
          _logger.warning('Failed to create empty directory $targetDir', e);
        }
      }
    }

    final effectiveConflictStrategy = postSelectSession.conflictStrategy;
    final skippedFileIds = <String>[];
    final updatedReceivingFiles = <String, ReceivingFile>{};

    for (final entry in postSelectSession.files.values) {
      final desiredName = selection[entry.file.id];
      if (desiredName == null) {
        updatedReceivingFiles[entry.file.id] = ReceivingFile(
          file: entry.file,
          status: FileStatus.skipped,
          token: null,
          desiredName: null,
          path: null,
          savedToGallery: false,
          errorMessage: null,
        );
        continue;
      }

      var matchedExistingPath = false;
      String? existingPath;
      final expectedHash = entry.file.hash?.trim().toLowerCase();
      if (effectiveConflictStrategy == FileConflictStrategy.skipIfSha256Match &&
          !postSelectSession.saveToGallery &&
          !effectiveDestDir.startsWith('content://') &&
          expectedHash != null &&
          expectedHash.isNotEmpty) {
        try {
          final candidatePath = await resolveTargetFilePath(
            parentDirectory: effectiveDestDir,
            fileName: desiredName,
            createdDirectories: postSelectSession.createdDirectories,
          );
          if (candidatePath != null) {
            final candidateFile = File(candidatePath);
            if (await candidateFile.exists() && await candidateFile.length() == entry.file.size) {
              final diskHash = await computeFileSha256InIsolate(candidatePath);
              if (diskHash == expectedHash) {
                matchedExistingPath = true;
                existingPath = candidatePath;
              }
            }
          }
        } catch (e) {
          _logger.warning('SHA-256 instant skip check failed for $desiredName', e);
        }
      }

      if (matchedExistingPath && existingPath != null) {
        skippedFileIds.add(entry.file.id);
        updatedReceivingFiles[entry.file.id] = ReceivingFile(
          file: entry.file,
          status: FileStatus.skipped,
          token: null,
          desiredName: desiredName,
          path: existingPath,
          savedToGallery: false,
          errorMessage: null,
          instantSkipped: true,
        );
        await server.ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: entry.file.id,
                fileName: desiredName,
                fileType: entry.file.fileType,
                path: existingPath,
                savedToGallery: false,
                isMessage: false,
                fileSize: entry.file.size,
                senderAlias: postSelectSession.senderAlias,
                senderFingerprint: postSelectSession.sender.fingerprint,
                senderAvatarUrl: postSelectSession.sender.avatarUrl,
                senderDeviceType: postSelectSession.sender.deviceType,
                sha256: expectedHash,
                timestamp: DateTime.now().toUtc(),
                persistImmediately: false,
              ),
            );
      } else {
        updatedReceivingFiles[entry.file.id] = ReceivingFile(
          file: entry.file,
          status: FileStatus.queue,
          token: _uuid.v4(),
          desiredName: desiredName,
          path: null,
          savedToGallery: false,
          errorMessage: null,
        );
      }
    }

    final activeFileTokens = {
      for (final file in updatedReceivingFiles.values.where((f) => f.token != null)) file.file.id: file.token!,
    };

    if (activeFileTokens.isEmpty && (skippedFileIds.isNotEmpty || createdEmptyDirCount > 0)) {
      unawaited(server.ref.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction()));
      server.setState(
        (oldState) {
          final current = oldState?.session;
          if (current == null || current.sessionId != sessionId) {
            return oldState;
          }
          return oldState!.copyWith(
            session: current.copyWith(
              status: SessionStatus.finished,
              endTime: DateTime.now().millisecondsSinceEpoch,
              files: updatedReceivingFiles,
              responseHandler: null,
            ),
          );
        },
      );

      if (quickSave) {
        Future.delayed(Duration.zero, () {
          closeSession();
          _pushHomeAndOpenFileSync();
        });
      }

      if (v2) {
        return await request.respondJson(
          200,
          body: PrepareUploadResponseDto(
            sessionId: sessionId,
            files: const {},
            pulsedrop: dto.pulsedrop != null
                ? PulseDropPrepareResponse(
                    chunkedUpload: true,
                    chunkSize: kDefaultWebUploadChunkSize,
                    skippedFileIds: skippedFileIds,
                    conflictStrategy: effectiveConflictStrategy.name,
                  )
                : null,
          ).toJson(),
        );
      }
      return await request.respondJson(200, body: const <String, String>{});
    }

    server.setState(
      (oldState) {
        final receiveState = oldState!.session!;
        return oldState.copyWith(
          session: receiveState.copyWith(
            status: SessionStatus.sending,
            files: updatedReceivingFiles,
            responseHandler: null,
          ),
        );
      },
    );

    if (quickSave) {
      _pushQuickSaveProgressSync(sessionId);
    }

    if (checkPlatform([TargetPlatform.android, TargetPlatform.iOS])) {
      if (checkPlatform([TargetPlatform.android]) && !server.getState().session!.destinationDirectory.startsWith('/storage/emulated/0/Download')) {
        // Android requires more permission to save files outside of the Download directory
        try {
          final result = await Permission.storage.request();
          _logger.info('storage permission: $result');
        } catch (e) {
          _logger.warning('Could not request storage permission', e);
        }
      }
      try {
        await Permission.storage.request();
      } catch (e) {
        _logger.warning('Could not request storage permission', e);
      }
    }

    if (v2) {
      return await request.respondJson(
        200,
        body: PrepareUploadResponseDto(
          sessionId: sessionId,
          files: activeFileTokens,
          pulsedrop: dto.pulsedrop != null
              ? PulseDropPrepareResponse(
                  chunkedUpload: true,
                  chunkSize: kDefaultWebUploadChunkSize,
                  skippedFileIds: skippedFileIds,
                  conflictStrategy: effectiveConflictStrategy.name,
                )
              : null,
        ).toJson(),
      );
    }

    return await request.respondJson(200, body: activeFileTokens);
  }

  Future<void> _uploadHandler({
    required HttpRequest request,
    required bool v2,
  }) async {
    final receiveState = server.getState().session;
    if (receiveState == null) {
      return await request.respondJson(409, message: 'No session');
    }

    if (request.ip != receiveState.sender.ip) {
      _logger.warning('Invalid ip address: ${request.ip} (expected: ${receiveState.sender.ip})');
      return await request.respondJson(403, message: 'Invalid IP address: ${request.ip}');
    }

    const allowedStates = {SessionStatus.sending, SessionStatus.paused, SessionStatus.finishedWithErrors};
    if (!allowedStates.contains(receiveState.status)) {
      _logger.warning('Wrong state: ${receiveState.status}');
      return await request.respondJson(409, message: 'Recipient is in wrong state');
    }

    final fileId = request.uri.queryParameters['fileId'];
    final token = request.uri.queryParameters['token'];
    final sessionId = request.uri.queryParameters['sessionId'];
    if (fileId == null || token == null || (v2 && sessionId == null)) {
      // reject because of missing parameters
      _logger.warning('Missing parameters: fileId=$fileId, token=$token, sessionId=$sessionId');
      return await request.respondJson(400, message: 'Missing parameters');
    }

    if (v2 && sessionId != receiveState.sessionId) {
      // reject because of wrong session id
      _logger.warning('Wrong session id: $sessionId (expected: ${receiveState.sessionId})');
      return await request.respondJson(403, message: 'Invalid session id');
    }

    final receivingFile = receiveState.files[fileId];
    if (receivingFile == null || receivingFile.token != token) {
      // reject because there is no file or token does not match
      _logger.warning('Wrong fileId: $fileId (expected: ${receivingFile?.file.id})');
      return await request.respondJson(403, message: 'Invalid token');
    }
    final isPendingFinished = _pendingSessionId == receiveState.sessionId && _pendingUpdates.containsKey(fileId);
    if (isPendingFinished || (receivingFile.status != FileStatus.queue && receivingFile.status != FileStatus.failed)) {
      return await request.respondJson(409, message: 'File already received or in progress');
    }

    final flightKey = '${receiveState.sessionId}:$fileId';
    if (!_inFlightUploadFileIds.add(flightKey)) {
      return await request.respondJson(409, message: 'File already received or in progress');
    }

    final expectedSize = receivingFile.file.size;
    if (expectedSize >= 0 && request.contentLength >= 0 && request.contentLength != expectedSize) {
      _inFlightUploadFileIds.remove(flightKey);
      _logger.warning('Content-Length mismatch for $fileId: header=${request.contentLength}, declared=$expectedSize');
      return await request.respondJson(400, message: 'Content-Length mismatch');
    }

    _pausedSessionIds.remove(receiveState.sessionId);

    // begin of actual file transfer (must derive from latest oldState.session to prevent lost updates across concurrent uploads!)
    // For tiny files (<= 256 KiB) in large multi-file batches, skip the sub-millisecond intermediate FileStatus.sending full-map clone
    // if startTime is already recorded, cutting O(N^2) session map allocations in half.
    String? filePath;
    bool savedToGallery = false;
    bool fileSavedOk = false;
    final fileType = receivingFile.file.fileType;
    final shouldSaveToGallery = receiveState.saveToGallery && (fileType == FileType.image || fileType == FileType.video);
    final isRetry = receivingFile.status == FileStatus.failed;
    try {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final isLargeBatchTinyFile = receiveState.files.length > 16 && expectedSize >= 0 && expectedSize <= 256 * 1024;
      _ensureSessionTracking(receiveState);
      if (isRetry) {
        _remainingUnfinishedIds?.add(fileId);
      }
      if (isRetry || !isLargeBatchTinyFile || server.getStateOrNull()?.session?.startTime == null || server.getStateOrNull()?.session?.status != SessionStatus.sending) {
        server.setState(
          (oldState) {
            final currentSession = oldState?.session;
            if (currentSession == null) {
              return oldState;
            }
            if (!isRetry && isLargeBatchTinyFile && currentSession.startTime != null && currentSession.status == SessionStatus.sending) {
              return oldState;
            }
            final currentEntry = currentSession.files[fileId] ?? receivingFile;
            return oldState!.copyWith(
              session: currentSession.copyWith(
                files: {...currentSession.files}
                  ..update(
                    fileId,
                    (_) => currentEntry.copyWith(
                      status: FileStatus.sending,
                      errorMessage: null,
                    ),
                  ),
                startTime: currentSession.startTime ?? nowMs,
                status: SessionStatus.sending, // in case it was finishedWithErrors and user retries a failed file
              ),
            );
          },
        );
      }

      String? computedSha256;
      try {
        _logger.info('Saving ${receivingFile.file.fileName}');

        (savedToGallery, filePath) = await saveFile(
          destinationDirectory: receiveState.destinationDirectory,
          fileName: receivingFile.desiredName!,
          saveToGallery: shouldSaveToGallery,
          isImage: fileType == FileType.image,
          stream: _guardReceiveStream(request, receiveState.sessionId),
          expectedSize: expectedSize >= 0 ? expectedSize : null,
          expectedSha256: receivingFile.file.hash,
          onSha256Computed: (digest) => computedSha256 = digest,
          onProgress: (savedBytes) {
            if (expectedSize > 0) {
              server.ref
                  .notifier(progressProvider)
                  .setProgress(
                    sessionId: receiveState.sessionId,
                    fileId: fileId,
                    progress: savedBytes / expectedSize,
                    fileSize: expectedSize,
                  );
            }
          },
          lastModified: receivingFile.file.metadata?.lastModified,
          lastAccessed: receivingFile.file.metadata?.lastAccessed,
          androidSdkInt: server.ref.read(deviceInfoProvider).androidSdkInt,
          createdDirectories: receiveState.createdDirectories,
          conflictStrategy: receiveState.conflictStrategy,
        );
        final currentSessionAfterSave = server.getStateOrNull()?.session;
        if (currentSessionAfterSave == null || !allowedStates.contains(currentSessionAfterSave.status)) {
          return await request.respondJson(500, message: 'Server is in invalid state');
        }
        fileSavedOk = true;
        _ensureSessionTracking(currentSessionAfterSave);
        _remainingUnfinishedIds?.remove(fileId);
        _pendingUpdates[fileId] = _PendingReceiveFileUpdate(
          status: FileStatus.finished,
          path: filePath,
          savedToGallery: savedToGallery,
          errorMessage: null,
        );

        final shouldFlushNow = isRetry ||
            currentSessionAfterSave.files.length <= 16 ||
            (_remainingUnfinishedIds?.isEmpty ?? true);
        if (shouldFlushNow) {
          _flushPendingUpdates(receiveState.sessionId);
        } else {
          _batchFlushTimer ??= Timer(_batchFlushInterval, () {
            _flushPendingUpdates(receiveState.sessionId);
          });
        }

        // Track in history: update in-memory state immediately and coalesce disk writes off the HTTP critical path
        await server.ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: fileId,
                fileName: receivingFile.desiredName!,
                fileType: receivingFile.file.fileType,
                path: filePath,
                savedToGallery: savedToGallery,
                isMessage: false,
                fileSize: receivingFile.file.size,
                senderAlias: receiveState.senderAlias,
                senderFingerprint: receiveState.sender.fingerprint,
                senderAvatarUrl: receiveState.sender.avatarUrl,
                senderDeviceType: receiveState.sender.deviceType,
                sha256: computedSha256,
                timestamp: DateTime.now().toUtc(),
                persistImmediately: false,
              ),
            );

        _logger.info('Saved ${receivingFile.file.fileName}.');
      } on _ReceivePausedException {
        final currentSessionOnPause = server.getStateOrNull()?.session;
        if (currentSessionOnPause != null && currentSessionOnPause.sessionId == receiveState.sessionId) {
          _ensureSessionTracking(currentSessionOnPause);
          _pendingUpdates[fileId] = const _PendingReceiveFileUpdate(
            status: FileStatus.queue,
            path: null,
            savedToGallery: false,
            errorMessage: null,
          );
          _flushPendingUpdates(receiveState.sessionId);
        }
        server.ref
            .notifier(progressProvider)
            .setProgress(
              sessionId: receiveState.sessionId,
              fileId: fileId,
              progress: 0,
              fileSize: expectedSize >= 0 ? expectedSize : null,
            );
        try {
          await request.respondJson(409, message: 'Transfer paused');
        } catch (_) {}
        return;
      } catch (e, st) {
        if (server.getStateOrNull()?.session?.status == SessionStatus.paused ||
            _pausedSessionIds.contains(receiveState.sessionId)) {
          final currentSessionOnPause = server.getStateOrNull()?.session;
          if (currentSessionOnPause != null && currentSessionOnPause.sessionId == receiveState.sessionId) {
            _ensureSessionTracking(currentSessionOnPause);
            _pendingUpdates[fileId] = const _PendingReceiveFileUpdate(
              status: FileStatus.queue,
              path: null,
              savedToGallery: false,
              errorMessage: null,
            );
            _flushPendingUpdates(receiveState.sessionId);
          }
          server.ref
              .notifier(progressProvider)
              .setProgress(
                sessionId: receiveState.sessionId,
                fileId: fileId,
                progress: 0,
                fileSize: expectedSize >= 0 ? expectedSize : null,
              );
          try {
            await request.respondJson(409, message: 'Transfer paused');
          } catch (_) {}
          return;
        }
        final currentSessionOnFail = server.getStateOrNull()?.session;
        if (currentSessionOnFail != null && currentSessionOnFail.sessionId == receiveState.sessionId) {
          _ensureSessionTracking(currentSessionOnFail);
          _remainingUnfinishedIds?.remove(fileId);
          _pendingUpdates[fileId] = _PendingReceiveFileUpdate(
            status: FileStatus.failed,
            path: null,
            savedToGallery: false,
            errorMessage: e.toString(),
          );
          _flushPendingUpdates(receiveState.sessionId);
        }
        server.ref
            .notifier(progressProvider)
            .setProgress(
              sessionId: receiveState.sessionId,
              fileId: fileId,
              progress: 0,
              fileSize: expectedSize >= 0 ? expectedSize : null,
            );
        _logger.severe('Failed to save file', e, st);
      }
    } finally {
      _inFlightUploadFileIds.remove(flightKey);
    }

    if (fileSavedOk) {
      server.ref
          .notifier(progressProvider)
          .setProgress(
            sessionId: receiveState.sessionId,
            fileId: fileId,
            progress: 1,
            fileSize: expectedSize >= 0 ? expectedSize : null,
          );
    }

    final session = server.getStateOrNull()?.session;
    if (session == null) {
      return fileSavedOk
          ? await request.respondJson(200)
          : await request.respondJson(500, message: 'Server is in invalid state');
    }

    _finalizeSessionIfDone(
      sessionId: session.sessionId,
      lastFilePath: filePath,
      lastFileType: fileType,
      lastSavedToGallery: savedToGallery,
    );

    return fileSavedOk
        ? await request.respondJson(200)
        : await request.respondJson(500, message: 'Could not save file. Check receiving device for more information.');
  }

  void _finalizeSessionIfDone({
    required String sessionId,
    String? lastFilePath,
    FileType? lastFileType,
    bool lastSavedToGallery = false,
  }) {
    const allowedStates = {SessionStatus.sending, SessionStatus.finishedWithErrors};
    final session = server.getStateOrNull()?.session;
    if (session == null || session.sessionId != sessionId) {
      return;
    }
    if (!allowedStates.contains(session.status) || !session.files.values.map((e) => e.status).isFinishedOrError) {
      return;
    }

    _flushPendingUpdates(session.sessionId);
    unawaited(server.ref.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction()));
    server.setState(
      (oldState) {
        final currentSession = oldState?.session;
        if (currentSession == null ||
            !allowedStates.contains(currentSession.status) ||
            !currentSession.files.values.map((e) => e.status).isFinishedOrError) {
          return oldState;
        }
        final hasError = currentSession.files.values.any((f) => f.status == FileStatus.failed);
        return oldState!.copyWith(
          session: currentSession.copyWith(
            status: hasError ? SessionStatus.finishedWithErrors : SessionStatus.finished,
            endTime: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      },
    );
    final settings = server.ref.read(settingsProvider);
    bool quickSave = settings.quickSave && server.getState().session?.message == null;
    final quickSaveFromFavorites = settings.quickSaveFromFavorites && server.getState().session?.message == null;
    if (quickSaveFromFavorites) {
      final bool isFavorite = server.ref.read(favoritesProvider).any((e) => e.fingerprint == session.sender.fingerprint);
      if (isFavorite) {
        quickSave = true;
      }
    }
    if (quickSave) {
      // close the session **after** return of the response
      Future.delayed(Duration.zero, () {
        if (server.getStateOrNull()?.session?.status == SessionStatus.paused) {
          return;
        }
        closeSession();
        _logger.info('Closing session');

        _pushHomeAndOpenFileSync(
          lastFilePath: lastFilePath,
          lastFileType: lastFileType,
          lastSavedToGallery: lastSavedToGallery,
        );
      });
    }
    _logger.info('Received all files.');
  }

  Future<({ReceiveSessionState session, ReceivingFile file, String uploadId})?> _validateAppChunkedRequest(
    HttpRequest request,
  ) async {
    final receiveState = server.getStateOrNull()?.session;
    if (receiveState == null) {
      await request.respondJson(409, message: 'No session');
      return null;
    }

    if (request.ip != receiveState.sender.ip) {
      await request.respondJson(403, message: 'Invalid IP address: ${request.ip}');
      return null;
    }

    const allowedStates = {SessionStatus.sending, SessionStatus.paused, SessionStatus.finishedWithErrors};
    if (!allowedStates.contains(receiveState.status)) {
      await request.respondJson(409, message: 'Recipient is in wrong state');
      return null;
    }

    final sessionId = request.uri.queryParameters['sessionId'];
    final fileId = request.uri.queryParameters['fileId'];
    final token = request.uri.queryParameters['token'];
    if (sessionId == null || fileId == null || token == null) {
      await request.respondJson(400, message: 'Missing parameters');
      return null;
    }

    if (sessionId != receiveState.sessionId) {
      await request.respondJson(403, message: 'Invalid session id');
      return null;
    }

    final receivingFile = receiveState.files[fileId];
    if (receivingFile == null || receivingFile.token != token) {
      await request.respondJson(403, message: 'Invalid token');
      return null;
    }

    const allowedFileStatuses = {FileStatus.queue, FileStatus.sending, FileStatus.failed};
    if (!allowedFileStatuses.contains(receivingFile.status)) {
      await request.respondJson(409, message: 'File already received or skipped');
      return null;
    }

    return (
      session: receiveState,
      file: receivingFile,
      uploadId: '${receiveState.sessionId}_$fileId',
    );
  }

  Future<ChunkedUploadSessionSnapshot> _ensureAppChunkedInitialized({
    required ReceiveSessionState session,
    required ReceivingFile file,
    required String uploadId,
  }) async {
    final existing = _chunkedStore.getStatus(uploadId);
    if (existing != null) {
      return existing;
    }
    final fileType = file.file.fileType;
    final shouldSaveToGallery = session.saveToGallery && (fileType == FileType.image || fileType == FileType.video);
    return _chunkedStore.initUpload(
      uploadId: uploadId,
      destinationDirectory: session.destinationDirectory,
      fileName: file.desiredName ?? file.file.fileName,
      expectedSize: file.file.size,
      saveToGallery: shouldSaveToGallery,
      isImage: fileType == FileType.image,
      androidSdkInt: server.ref.read(deviceInfoProvider).androidSdkInt,
      onProgress: (savedBytes) {
        if (file.file.size > 0) {
          server.ref.notifier(progressProvider).setProgress(
                sessionId: session.sessionId,
                fileId: file.file.id,
                progress: savedBytes / file.file.size,
                fileSize: file.file.size,
              );
        }
      },
    );
  }

  void _resumeAppSessionIfPaused(String sessionId, String fileId) {
    _pausedSessionIds.remove(sessionId);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    server.setState((oldState) {
      final current = oldState?.session;
      if (current == null || current.sessionId != sessionId) {
        return oldState;
      }
      final existingFile = current.files[fileId];
      if (existingFile == null) {
        return oldState;
      }
      final needsSessionUpdate = current.status != SessionStatus.sending || current.startTime == null;
      final needsFileUpdate = existingFile.status != FileStatus.sending || existingFile.errorMessage != null;
      if (!needsSessionUpdate && !needsFileUpdate) {
        return oldState;
      }
      return oldState!.copyWith(
        session: current.copyWith(
          status: SessionStatus.sending,
          startTime: current.startTime ?? nowMs,
          files: {
            ...current.files,
            fileId: existingFile.copyWith(
              status: FileStatus.sending,
              errorMessage: null,
            ),
          },
        ),
      );
    });
  }

  Future<void> _uploadStatusHandler(HttpRequest request) async {
    final validated = await _validateAppChunkedRequest(request);
    if (validated == null) {
      return;
    }
    try {
      _resumeAppSessionIfPaused(validated.session.sessionId, validated.file.file.id);
      final snapshot = await _ensureAppChunkedInitialized(
        session: validated.session,
        file: validated.file,
        uploadId: validated.uploadId,
      );
      await request.respondJson(
        200,
        body: {
          'receivedBytes': snapshot.receivedBytes,
          'expectedSize': snapshot.expectedSize,
          'chunkSize': kDefaultWebUploadChunkSize,
        },
      );
    } on ChunkedUploadBusyException catch (e) {
      await request.respondJson(409, message: e.toString());
    }
  }

  Future<void> _uploadChunkHandler(HttpRequest request) async {
    final validated = await _validateAppChunkedRequest(request);
    if (validated == null) {
      return;
    }
    final rawOffset = request.uri.queryParameters['offset'] ?? '0';
    final offset = int.tryParse(rawOffset);
    if (offset == null || offset < 0) {
      return await request.respondJson(400, message: 'Invalid offset');
    }

    if (request.contentLength > kDefaultWebUploadChunkSize) {
      request.response.persistentConnection = false;
      request.response.headers.set(HttpHeaders.connectionHeader, 'close');
      return await request.respondJson(
        HttpStatus.requestEntityTooLarge,
        message: 'Chunk exceeds maximum size of $kDefaultWebUploadChunkSize bytes.',
      );
    }

    if (offset > 0 && _chunkedStore.getStatus(validated.uploadId) == null) {
      return await request.respondJson(404, message: 'Chunked upload not found or aborted');
    }

    try {
      await _ensureAppChunkedInitialized(
        session: validated.session,
        file: validated.file,
        uploadId: validated.uploadId,
      );
      _resumeAppSessionIfPaused(validated.session.sessionId, validated.file.file.id);

      var responded413 = false;
      Future<void> send413() async {
        if (responded413) {
          return;
        }
        responded413 = true;
        request.response
          ..persistentConnection = false
          ..statusCode = HttpStatus.requestEntityTooLarge
          ..headers.set(HttpHeaders.connectionHeader, 'close')
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'message': 'Chunk exceeds maximum size of $kDefaultWebUploadChunkSize bytes.'}));
        await request.response.flush();
        await request.response.close();
      }

      final receivedBytes = await _chunkedStore.appendChunkStream(
        uploadId: validated.uploadId,
        offset: offset,
        stream: request,
        maxChunkBytes: kDefaultWebUploadChunkSize,
        onChunkTooLarge: send413,
      );
      return await request.respondJson(200, body: {'receivedBytes': receivedBytes});
    } on ChunkedUploadChunkTooLargeException {
      return;
    } on ChunkedUploadBusyException catch (e) {
      return await request.respondJson(409, message: e.toString());
    } on ChunkedUploadNotFoundException catch (e) {
      return await request.respondJson(404, message: e.toString());
    } on ChunkedUploadOffsetException catch (e) {
      return await request.respondJson(
        409,
        body: {
          'message': e.toString(),
          'receivedBytes': e.expectedOffset,
        },
      );
    } on ChunkedUploadSizeException catch (e) {
      return await request.respondJson(400, message: e.message);
    } catch (e, st) {
      final latestStatus = server.getStateOrNull()?.session?.status;
      if (latestStatus == SessionStatus.paused || _pausedSessionIds.contains(validated.session.sessionId)) {
        server.setState((oldState) {
          final current = oldState?.session;
          if (current == null || current.sessionId != validated.session.sessionId) {
            return oldState;
          }
          final f = current.files[validated.file.file.id];
          if (f == null) {
            return oldState;
          }
          return oldState!.copyWith(
            session: current.copyWith(
              files: {
                ...current.files,
                validated.file.file.id: f.copyWith(status: FileStatus.queue, errorMessage: null),
              },
            ),
          );
        });
        try {
          await request.respondJson(409, message: 'Transfer paused');
        } catch (_) {}
        return;
      }
      _logger.warning('Chunk upload failed for ${validated.file.file.fileName}', e, st);
      server.setState((oldState) {
        final current = oldState?.session;
        if (current == null || current.sessionId != validated.session.sessionId) {
          return oldState;
        }
        final f = current.files[validated.file.file.id];
        if (f == null) {
          return oldState;
        }
        return oldState!.copyWith(
          session: current.copyWith(
            files: {
              ...current.files,
              validated.file.file.id: f.copyWith(status: FileStatus.failed, errorMessage: e.toString()),
            },
          ),
        );
      });
      _finalizeSessionIfDone(sessionId: validated.session.sessionId);
      try {
        await request.respondJson(500, message: 'Chunk upload failed');
      } catch (_) {}
    }
  }

  Future<void> _uploadFinishHandler(HttpRequest request) async {
    final validated = await _validateAppChunkedRequest(request);
    if (validated == null) {
      return;
    }

    String? bodySha256 = request.uri.queryParameters['sha256'];
    if (request.contentLength != 0) {
      final bodyStr = await request.readStringBoundedOrRespond413(16 * 1024);
      if (bodyStr == null) {
        return;
      }
      if (bodySha256 == null && bodyStr.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(bodyStr);
          if (decoded is Map && decoded['sha256'] is String) {
            bodySha256 = decoded['sha256'] as String;
          }
        } catch (_) {}
      }
    }

    if (validated.file.file.size > 0 && _chunkedStore.getStatus(validated.uploadId) == null) {
      return await request.respondJson(404, message: 'Chunked upload not found or aborted');
    }

    try {
      await _ensureAppChunkedInitialized(
        session: validated.session,
        file: validated.file,
        uploadId: validated.uploadId,
      );
      _resumeAppSessionIfPaused(validated.session.sessionId, validated.file.file.id);

      final expectedSha256 = validated.file.file.hash ?? bodySha256;
      final latestSession = server.getStateOrNull()?.session ?? validated.session;
      final result = await _chunkedStore.finalize(
        uploadId: validated.uploadId,
        createdDirectories: latestSession.createdDirectories,
        expectedSha256: expectedSha256,
        conflictStrategy: latestSession.conflictStrategy,
      );

      final fileId = validated.file.file.id;
      final desiredName = validated.file.desiredName ?? validated.file.file.fileName;
      final fileType = validated.file.file.fileType;

      server.setState((oldState) {
        final current = oldState?.session;
        if (current == null || current.sessionId != validated.session.sessionId) {
          return oldState;
        }
        final existing = current.files[fileId];
        if (existing == null) {
          return oldState;
        }
        return oldState!.copyWith(
          session: current.copyWith(
            files: {
              ...current.files,
              fileId: existing.copyWith(
                status: FileStatus.finished,
                path: result.savedToGallery ? null : result.finalPath,
                savedToGallery: result.savedToGallery,
                errorMessage: null,
              ),
            },
          ),
        );
      });

      server.ref.notifier(progressProvider).setProgress(
            sessionId: validated.session.sessionId,
            fileId: fileId,
            progress: 1,
            fileSize: validated.file.file.size >= 0 ? validated.file.file.size : null,
          );

      await server.ref.redux(receiveHistoryProvider).dispatchAsync(
            AddHistoryEntryAction(
              entryId: fileId,
              fileName: desiredName,
              fileType: fileType,
              path: result.savedToGallery ? null : result.finalPath,
              savedToGallery: result.savedToGallery,
              isMessage: false,
              fileSize: result.size,
              senderAlias: latestSession.senderAlias,
              senderFingerprint: latestSession.sender.fingerprint,
              senderAvatarUrl: latestSession.sender.avatarUrl,
              senderDeviceType: latestSession.sender.deviceType,
              sha256: result.sha256,
              timestamp: DateTime.now().toUtc(),
              persistImmediately: false,
            ),
          );

      _finalizeSessionIfDone(
        sessionId: validated.session.sessionId,
        lastFilePath: result.savedToGallery ? null : result.finalPath,
        lastFileType: fileType,
        lastSavedToGallery: result.savedToGallery,
      );

      return await request.respondJson(
        200,
        body: {
          'status': 'ok',
          'sha256': result.sha256,
        },
      );
    } on ChunkedUploadBusyException catch (e) {
      return await request.respondJson(409, message: e.toString());
    } on ChunkedUploadIntegrityException catch (e) {
      _markAppChunkedFileFailed(validated.session.sessionId, validated.file.file.id, e.toString());
      return await request.respondJson(422, message: e.toString());
    } on ChunkedUploadSizeException catch (e) {
      _markAppChunkedFileFailed(validated.session.sessionId, validated.file.file.id, e.message);
      return await request.respondJson(400, message: e.message);
    } on ChunkedUploadNotFoundException catch (e) {
      return await request.respondJson(404, message: e.toString());
    } catch (e, st) {
      _logger.severe('Failed to finalize app chunked upload', e, st);
      _markAppChunkedFileFailed(validated.session.sessionId, validated.file.file.id, e.toString());
      return await request.respondJson(500, message: 'Failed to finalize upload');
    }
  }

  void _markAppChunkedFileFailed(String sessionId, String fileId, String errorMessage) {
    server.setState((oldState) {
      final current = oldState?.session;
      if (current == null || current.sessionId != sessionId) {
        return oldState;
      }
      final existing = current.files[fileId];
      if (existing == null) {
        return oldState;
      }
      return oldState!.copyWith(
        session: current.copyWith(
          files: {
            ...current.files,
            fileId: existing.copyWith(status: FileStatus.failed, errorMessage: errorMessage),
          },
        ),
      );
    });
    _finalizeSessionIfDone(sessionId: sessionId);
  }

  Future<void> _pauseHandler(HttpRequest request) async {
    final receiveSession = server.getStateOrNull()?.session;
    if (receiveSession == null) {
      return await request.respondJson(409, message: 'No session');
    }
    if (receiveSession.sender.ip != request.ip) {
      return await request.respondJson(403, message: 'No permission');
    }
    final sessionId = request.uri.queryParameters['sessionId'];
    if (sessionId != receiveSession.sessionId) {
      return await request.respondJson(403, message: 'Invalid session id');
    }
    if (receiveSession.status != SessionStatus.sending) {
      return await request.respondJson(409, message: 'Session is not sending');
    }

    _pausedSessionIds.add(receiveSession.sessionId);
    _flushPendingUpdates(receiveSession.sessionId);
    server.setState((oldState) {
      final current = oldState?.session;
      if (current == null || current.sessionId != receiveSession.sessionId) {
        return oldState;
      }
      return oldState!.copyWith(
        session: current.copyWith(
          status: SessionStatus.paused,
          files: current.files.map((key, value) {
            if (value.status == FileStatus.sending) {
              return MapEntry(key, value.copyWith(status: FileStatus.queue, errorMessage: null));
            }
            return MapEntry(key, value);
          }),
        ),
      );
    });
    return await request.respondJson(200, body: {'status': 'paused'});
  }

  Future<void> _cancelHandler({
    required HttpRequest request,
    required bool v2,
  }) async {
    final receiveSession = server.getState().session;
    if (receiveSession != null) {
      // We are currently receiving files.

      if (!v2 && receiveSession.sender.version != '1.0') {
        // disallow v1 cancel for active v2 sessions
        return await request.respondJson(403, message: 'No permission');
      }

      if (receiveSession.sender.ip != request.ip) {
        return await request.respondJson(403, message: 'No permission');
      }

      // require session id for v2
      // don't require it when during waiting state
      if (v2 && receiveSession.status != SessionStatus.waiting) {
        final sessionId = request.uri.queryParameters['sessionId'];
        if (sessionId != receiveSession.sessionId) {
          return await request.respondJson(403, message: 'No permission');
        }
      }

      // check if valid state
      final currentStatus = receiveSession.status;
      if (currentStatus != SessionStatus.waiting &&
          currentStatus != SessionStatus.sending &&
          currentStatus != SessionStatus.paused) {
        return await request.respondJson(403, message: 'No permission');
      }

      _pausedSessionIds.remove(receiveSession.sessionId);
      _flushPendingUpdates(receiveSession.sessionId);
      _clearBatchBuffers();
      _markSessionAborted(receiveSession.sessionId);
      _cancelBySender(server);
      _inFlightUploadFileIds.clear();
      unawaited(_chunkedStore.cleanupAll());
      return await request.respondJson(200);
    } else {
      // We are not receiving files so we may be sending files.

      final sessionId = request.uri.queryParameters['sessionId'];
      final sendSessions = server.ref.read(sendProvider);
      final SendSessionState sendState;
      if (v2) {
        // In v2, we require sessionId.

        final selectedSession = sendSessions.values.firstWhereOrNull((s) => s.remoteSessionId == sessionId);
        if (selectedSession == null) {
          return await request.respondJson(403, message: 'No permission');
        }

        sendState = selectedSession;
      } else {
        // In v1, we are a little bit more tolerant.
        // Let's assume the sessionId if only one send session exist

        final onlySession = sendSessions.values.singleOrNull;
        if (onlySession == null) {
          return await request.respondJson(403, message: 'No permission');
        }

        sendState = onlySession;
      }

      if (sendState.target.ip != request.ip) {
        return await request.respondJson(403, message: 'No permission');
      }

      // check if valid state
      if (sendState.status != SessionStatus.sending) {
        return await request.respondJson(403, message: 'No permission');
      }

      server.ref
          .notifier(sendProvider)
          .cancelSessionByReceiver(
            sendState.sessionId,
          );
      return await request.respondJson(200);
    }
  }

  Future<void> _showHandler({
    required HttpRequest request,
    required String showToken,
  }) async {
    final senderToken = request.uri.queryParameters['token'];
    if (senderToken == showToken && checkPlatformIsDesktop()) {
      // ignore: unawaited_futures
      showFromTray().catchError((e) {
        // don't wait for it
        _logger.severe('Failed to show from tray', e);
      });

      final body = await request.readStringBoundedOrRespond413(64 * 1024);
      if (body == null) {
        return;
      }
      if (body.isNotEmpty) {
        try {
          final jsonBody = jsonDecode(body);
          if (jsonBody is Map<String, dynamic>) {
            final List<String> args = (jsonBody['args'] as List?)?.cast<String>() ?? <String>[];
            final filesAdded = await server.ref.redux(selectedSendingFilesProvider).dispatchAsyncTakeResult(LoadSelectionFromArgsAction(args));
            if (filesAdded) {
              server.ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(HomeTab.send));
            }
          }
        } catch (e) {
          _logger.warning('Failed to parse /show request body', e);
        }
      }

      return await request.respondJson(200);
    }

    return await request.respondJson(403, message: 'Invalid token');
  }

  void acceptFileRequest(Map<String, String> fileNameMap) {
    final controller = server.getState().session?.responseHandler;
    if (controller == null || controller.isClosed) {
      return;
    }

    controller.add(fileNameMap);
    controller.close(); // ignore: discarded_futures
  }

  void declineFileRequest() {
    final controller = server.getState().session?.responseHandler;
    if (controller == null || controller.isClosed) {
      return;
    }

    controller.add(null);
    controller.close(); // ignore: discarded_futures
  }

  /// Updates the destination directory for the current session.
  void setSessionDestinationDir(String destinationDirectory) {
    server.setState(
      (oldState) => oldState?.copyWith(
        session: oldState.session?.copyWith(
          destinationDirectory: destinationDirectory.replaceAll('\\', '/'),
        ),
      ),
    );
  }

  /// Updates the "saveToGallery" setting for the current session.
  void setSessionSaveToGallery(bool saveToGallery) {
    server.setState(
      (oldState) => oldState?.copyWith(
        session: oldState.session?.copyWith(
          saveToGallery: saveToGallery,
        ),
      ),
    );
  }

  /// Updates the conflict resolution strategy for the current receive session.
  void setSessionConflictStrategy(FileConflictStrategy strategy) {
    server.setState(
      (oldState) => oldState?.copyWith(
        session: oldState.session?.copyWith(
          conflictStrategy: strategy,
        ),
      ),
    );
  }

  /// In addition to [closeSession], this method also
  /// - cancels incoming requests (TODO)
  /// - notifies the sender that the session has been canceled
  void cancelSession() async {
    final session = server.getStateOrNull()?.session;
    if (session == null) {
      // the server is not running
      return;
    }

    // notify sender
    final target = session.sender;
    try {
      server.ref
          .read(httpProvider)
          .v2
          // ignore: unawaited_futures
          .cancel(
            protocol: target.getProtocolType(),
            ip: target.ip!,
            port: target.port,
            sessionId: session.sessionId,
          );
    } catch (e) {
      _logger.warning('Failed to notify sender', e);
    }

    closeSession();

    // TODO: cancel incoming requests (https://github.com/dart-lang/shelf/issues/319)
    // restartServer(alias: tempState.alias, port: tempState.port);
  }

  void closeSession() {
    _inFlightUploadFileIds.clear();
    final session = server.getStateOrNull()?.session;
    if (session == null) {
      _clearBatchBuffers();
      unawaited(_chunkedStore.cleanupAll());
      return;
    }
    final sessionId = session.sessionId;
    _pausedSessionIds.remove(sessionId);
    _flushPendingUpdates(sessionId);
    _clearBatchBuffers();
    _markSessionAborted(sessionId);
    unawaited(_chunkedStore.cleanupAll());
    final responseHandler = session.responseHandler;
    if (responseHandler != null && !responseHandler.isClosed) {
      responseHandler.add(null);
      // ignore: discarded_futures
      responseHandler.close();
    }

    server.setState(
      (oldState) => oldState?.copyWith(
        session: null,
      ),
    );
    server.ref.notifier(progressProvider).removeSession(sessionId);
    unawaited(server.ref.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction()));
  }
}

void _cancelBySender(ServerUtils server) {
  final receiveSession = server.getState().session;
  if (receiveSession == null) {
    return;
  }

  final responseHandler = receiveSession.responseHandler;
  if (responseHandler != null && !responseHandler.isClosed) {
    responseHandler.add(null);
    // ignore: discarded_futures
    responseHandler.close();
  }

  if (receiveSession.status == SessionStatus.waiting) {
    // received cancel during accept/decline
    // pop just in case if user is in [ReceiveOptionsPage]
    try {
      final ctx = Routerino.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        ctx.popUntil(ReceivePage);
      }
    } catch (_) {}
  }

  server.setState(
    (oldState) => oldState?.copyWith(
      session: oldState.session?.copyWith(
        status: SessionStatus.canceledBySender,
        endTime: DateTime.now().millisecondsSinceEpoch,
        responseHandler: null,
      ),
    ),
  );
}
