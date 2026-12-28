import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_register_dto.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/dto/prepare_upload_request_dto.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:common/util/sleep.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/send/sending_file.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/progress_page.dart';
import 'package:localsend_app/pages/send_page.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/network/app_chunked_transfer_client.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/security_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/rust/api/http.dart' as rust_http;
import 'package:localsend_app/rust/api/model.dart' as rust_model;
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/native/native_hash.dart';
import 'package:localsend_app/util/rhttp.dart';
import 'package:localsend_app/util/rust.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:rhttp/rhttp.dart';
import 'package:routerino/routerino.dart';
import 'package:uri_content/uri_content.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();
final _logger = Logger('Send');

/// This provider manages sending files to other devices.
///
/// In contrast to [serverProvider], this provider does not manage a server.
/// Instead, it only does HTTP requests to other servers.
final sendProvider = NotifierProvider<SendNotifier, Map<String, SendSessionState>>((ref) {
  return SendNotifier();
});

class SendNotifier extends Notifier<Map<String, SendSessionState>> {
  static const int _largeFileThresholdBytes = 512 * 1024;
  static const int _maxLargeFileConcurrency = 3;
  static const Duration _batchFlushInterval = Duration(milliseconds: 50);

  final AppChunkedTransferClient? _injectedChunkedClient;
  final Map<String, List<SendingTask>> _sendingTasks = {};
  final Map<String, Set<CancelToken>> _activeChunkCancelTokens = {};
  final Map<String, int> _sessionChunkSizes = {};
  final Map<String, Map<String, ({FileStatus status, String? errorMessage})>> _pendingFileUpdates = {};
  final Map<String, Timer> _flushTimers = {};

  RhttpClient? _pulseHttpClient;
  String? _pulseClientFingerprint;

  SendNotifier({AppChunkedTransferClient? chunkedClient}) : _injectedChunkedClient = chunkedClient;

  late final AppChunkedTransferClient _chunkedClient =
      _injectedChunkedClient ?? AppChunkedTransferClient(clientProvider: _getOrCreateRhttpClient);

  RhttpClient? _getOrCreateRhttpClient() {
    try {
      final securityContext = ref.read(securityProvider);
      if (_pulseHttpClient != null && _pulseClientFingerprint == securityContext.certificateHash) {
        return _pulseHttpClient;
      }
      _pulseHttpClient?.dispose(cancelRunningRequests: true);
      _pulseHttpClient = createRhttpClient(const Duration(seconds: 30), securityContext);
      _pulseClientFingerprint = securityContext.certificateHash;
      return _pulseHttpClient;
    } catch (_) {
      return null;
    }
  }

  @override
  Map<String, SendSessionState> init() {
    return {};
  }

  @override
  void dispose() {
    for (final timer in _flushTimers.values) {
      timer.cancel();
    }
    _flushTimers.clear();
    _pendingFileUpdates.clear();
    _sendingTasks.clear();
    for (final tokens in _activeChunkCancelTokens.values) {
      for (final token in tokens) {
        unawaited(token.cancel());
      }
    }
    _activeChunkCancelTokens.clear();
    _sessionChunkSizes.clear();
    try {
      _pulseHttpClient?.dispose(cancelRunningRequests: true);
    } catch (_) {}
    _pulseHttpClient = null;
    super.dispose();
  }

  @visibleForTesting
  int activeTaskCountForTest(String sessionId) => _sendingTasks[sessionId]?.length ?? 0;

  @visibleForTesting
  int pendingUpdateCountForTest(String sessionId) => _pendingFileUpdates[sessionId]?.length ?? 0;

  /// Starts a session.
  /// If [background] is true, no pages will be opened and completion remains visible in the mini-bar until closed.
  /// If [background] is false, this method opens pages and waits for user input to close the session.
  Future<void> startSession({
    required Device target,
    required List<CrossFile> files,
    required bool background,
  }) =>
      startSessionWithEmptyDirs(
        target: target,
        files: files,
        background: background,
        emptyDirectories: const [],
      );

  /// Starts a session with an optional list of [emptyDirectories] to create on PulseDrop receivers.
  Future<void> startSessionWithEmptyDirs({
    required Device target,
    required List<CrossFile> files,
    required bool background,
    List<String> emptyDirectories = const [],
  }) async {
    final sessionId = _uuid.v4();
    unawaited(AvatarService.persistDeviceAvatar(target));

    final requestState = SendSessionState(
      sessionId: sessionId,
      remoteSessionId: null,
      background: background,
      status: SessionStatus.waiting,
      target: target,
      files: Map.fromEntries(
        await Future.wait(
          files.map((file) async {
            final id = _uuid.v4();
            return MapEntry(
              id,
              SendingFile(
                file: FileDto(
                  id: id,
                  fileName: file.name.normalizeRelativePath(),
                  size: file.size,
                  fileType: file.fileType,
                  hash: null,
                  preview: files.length == 1 && files.first.fileType == FileType.text && files.first.bytes != null
                      ? utf8.decode(files.first.bytes!) // send simple message by embedding it into the preview
                      : null,
                  metadata: file.lastModified != null || file.lastAccessed != null
                      ? FileMetadata(
                          lastModified: file.lastModified,
                          lastAccessed: file.lastAccessed,
                        )
                      : null,
                ),
                status: FileStatus.queue,
                token: null,
                thumbnail: file.thumbnail,
                asset: file.asset,
                path: file.path,
                bytes: file.bytes,
                errorMessage: null,
              ),
            );
          }),
        ),
      ),
      startTime: null,
      endTime: null,
      sendingTasks: null,
      errorMessage: null,
      totalBytes: files.fold<int>(0, (sum, file) => sum + file.size),
      finishedCount: 0,
      failedCount: 0,
      emptyDirectories: emptyDirectories,
    );

    state = state.updateSession(
      sessionId: sessionId,
      state: (_) => requestState,
    );

    if (!background) {
      _pushSendPage(sessionId);
    }

    await _prepareAndSend(
      sessionId: sessionId,
      target: target,
      background: background,
      files: requestState.files,
      emptyDirectories: emptyDirectories,
    );
  }

  BuildContext? _currentNavContext() {
    try {
      final ctx = Routerino.navigatorKey.currentContext;
      return (ctx != null && ctx.mounted) ? ctx : null;
    } catch (_) {
      return null;
    }
  }

  void _pushSendPage(String sessionId) {
    final navContext = _currentNavContext();
    if (navContext != null) {
      unawaited(
        navContext.push(
          () => SendPage(showAppBar: false, closeSessionOnClose: true, sessionId: sessionId),
          transition: RouterinoTransition.fade(),
        ),
      );
    }
  }

  void _pushProgressPage(String sessionId, {required bool isMultiple}) {
    final navContext = _currentNavContext();
    if (navContext != null) {
      unawaited(
        navContext.pushAndRemoveUntil(
          removeUntil: HomePage,
          transition: RouterinoTransition.fade(),
          // immediately is not possible: https://github.com/flutter/flutter/issues/121910
          builder: () => ProgressPage(
            showAppBar: isMultiple,
            closeSessionOnClose: !isMultiple,
            sessionId: sessionId,
          ),
        ),
      );
    }
  }

  void _pushHomePage() {
    final navContext = _currentNavContext();
    if (navContext != null) {
      unawaited(
        navContext.pushRootImmediately(() => const HomePage(initialTab: HomeTab.send, appStart: false)),
      );
    }
  }

  /// Retries a session that failed during the prepare-upload phase.
  Future<void> retrySession(String sessionId) async {
    final session = state[sessionId];
    if (session == null || session.status != SessionStatus.finishedWithErrors) {
      return;
    }

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(
        status: SessionStatus.waiting,
        errorMessage: null,
      ),
    );

    await _prepareAndSend(
      sessionId: sessionId,
      target: session.target,
      background: session.background,
      files: session.files,
      emptyDirectories: session.emptyDirectories,
    );
  }

  Future<Map<String, SendingFile>> _prehashFilesIfSupported({
    required String sessionId,
    required PulseDropCapabilities? capabilities,
    required Map<String, SendingFile> files,
  }) async {
    if (capabilities?.sha256Skip != true) {
      return files;
    }
    final updated = Map<String, SendingFile>.from(files);
    var changed = false;
    for (final entry in files.entries) {
      final currentStatus = state[sessionId]?.status;
      if (currentStatus == null || currentStatus == SessionStatus.canceledBySender) {
        return updated;
      }
      final sendingFile = entry.value;
      if (sendingFile.file.hash != null && sendingFile.file.hash!.isNotEmpty) {
        continue;
      }
      final size = sendingFile.file.size;
      final path = sendingFile.path;
      final bytes = sendingFile.bytes;
      if (size < kAppSha256PrehashMinBytes) {
        continue;
      }
      try {
        String? digest;
        if (path != null && !path.startsWith('content://')) {
          digest = await computeFileSha256InIsolate(path);
        } else if (bytes != null) {
          final hasher = StreamingSha256();
          hasher.add(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
          digest = hasher.finishHex();
        }
        if (digest != null && digest.isNotEmpty) {
          final orig = sendingFile.file;
          updated[entry.key] = sendingFile.copyWith(
            file: FileDto(
              id: orig.id,
              fileName: orig.fileName,
              size: orig.size,
              fileType: orig.fileType,
              hash: digest,
              preview: orig.preview,
              metadata: orig.metadata,
            ),
          );
          changed = true;
        }
      } catch (e) {
        _logger.warning('Failed to compute sender SHA-256 for ${sendingFile.file.fileName}', e);
      }
    }
    if (changed) {
      state = state.updateSession(
        sessionId: sessionId,
        state: (s) => s?.copyWith(files: updated),
      );
    }
    return updated;
  }

  int? _extractStatusCode(Object error) {
    return switch (error) {
      rust_http.RsHttpClientError_StatusCode(:final status) => status,
      RhttpStatusCodeException(:final statusCode) => statusCode,
      _ => null,
    };
  }

  Future<void> _prepareAndSend({
    required String sessionId,
    required Device target,
    required bool background,
    required Map<String, SendingFile> files,
    required List<String> emptyDirectories,
  }) async {
    var effectiveTarget = target;
    if (effectiveTarget.capabilities == null && effectiveTarget.ip != null && effectiveTarget.port > 0) {
      final probed = await _chunkedClient.probeCapabilities(effectiveTarget);
      if (probed != null) {
        effectiveTarget = effectiveTarget.copyWith(capabilities: probed);
        state = state.updateSession(
          sessionId: sessionId,
          state: (s) => s?.copyWith(target: effectiveTarget),
        );
        try {
          ref.redux(nearbyDevicesProvider).dispatch(
            UpdateDeviceCapabilitiesAction(
              ip: effectiveTarget.ip!,
              fingerprint: effectiveTarget.fingerprint,
              capabilities: probed,
            ),
          );
        } catch (_) {}
      }
    }

    if (state[sessionId] == null || state[sessionId]!.status == SessionStatus.canceledBySender) {
      return;
    }

    final preparedFiles = await _prehashFilesIfSupported(
      sessionId: sessionId,
      capabilities: effectiveTarget.capabilities,
      files: files,
    );

    if (state[sessionId] == null || state[sessionId]!.status == SessionStatus.canceledBySender) {
      return;
    }

    final originDevice = ref.read(deviceFullInfoProvider);
    final caps = effectiveTarget.capabilities;
    final usePulsePrepare = caps != null;
    final client = usePulsePrepare ? null : ref.read(httpProvider).v2;

    int statusCode = 0;
    String? remoteSessionId;
    Map<String, String> fileMap = const {};
    PulseDropPrepareResponse? pulsedropResp;

    bool invalidPin;
    bool pinFirstAttempt = true;
    String? pin;
    do {
      invalidPin = false;
      try {
        if (usePulsePrepare) {
          final dto = PrepareUploadRequestDto(
            info: InfoRegisterDto(
              alias: originDevice.alias,
              version: originDevice.version,
              deviceModel: originDevice.deviceModel,
              avatarUrl: originDevice.avatarUrl,
              deviceType: originDevice.deviceType,
              fingerprint: originDevice.fingerprint,
              port: originDevice.port,
              protocol: originDevice.https ? ProtocolType.https : ProtocolType.http,
              download: originDevice.download,
            ),
            files: {
              for (final entry in preparedFiles.entries) entry.key: entry.value.file,
            },
            pulsedrop: PulseDropPrepareRequest(
              chunkedUpload: caps.chunkedUpload,
              conflictCheck: true,
              emptyDirectories: emptyDirectories,
            ),
          );
          final result = await _chunkedClient.prepareUpload(
            target: effectiveTarget,
            payload: dto,
            pin: pin,
          );
          statusCode = result.statusCode;
          remoteSessionId = result.response?.sessionId;
          fileMap = result.response?.files ?? const {};
          pulsedropResp = result.response?.pulsedrop;
        } else {
          final requestDto = rust_model.PrepareUploadRequestDto(
            info: rust_model.RegisterDto(
              alias: originDevice.alias,
              version: originDevice.version,
              deviceModel: originDevice.deviceModel,
              avatarUrl: originDevice.avatarUrl,
              deviceType: originDevice.deviceType.toRust(),
              token: originDevice.fingerprint,
              port: originDevice.port,
              protocol: originDevice.https ? rust_model.ProtocolType.https : rust_model.ProtocolType.http,
              hasWebInterface: originDevice.download,
            ),
            files: {
              for (final entry in preparedFiles.entries) entry.key: entry.value.file.toRust(),
            },
          );
          final rustRes = await client!.prepareUpload(
            protocol: effectiveTarget.getProtocolType(),
            ip: effectiveTarget.ip!,
            port: effectiveTarget.port,
            payload: requestDto,
            publicKey: null,
            pin: pin,
          );
          statusCode = rustRes.statusCode;
          remoteSessionId = rustRes.response?.sessionId;
          fileMap = rustRes.response?.files ?? const {};
        }
      } catch (e) {
        final code = _extractStatusCode(e);
        if (code != null) {
          switch (code) {
            case 401:
              invalidPin = true;

              // wait until animation is finished
              await sleepAsync(500);

              final dialogContext = Routerino.context;
              if (!dialogContext.mounted) {
                return;
              }
              pin = await showDialog<String>(
                context: dialogContext,
                builder: (_) => PinDialog(
                  obscureText: true,
                  showInvalidPin: !pinFirstAttempt,
                ),
              );

              pinFirstAttempt = false;

              if (pin == null) {
                state = state.updateSession(
                  sessionId: sessionId,
                  state: (s) => s?.copyWith(
                    status: SessionStatus.canceledBySender,
                  ),
                );
                return;
              }
              break;
            case 403:
              state = state.updateSession(
                sessionId: sessionId,
                state: (s) => s?.copyWith(
                  status: SessionStatus.declined,
                ),
              );
              return;
            case 409:
              state = state.updateSession(
                sessionId: sessionId,
                state: (s) => s?.copyWith(
                  status: SessionStatus.recipientBusy,
                ),
              );
              return;
            case 429:
              state = state.updateSession(
                sessionId: sessionId,
                state: (s) => s?.copyWith(
                  status: SessionStatus.tooManyAttempts,
                ),
              );
              return;
            default:
              state = state.updateSession(
                sessionId: sessionId,
                state: (s) => s?.copyWith(
                  status: SessionStatus.finishedWithErrors,
                  errorMessage: e.humanErrorMessage,
                ),
              );
              return;
          }
        } else {
          state = state.updateSession(
            sessionId: sessionId,
            state: (s) => s?.copyWith(
              status: SessionStatus.finishedWithErrors,
              errorMessage: e.humanErrorMessage,
            ),
          );
          return;
        }
      }
    } while (invalidPin);

    if (statusCode != 204) {
      if (remoteSessionId == null) {
        state = state.updateSession(
          sessionId: sessionId,
          state: (s) => s?.copyWith(
            status: SessionStatus.finishedWithErrors,
            errorMessage: 'Missing remote sessionId',
          ),
        );
        return;
      }
      state = state.updateSession(
        sessionId: sessionId,
        state: (s) => s?.copyWith(
          remoteSessionId: remoteSessionId,
        ),
      );
    }

    final skippedFileIds = pulsedropResp?.skippedFileIds.toSet() ?? const <String>{};
    final peerSupportsChunked = pulsedropResp?.chunkedUpload == true;
    final peerChunkSize = pulsedropResp?.chunkSize ?? kDefaultWebUploadChunkSize;
    _sessionChunkSizes[sessionId] = peerChunkSize;

    if (fileMap.isEmpty) {
      if (skippedFileIds.isNotEmpty || emptyDirectories.isNotEmpty) {
        final completedFiles = {
          for (final file in preparedFiles.values)
            file.file.id: file.copyWith(
              status: FileStatus.skipped,
              instantSkipped: skippedFileIds.contains(file.file.id),
            ),
        };
        for (final entry in completedFiles.values.where((f) => f.instantSkipped)) {
          await ref
              .redux(receiveHistoryProvider)
              .dispatchAsync(
                AddHistoryEntryAction(
                  entryId: entry.file.id,
                  fileName: entry.file.fileName,
                  fileType: entry.file.fileType,
                  path: entry.path,
                  savedToGallery: false,
                  isMessage: false,
                  fileSize: entry.file.size,
                  senderAlias: effectiveTarget.alias,
                  senderFingerprint: effectiveTarget.fingerprint,
                  senderAvatarUrl: effectiveTarget.avatarUrl,
                  senderDeviceType: effectiveTarget.deviceType,
                  sha256: entry.file.hash,
                  isOutgoing: true,
                  timestamp: DateTime.now().toUtc(),
                  persistImmediately: false,
                ),
              );
        }
        unawaited(ref.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction()));

        state = state.updateSession(
          sessionId: sessionId,
          state: (s) => s?.copyWith(
            status: SessionStatus.finished,
            endTime: DateTime.now().millisecondsSinceEpoch,
            supportsChunkedResume: peerSupportsChunked,
            files: completedFiles,
            totalBytes: 0,
            finishedCount: 0,
            failedCount: 0,
          ),
        );

        if (state[sessionId]?.background == false) {
          final isMultiple = ref.read(settingsProvider).sendMode == SendMode.multiple;
          _pushProgressPage(sessionId, isMultiple: isMultiple);
        }
        return;
      }

      if (preparedFiles.length == 1) {
        final first = preparedFiles.values.first;
        if (first.file.fileType == FileType.text && first.file.preview != null) {
          unawaited(
            ref
                .redux(receiveHistoryProvider)
                .dispatchAsync(
                  AddHistoryEntryAction(
                    entryId: first.file.id,
                    fileName: first.file.preview!,
                    fileType: FileType.text,
                    path: null,
                    savedToGallery: false,
                    isMessage: true,
                    fileSize: first.file.size,
                    senderAlias: effectiveTarget.alias,
                    senderFingerprint: effectiveTarget.fingerprint,
                    senderAvatarUrl: effectiveTarget.avatarUrl,
                    senderDeviceType: effectiveTarget.deviceType,
                    isOutgoing: true,
                    timestamp: DateTime.now().toUtc(),
                  ),
                ),
          );
        }
      }

      // receiver has nothing selected
      state = state.updateSession(
        sessionId: sessionId,
        state: (s) => s?.copyWith(
          status: SessionStatus.finished,
        ),
      );

      if (state[sessionId]?.background == false) {
        _pushHomePage();
      }

      closeSession(sessionId);
      return;
    }

    final sendingFiles = {
      for (final file in preparedFiles.values)
        file.file.id: fileMap.containsKey(file.file.id)
            ? file.copyWith(token: fileMap[file.file.id])
            : file.copyWith(
                status: FileStatus.skipped,
                instantSkipped: skippedFileIds.contains(file.file.id),
              ),
    };
    final activeTotalBytes = sendingFiles.values
        .where((f) => f.status != FileStatus.skipped)
        .fold<int>(0, (sum, f) => sum + f.file.size);

    if (state[sessionId]?.background == false) {
      final isMultiple = ref.read(settingsProvider).sendMode == SendMode.multiple;
      _pushProgressPage(sessionId, isMultiple: isMultiple);
    }

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(
        status: SessionStatus.sending,
        supportsChunkedResume: peerSupportsChunked,
        files: sendingFiles,
        totalBytes: activeTotalBytes,
      ),
    );

    await _sendLoop(ref, sessionId, effectiveTarget, sendingFiles);
  }

  Future<void> _sendLoop(Ref ref, String sessionId, Device target, Map<String, SendingFile> files) async {
    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(startTime: DateTime.now().millisecondsSinceEpoch),
    );

    final queuedFiles = files.values.where((f) => f.token != null && f.status == FileStatus.queue).toList();
    await _runDualLaneQueue(ref, sessionId, queuedFiles);

    _finish(sessionId: sessionId);
  }

  Future<void> _runDualLaneQueue(Ref ref, String sessionId, List<SendingFile> filesToSend) async {
    if (filesToSend.isEmpty) {
      return;
    }

    var isolateCount = ref.read(parentIsolateProvider).uploadIsolateCount;
    final desiredIsolates = filesToSend.length > 1 ? (filesToSend.length < maxUploadIsolateCount ? filesToSend.length : maxUploadIsolateCount) : 1;
    if (isolateCount > 0 && isolateCount < desiredIsolates) {
      await ref.redux(parentIsolateProvider).dispatchAsync(EnsureUploadIsolatesAction(desiredIsolates));
      isolateCount = ref.read(parentIsolateProvider).uploadIsolateCount;
    }
    final maxPipelineConcurrency = isolateCount <= 0 ? 1 : isolateCount * 4;

    // Dual-lane scheduling: small files (<= 512 KiB) drain on dedicated non-blocking workers,
    // while large files (> 512 KiB) run on a separate lane capped at 3 concurrent workers
    // so large transfers never cause head-of-line blocking for small files.
    final smallQueue = Queue<SendingFile>();
    final largeQueue = Queue<SendingFile>();
    for (final file in filesToSend) {
      if (file.file.size > _largeFileThresholdBytes) {
        largeQueue.add(file);
      } else {
        smallQueue.add(file);
      }
    }

    final smallWorkerCount = smallQueue.isEmpty ? 0 : (smallQueue.length < maxPipelineConcurrency ? smallQueue.length : maxPipelineConcurrency);
    final maxLargeWorkers = _maxLargeFileConcurrency < maxPipelineConcurrency ? _maxLargeFileConcurrency : maxPipelineConcurrency;
    final largeWorkerCount = largeQueue.isEmpty ? 0 : (largeQueue.length < maxLargeWorkers ? largeQueue.length : maxLargeWorkers);

    _logger.info(
      'Sending ${filesToSend.length} files (small=${smallQueue.length}/workers=$smallWorkerCount, large=${largeQueue.length}/workers=$largeWorkerCount) across $isolateCount isolates',
    );

    Future<void> runLane(Queue<SendingFile> laneQueue, int workers) async {
      if (workers <= 0) return;
      await Future.wait(
        List.generate(workers, (workerIndex) async {
          final isolateIndex = isolateCount <= 0 ? 0 : workerIndex % isolateCount;
          while (laneQueue.isNotEmpty) {
            final file = laneQueue.removeFirst();
            final shouldContinue = await sendFile(
              sessionId: sessionId,
              isolateIndex: isolateIndex,
              file: file,
              isRetry: false,
            );
            if (!shouldContinue) {
              break;
            }
          }
        }),
      );
    }

    await Future.wait([
      runLane(smallQueue, smallWorkerCount),
      runLane(largeQueue, largeWorkerCount),
    ]);
  }

  void _recordFileOutcome({
    required String sessionId,
    required String fileId,
    required FileStatus status,
    required String? errorMessage,
    required bool isRetry,
  }) {
    final totalFiles = state[sessionId]?.files.length ?? 0;
    final buffer = _pendingFileUpdates.putIfAbsent(sessionId, () => {});
    buffer[fileId] = (status: status, errorMessage: errorMessage);

    // Flush immediately on small batches, any failure, or explicit single-file retry.
    if (totalFiles <= 16 || status == FileStatus.failed || isRetry) {
      _flushPendingFileUpdates(sessionId);
      return;
    }

    _flushTimers[sessionId] ??= Timer(_batchFlushInterval, () {
      _flushPendingFileUpdates(sessionId);
    });
  }

  void _flushPendingFileUpdates(String sessionId) {
    _flushTimers.remove(sessionId)?.cancel();
    final pending = _pendingFileUpdates.remove(sessionId);
    if (pending == null || pending.isEmpty) {
      return;
    }

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) {
        if (s == null) {
          return null;
        }
        final updatedFiles = {...s.files};
        var finishedDelta = 0;
        var failedDelta = 0;
        for (final entry in pending.entries) {
          final existing = updatedFiles[entry.key];
          if (existing == null) {
            continue;
          }
          final prevStatus = existing.status;
          final nextStatus = entry.value.status;
          if (prevStatus == FileStatus.finished) finishedDelta--;
          if (prevStatus == FileStatus.failed) failedDelta--;
          if (nextStatus == FileStatus.finished) finishedDelta++;
          if (nextStatus == FileStatus.failed) failedDelta++;
          updatedFiles[entry.key] = existing.copyWith(
            status: nextStatus,
            errorMessage: entry.value.errorMessage,
          );
        }
        return s.copyWith(
          files: updatedFiles,
          finishedCount: (s.finishedCount + finishedDelta).clamp(0, updatedFiles.length),
          failedCount: (s.failedCount + failedDelta).clamp(0, updatedFiles.length),
        );
      },
    );
  }

  void _finish({required String sessionId}) {
    _flushPendingFileUpdates(sessionId);
    final sessionState = state[sessionId];
    if (sessionState == null) {
      return;
    }

    if (sessionState.status == SessionStatus.paused) {
      _logger.info('Transfer is paused.');
      return;
    }

    if (sessionState.status != SessionStatus.sending) {
      _logger.info('Transfer was canceled.');
    } else {
      final hasError = sessionState.files.values.any((file) => file.status == FileStatus.failed);
      // Keep session alive (including background transfers) so completion/error feedback
      // remains visible in ProgressPage and ActiveTransferMiniBar until dismissed.
      state = state.updateSession(
        sessionId: sessionId,
        state: (s) => s?.copyWith(
          status: hasError ? SessionStatus.finishedWithErrors : SessionStatus.finished,
          endTime: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      if (hasError) {
        _logger.info('Transfer finished with errors.');
      } else {
        _logger.info('Transfer finished successfully.');
      }
    }

    unawaited(ref.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction()));
  }

  final uriContent = UriContent();
  int _retryIsolateCursor = 0;

  /// Sends a file.
  /// Returns true, if the next file should be sent.
  Future<bool> sendFile({
    required String sessionId,
    required int isolateIndex,
    required SendingFile file,
    required bool isRetry,
  }) async {
    final token = file.token;
    if (token == null) {
      return true;
    }

    final status = state[sessionId]?.status;
    const allowedStates = {SessionStatus.sending, SessionStatus.finishedWithErrors};
    if (status == null || !allowedStates.contains(status)) {
      return false;
    }

    final currentFile = state[sessionId]?.files[file.file.id];
    if (currentFile == null || currentFile.status == FileStatus.sending || currentFile.status == FileStatus.finished) {
      return true;
    }

    final session = state[sessionId];
    final remoteSessionId = session!.remoteSessionId;
    final target = session.target;
    final useChunkedResume = session.supportsChunkedResume &&
        file.file.size > kAppChunkedResumeThresholdBytes &&
        remoteSessionId != null &&
        (file.path != null || file.bytes != null);

    if (!useChunkedResume) {
      final isolateCount = ref.read(parentIsolateProvider).uploadIsolateCount;
      if (isolateCount <= 0) {
        _recordFileOutcome(
          sessionId: sessionId,
          fileId: file.file.id,
          status: FileStatus.failed,
          errorMessage: 'Upload isolates not initialized',
          isRetry: isRetry,
        );
        return false;
      }
      final effectiveIsolateIndex = isRetry ? ((_retryIsolateCursor++) % isolateCount) : (isolateIndex % isolateCount);

      if (isRetry) {
        _logger.info('Retrying ${file.file.fileName} on isolate #$effectiveIsolateIndex');

        ref
            .notifier(progressProvider)
            .setProgress(
              sessionId: sessionId,
              fileId: file.file.id,
              progress: 0,
              fileSize: file.file.size,
            );

        state = state.updateSession(
          sessionId: sessionId,
          state: (s) {
            if (s == null) return null;
            final wasFailed = s.files[file.file.id]?.status == FileStatus.failed;
            return s.copyWith(
              status: SessionStatus.sending,
              failedCount: wasFailed ? (s.failedCount - 1).clamp(0, s.files.length) : s.failedCount,
              files: {...s.files}
                ..update(
                  file.file.id,
                  (value) => value.copyWith(status: FileStatus.queue, errorMessage: null),
                ),
            );
          },
        );
      } else {
        _logger.info('Sending ${file.file.fileName}');
      }

      final isLargeBatchTinyFile = !isRetry &&
          (state[sessionId]?.files.length ?? 0) > 16 &&
          file.file.size >= 0 &&
          file.file.size <= 256 * 1024;
      if (!isLargeBatchTinyFile) {
        state = state.updateSession(
          sessionId: sessionId,
          state: (s) => s?.withFileStatus(file.file.id, FileStatus.sending, null),
        );
      }

      final taskResult = ref
          .redux(parentIsolateProvider)
          .dispatchTakeResult(
            IsolateHttpUploadAction(
              isolateIndex: effectiveIsolateIndex,
              remoteSessionId: remoteSessionId,
              remoteFileToken: token,
              fileId: file.file.id,
              filePath: file.path,
              fileBytes: file.bytes,
              mime: file.file.lookupMime(),
              fileSize: file.file.size,
              device: target,
            ),
          );

      final sendingTask = SendingTask(
        isolateIndex: effectiveIsolateIndex,
        taskId: taskResult.taskId,
      );
      (_sendingTasks[sessionId] ??= []).add(sendingTask);

      String? fileError;
      var pausedMidFlight = false;
      try {
        await for (final progress in taskResult.progress) {
          ref
              .notifier(progressProvider)
              .setProgress(
                sessionId: sessionId,
                fileId: file.file.id,
                progress: progress,
                fileSize: file.file.size,
              );
        }

        // set progress to 100% when successfully finished
        ref
            .notifier(progressProvider)
            .setProgress(
              sessionId: sessionId,
              fileId: file.file.id,
              progress: 1,
              fileSize: file.file.size,
            );
      } catch (e, st) {
        if (state[sessionId]?.status == SessionStatus.paused) {
          pausedMidFlight = true;
          ref
              .notifier(progressProvider)
              .setProgress(
                sessionId: sessionId,
                fileId: file.file.id,
                progress: 0,
                fileSize: file.file.size,
              );
        } else {
          fileError = e.humanErrorMessage;
          // Roll back partial progress bytes so session total never stays inflated on failure
          ref
              .notifier(progressProvider)
              .setProgress(
                sessionId: sessionId,
                fileId: file.file.id,
                progress: 0,
                fileSize: file.file.size,
              );
          _logger.warning('Error while sending file ${file.file.fileName}', e, st);
        }
      } finally {
        _sendingTasks[sessionId]?.removeWhere(
          (task) => task.isolateIndex == effectiveIsolateIndex && task.taskId == taskResult.taskId,
        );
      }

      if (pausedMidFlight || state[sessionId]?.status == SessionStatus.paused) {
        _recordFileOutcome(
          sessionId: sessionId,
          fileId: file.file.id,
          status: FileStatus.queue,
          errorMessage: null,
          isRetry: true,
        );
        return false;
      }

      if (fileError == null) {
        final isTextMessage = file.file.fileType == FileType.text && file.file.preview != null;
        await ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: file.file.id,
                fileName: isTextMessage ? file.file.preview! : file.file.fileName,
                fileType: file.file.fileType,
                path: file.path,
                savedToGallery: false,
                isMessage: isTextMessage,
                fileSize: file.file.size,
                senderAlias: target.alias,
                senderFingerprint: target.fingerprint,
                senderAvatarUrl: target.avatarUrl,
                senderDeviceType: target.deviceType,
                isOutgoing: true,
                timestamp: DateTime.now().toUtc(),
                persistImmediately: false,
              ),
            );
      }

      _recordFileOutcome(
        sessionId: sessionId,
        fileId: file.file.id,
        status: fileError != null ? FileStatus.failed : FileStatus.finished,
        errorMessage: fileError,
        isRetry: isRetry,
      );

      if (isRetry) {
        _flushPendingFileUpdates(sessionId);
        final currentState = state[sessionId];
        if (currentState != null && currentState.files.values.map((e) => e.status).isFinishedOrError) {
          _finish(sessionId: sessionId);
          return false;
        }
      }

      return true;
    }

    // Chunked resumable App-to-App transfer (> 16 MiB)
    if (isRetry) {
      _logger.info('Retrying chunked file ${file.file.fileName}');
      state = state.updateSession(
        sessionId: sessionId,
        state: (s) {
          if (s == null) return null;
          final wasFailed = s.files[file.file.id]?.status == FileStatus.failed;
          return s.copyWith(
            status: SessionStatus.sending,
            failedCount: wasFailed ? (s.failedCount - 1).clamp(0, s.files.length) : s.failedCount,
            files: {...s.files}
              ..update(
                file.file.id,
                (value) => value.copyWith(status: FileStatus.queue, errorMessage: null),
              ),
          );
        },
      );
    } else {
      _logger.info('Sending chunked ${file.file.fileName}');
    }

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.withFileStatus(file.file.id, FileStatus.sending, null),
    );

    final cancelToken = CancelToken();
    (_activeChunkCancelTokens[sessionId] ??= <CancelToken>{}).add(cancelToken);
    String? fileError;
    var pausedMidFlight = false;
    try {
      await _chunkedClient.uploadChunkedFile(
        target: target,
        remoteSessionId: remoteSessionId,
        fileId: file.file.id,
        token: token,
        filePath: file.path,
        fileBytes: file.bytes,
        fileSize: file.file.size,
        chunkSize: _sessionChunkSizes[sessionId] ?? kDefaultWebUploadChunkSize,
        expectedSha256: file.file.hash,
        cancelToken: cancelToken,
        onProgress: (progress) {
          if (state[sessionId]?.status == SessionStatus.paused) {
            return;
          }
          ref
              .notifier(progressProvider)
              .setProgress(
                sessionId: sessionId,
                fileId: file.file.id,
                progress: progress,
                fileSize: file.file.size,
              );
        },
      );
      ref
          .notifier(progressProvider)
          .setProgress(
            sessionId: sessionId,
            fileId: file.file.id,
            progress: 1,
            fileSize: file.file.size,
          );
    } catch (e, st) {
      if (state[sessionId]?.status == SessionStatus.paused ||
          e is AppTransferCanceledException ||
          e is RhttpCancelException) {
        if (state[sessionId]?.status == SessionStatus.paused) {
          pausedMidFlight = true;
        } else {
          fileError = e.humanErrorMessage;
        }
      } else {
        fileError = e.humanErrorMessage;
        _logger.warning('Error while sending chunked file ${file.file.fileName}', e, st);
      }
    } finally {
      _activeChunkCancelTokens[sessionId]?.remove(cancelToken);
    }

    if (pausedMidFlight || state[sessionId]?.status == SessionStatus.paused) {
      _recordFileOutcome(
        sessionId: sessionId,
        fileId: file.file.id,
        status: FileStatus.queue,
        errorMessage: null,
        isRetry: true,
      );
      return false;
    }

    if (fileError == null) {
      await ref
          .redux(receiveHistoryProvider)
          .dispatchAsync(
            AddHistoryEntryAction(
              entryId: file.file.id,
              fileName: file.file.fileName,
              fileType: file.file.fileType,
              path: file.path,
              savedToGallery: false,
              isMessage: false,
              fileSize: file.file.size,
              senderAlias: target.alias,
              senderFingerprint: target.fingerprint,
              senderAvatarUrl: target.avatarUrl,
              senderDeviceType: target.deviceType,
              isOutgoing: true,
              timestamp: DateTime.now().toUtc(),
              persistImmediately: false,
            ),
          );
    }

    _recordFileOutcome(
      sessionId: sessionId,
      fileId: file.file.id,
      status: fileError != null ? FileStatus.failed : FileStatus.finished,
      errorMessage: fileError,
      isRetry: isRetry,
    );

    if (isRetry) {
      _flushPendingFileUpdates(sessionId);
      final currentState = state[sessionId];
      if (currentState != null && currentState.files.values.map((e) => e.status).isFinishedOrError) {
        _finish(sessionId: sessionId);
        return false;
      }
    }

    return true;
  }

  /// Pauses an active send session locally without canceling the receiver session.
  Future<void> pauseSession(String sessionId) async {
    _flushPendingFileUpdates(sessionId);
    final sessionState = state[sessionId];
    if (sessionState == null || sessionState.status != SessionStatus.sending) {
      return;
    }

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(
        status: SessionStatus.paused,
        files: s.files.map((key, value) {
          if (value.status == FileStatus.sending) {
            return MapEntry(key, value.copyWith(status: FileStatus.queue, errorMessage: null));
          }
          return MapEntry(key, value);
        }),
      ),
    );

    // Notify the receiver BEFORE aborting active HTTP streams so quickSave receivers
    // enter SessionStatus.paused cleanly instead of treating socket EOF as a failed transfer.
    if (sessionState.supportsChunkedResume && sessionState.remoteSessionId != null) {
      await _chunkedClient.pauseSession(
        target: sessionState.target,
        remoteSessionId: sessionState.remoteSessionId!,
      );
    }

    _cancelRunningRequests(sessionId);
  }

  /// Resumes a paused send session, probing `/upload-status` for chunked files.
  Future<void> resumeSession(String sessionId) async {
    final sessionState = state[sessionId];
    if (sessionState == null || sessionState.status != SessionStatus.paused) {
      return;
    }

    final remainingFiles = sessionState.files.values
        .where((f) => f.token != null && (f.status == FileStatus.queue || f.status == FileStatus.failed))
        .toList();

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(
        status: SessionStatus.sending,
        errorMessage: null,
        failedCount: 0,
        files: s.files.map((key, value) {
          if (value.status == FileStatus.failed && value.token != null) {
            return MapEntry(key, value.copyWith(status: FileStatus.queue, errorMessage: null));
          }
          return MapEntry(key, value);
        }),
      ),
    );

    if (remainingFiles.isEmpty) {
      _finish(sessionId: sessionId);
      return;
    }

    await _runDualLaneQueue(ref, sessionId, remainingFiles);
    _finish(sessionId: sessionId);
  }

  /// Retries all failed files in a session.
  Future<void> retryFailedFiles(String sessionId) async {
    _flushPendingFileUpdates(sessionId);
    final sessionState = state[sessionId];
    if (sessionState == null) {
      return;
    }

    final failedFiles = sessionState.files.values.where((f) => f.status == FileStatus.failed && f.token != null).toList();
    if (failedFiles.isEmpty) {
      return;
    }

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(
        status: SessionStatus.sending,
        errorMessage: null,
        endTime: null,
        failedCount: (s.failedCount - failedFiles.length).clamp(0, s.files.length),
        files: s.files.map((key, value) {
          if (value.status == FileStatus.failed && value.token != null) {
            return MapEntry(key, value.copyWith(status: FileStatus.queue, errorMessage: null));
          }
          return MapEntry(key, value);
        }),
      ),
    );

    for (final f in failedFiles) {
      ref
          .notifier(progressProvider)
          .setProgress(
            sessionId: sessionId,
            fileId: f.file.id,
            progress: 0,
            fileSize: f.file.size,
          );
    }

    await _runDualLaneQueue(ref, sessionId, failedFiles);
    _finish(sessionId: sessionId);
  }

  /// Closes the send-session and sends a cancel event to the receiver.
  void cancelSession(String sessionId) {
    _flushPendingFileUpdates(sessionId);
    final sessionState = state[sessionId];
    if (sessionState == null) {
      return;
    }
    final remoteSessionId = sessionState.remoteSessionId;

    _cancelRunningRequests(sessionId);

    if (remoteSessionId == null) {
      closeSession(sessionId);
      return;
    }

    // notify the receiver
    final target = sessionState.target;
    try {
      ref
          .read(httpProvider)
          .v2
          // ignore: discarded_futures
          .cancel(
            protocol: target.getProtocolType(),
            ip: target.ip!,
            port: target.port,
            sessionId: remoteSessionId,
          );
    } catch (e) {
      _logger.warning('Error while canceling session', e);
    }

    // finally, close session locally
    closeSession(sessionId);
  }

  void cancelSessionByReceiver(String sessionId) {
    _flushPendingFileUpdates(sessionId);
    final sessionState = state[sessionId];
    if (sessionState == null) {
      return;
    }
    _cancelRunningRequests(sessionId);

    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(
        status: SessionStatus.canceledByReceiver,
        endTime: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  void _cancelRunningRequests(String sessionId) {
    final chunkTokens = _activeChunkCancelTokens.remove(sessionId);
    if (chunkTokens != null) {
      for (final token in chunkTokens) {
        unawaited(token.cancel());
      }
    }
    final activeTasks = _sendingTasks.remove(sessionId);
    final fallbackTasks = state[sessionId]?.sendingTasks;
    final tasks = activeTasks ?? fallbackTasks ?? const <SendingTask>[];
    for (final task in tasks) {
      ref
          .redux(parentIsolateProvider)
          .dispatch(
            IsolateHttpUploadCancelAction(
              isolateIndex: task.isolateIndex,
              taskId: task.taskId,
            ),
          );
    }
  }

  /// Closes the session
  void closeSession(String sessionId) {
    _flushTimers.remove(sessionId)?.cancel();
    _pendingFileUpdates.remove(sessionId);
    _sendingTasks.remove(sessionId);
    _activeChunkCancelTokens.remove(sessionId);
    _sessionChunkSizes.remove(sessionId);
    final sessionState = state[sessionId];
    if (sessionState == null) {
      return;
    }
    state = state.removeSession(ref, sessionId);
    if (sessionState.status == SessionStatus.finished && ref.read(settingsProvider).sendMode == SendMode.single) {
      // clear selected files
      ref.redux(selectedSendingFilesProvider).dispatch(ClearSelectionAction());
    }
  }

  void clearAllSessions() {
    for (final timer in _flushTimers.values) {
      timer.cancel();
    }
    _flushTimers.clear();
    _pendingFileUpdates.clear();
    _sendingTasks.clear();
    for (final tokens in _activeChunkCancelTokens.values) {
      for (final token in tokens) {
        unawaited(token.cancel());
      }
    }
    _activeChunkCancelTokens.clear();
    _sessionChunkSizes.clear();
    state = {};
    ref.notifier(progressProvider).removeAllSessions();
  }

  void setBackground(String sessionId, bool background) {
    state = state.updateSession(
      sessionId: sessionId,
      state: (s) => s?.copyWith(background: background),
    );
  }
}

extension on Map<String, SendSessionState> {
  Map<String, SendSessionState> updateSession({
    required String sessionId,
    required SendSessionState? Function(SendSessionState? old) state,
  }) {
    final newState = state(this[sessionId]);
    if (newState == null) {
      // no change
      return this;
    }
    return {
      ...this,
      sessionId: newState,
    };
  }

  Map<String, SendSessionState> removeSession(Ref ref, String sessionId) {
    ref.notifier(progressProvider).removeSession(sessionId);
    return {...this}..remove(sessionId);
  }
}

extension on SendSessionState {
  SendSessionState withFileStatus(String fileId, FileStatus status, String? errorMessage) {
    return copyWith(
      files: {...files}
        ..update(
          fileId,
          (file) => file.copyWith(
            status: status,
            errorMessage: errorMessage,
          ),
        ),
    );
  }
}

extension on Object {
  String get humanErrorMessage {
    final e = this;
    final (statusCode, message) = switch (this) {
      RhttpStatusCodeException(:final statusCode, :final body) => (statusCode, _parseErrorMessage(body)),
      _ => (null, e.toString()),
    };

    if (statusCode != null && message != null) {
      return '[$statusCode] $message';
    }

    return e.toString();
  }
}

String? _parseErrorMessage(Object? body) {
  if (body is! String) {
    return null;
  }

  try {
    return (jsonDecode(body) as Map)['message'];
  } catch (_) {
    return null;
  }
}
