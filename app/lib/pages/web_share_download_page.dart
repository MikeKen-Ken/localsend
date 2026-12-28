import 'dart:io';

import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/receive_request_response_dto.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/open_folder.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/util/web_share_client.dart';
import 'package:localsend_app/util/web_share_url.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

enum _PageState { loading, ready, downloading, paused, finished, error }

class WebShareDownloadPage extends StatefulWidget {
  final WebShareUrl url;
  final WebShareClient? client;
  final Future<String> Function()? destinationResolver;
  final Future<void> Function(BuildContext, FileType, String)? openFileFn;
  final Future<void> Function({required String folderPath, String? fileName})? openFolderFn;

  const WebShareDownloadPage({
    super.key,
    required this.url,
    this.client,
    this.destinationResolver,
    this.openFileFn,
    this.openFolderFn,
  });

  @override
  State<WebShareDownloadPage> createState() => _WebShareDownloadPageState();
}

class _WebShareDownloadPageState extends State<WebShareDownloadPage> with Refena {
  late final WebShareClient _client = widget.client ?? WebShareClient();
  _PageState _state = _PageState.loading;
  ReceiveRequestResponseDto? _response;
  String? _error;
  final Map<String, double> _progress = {};
  final Set<String> _downloaded = {};
  String? _destinationDirectory;
  final Map<String, String> _savedFilePaths = {};
  final Set<String> _createdDirectories = {};
  bool _isPaused = false;
  bool _isCanceled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepare());
  }

  Future<void> _prepare([String? pin]) async {
    setState(() {
      _state = _PageState.loading;
      _error = null;
    });

    final result = await _client.prepareDownload(widget.url, pin: pin);

    if (!mounted) {
      return;
    }

    if (result.statusCode == 401) {
      final enteredPin = await showDialog<String>(
        context: context,
        builder: (_) => PinDialog(
          obscureText: true,
          showInvalidPin: pin != null,
        ),
      );

      if (enteredPin != null && enteredPin.isNotEmpty) {
        await _prepare(enteredPin);
      } else {
        setState(() {
          _state = _PageState.error;
          _error = t.web.invalidPin;
        });
      }
      return;
    }

    if (result.statusCode != 200 || result.response == null) {
      setState(() {
        _state = _PageState.error;
        _error = switch (result.statusCode) {
          403 => t.dialogs.qr.expiredOrInvalid,
          429 => t.web.tooManyAttempts,
          0 => result.message ?? t.dialogs.qr.error,
          _ => result.message ?? t.dialogs.qr.error,
        };
      });
      return;
    }

    setState(() {
      _response = result.response;
      _state = _PageState.ready;
    });
  }

  Future<void> _downloadAll({bool resume = false}) async {
    final response = _response;
    if (response == null) {
      return;
    }

    final settings = ref.read(settingsProvider);
    final androidSdkInt = ref.read(deviceInfoProvider).androidSdkInt;

    setState(() {
      _state = _PageState.downloading;
      _isPaused = false;
      _isCanceled = false;
      if (!resume) {
        _progress.clear();
        _downloaded.clear();
        _savedFilePaths.clear();
        _createdDirectories.clear();
        _destinationDirectory = null;
      }
    });

    final destination = _destinationDirectory ??
        settings.destination ??
        await (widget.destinationResolver ?? getDefaultDestinationDirectory)();
    _destinationDirectory = destination;

    for (final entry in response.files.entries) {
      if (!mounted || _isPaused || _isCanceled) {
        return;
      }
      if (_downloaded.contains(entry.key)) {
        continue;
      }

      await _downloadFile(
        file: entry.value,
        fileId: entry.key,
        sessionId: response.sessionId,
        destination: destination,
        createdDirectories: _createdDirectories,
        senderAlias: response.info.alias,
        androidSdkInt: androidSdkInt,
        conflictStrategy: settings.conflictStrategy,
      );
    }

    if (mounted && !_isPaused && !_isCanceled) {
      setState(() => _state = _PageState.finished);
    }
  }

  void _pauseDownload() {
    setState(() {
      _isPaused = true;
      _state = _PageState.paused;
    });
  }

  Future<void> _downloadFile({
    required FileDto file,
    required String fileId,
    required String sessionId,
    required String destination,
    required Set<String> createdDirectories,
    required String senderAlias,
    required int? androidSdkInt,
    required dynamic conflictStrategy,
  }) async {
    try {
      final result = await _client.downloadFileResumable(
        url: widget.url,
        sessionId: sessionId,
        fileId: fileId,
        destinationDirectory: destination,
        fileName: file.fileName,
        isImage: file.fileType == FileType.image,
        expectedSize: file.size >= 0 ? file.size : null,
        expectedSha256: file.hash,
        createdDirectories: createdDirectories,
        androidSdkInt: androidSdkInt,
        lastModified: file.metadata?.lastModified,
        lastAccessed: file.metadata?.lastAccessed,
        conflictStrategy: conflictStrategy,
        isPaused: () => _isPaused,
        isCanceled: () => _isCanceled,
        onProgress: (savedBytes) {
          if (file.size != 0 && mounted) {
            setState(() {
              _progress[fileId] = (savedBytes / file.size).clamp(0.0, 1.0);
            });
          }
        },
      );

      if (result.paused || _isPaused) {
        if (mounted) {
          setState(() => _state = _PageState.paused);
        }
        return;
      }

      final filePath = result.finalPath;
      if (filePath != null) {
        _savedFilePaths[fileId] = filePath;
        await ref.redux(receiveHistoryProvider).dispatchAsync(
          AddHistoryEntryAction(
            entryId: fileId,
            fileName: file.fileName,
            fileType: file.fileType,
            path: filePath,
            savedToGallery: false,
            isMessage: file.fileType == FileType.text,
            fileSize: file.size,
            senderAlias: senderAlias,
            timestamp: DateTime.now().toUtc(),
          ),
        );
      }

      if (mounted) {
        setState(() {
          _progress[fileId] = 1;
          _downloaded.add(fileId);
          if (filePath != null) {
            _savedFilePaths[fileId] = filePath;
          }
        });
      }
    } catch (e) {
      if (mounted && !_isPaused) {
        context.showSnackBar('${file.fileName}: $e');
      }
    }
  }

  Future<void> _openSavedFile(FileType fileType, String filePath) async {
    final fn = widget.openFileFn ?? openFile;
    await fn(context, fileType, filePath);
  }

  Future<void> _openFirstSavedFile() async {
    if (_savedFilePaths.isEmpty) {
      return;
    }
    final firstEntry = _savedFilePaths.entries.first;
    final fileType = _response?.files[firstEntry.key]?.fileType ?? FileType.other;
    await _openSavedFile(fileType, firstEntry.value);
  }

  Future<void> _openSavedFolder() async {
    final fn = widget.openFolderFn ?? openFolder;
    if (_savedFilePaths.isNotEmpty) {
      final firstSavedPath = _savedFilePaths.values.first;
      if (firstSavedPath.startsWith('content://')) {
        await fn(folderPath: _destinationDirectory ?? firstSavedPath);
      } else {
        await fn(
          folderPath: File(firstSavedPath).parent.path,
          fileName: p.basename(firstSavedPath),
        );
      }
      return;
    }
    final destination = _destinationDirectory;
    if (destination != null) {
      await fn(folderPath: destination);
    }
  }

  Future<void> _openInBrowser() async {
    final uri = Uri(
      scheme: widget.url.scheme,
      host: widget.url.host,
      port: widget.url.port,
      queryParameters: {
        if (widget.url.token != null) 'token': widget.url.token!,
        if (widget.url.pin != null) 'pin': widget.url.pin!,
      },
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: basicLocalSendAppbar(t.dialogs.qr.downloadTitle),
      body: ResponsiveListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_state == _PageState.loading) ...[
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 20),
            Center(child: Text(t.dialogs.qr.connecting)),
          ],
          if (_state == _PageState.error) ...[
            Icon(Icons.error_outline_rounded, size: 48, color: context.pulseTokens.warning),
            const SizedBox(height: 10),
            Text(_error ?? t.dialogs.qr.error, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            Center(
              child: TextButton(
                onPressed: _openInBrowser,
                child: Text(t.dialogs.qr.openInBrowser),
              ),
            ),
          ],
          if (_response != null && _state != _PageState.loading && _state != _PageState.error) ...[
            Text(
              t.dialogs.qr.filesFrom(alias: _response!.info.alias),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            ..._response!.files.entries.map((entry) {
              final file = entry.value;
              final progress = _progress[entry.key] ?? 0;
              final done = _downloaded.contains(entry.key);

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(file.fileName, style: Theme.of(context).textTheme.bodyLarge),
                      const SizedBox(height: 4),
                      Text(
                        file.size.asReadableFileSize,
                        style: PulseTypography.tabular(Theme.of(context).textTheme.bodySmall ?? const TextStyle()),
                      ),
                      if ((_state == _PageState.downloading || _state == _PageState.paused) && !done) ...[
                        const SizedBox(height: 8),
                        CustomProgressBar(progress: progress > 0 ? progress : null),
                      ],
                      if (done)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Text(
                                t.general.finished,
                                style: TextStyle(color: Theme.of(context).colorScheme.primary),
                              ),
                              if (_savedFilePaths[entry.key] != null) ...[
                                const Spacer(),
                                TextButton.icon(
                                  onPressed: () => _openSavedFile(file.fileType, _savedFilePaths[entry.key]!),
                                  icon: const Icon(Icons.open_in_new, size: 18),
                                  label: Text(t.receiveHistoryPage.entryActions.open),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }),
            const SizedBox(height: 10),
            if (_state == _PageState.ready)
              FilledButton.icon(
                onPressed: () => _downloadAll(),
                icon: const Icon(Icons.download_rounded),
                label: Text(t.dialogs.qr.downloadAll),
              ),
            if (_state == _PageState.downloading)
              OutlinedButton.icon(
                key: const ValueKey('web-share-pause-btn'),
                onPressed: _pauseDownload,
                icon: const Icon(Icons.pause_rounded),
                label: Text(t.general.pause),
              ),
            if (_state == _PageState.paused)
              FilledButton.icon(
                key: const ValueKey('web-share-resume-btn'),
                onPressed: () => _downloadAll(resume: true),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(t.general.resume),
              ),
            if (_state == _PageState.finished) ...[
              Text(
                t.dialogs.qr.downloadFinished,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
              if (_savedFilePaths.isNotEmpty || _destinationDirectory != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (_savedFilePaths.isNotEmpty)
                      OutlinedButton.icon(
                        key: const ValueKey('web-share-open-file-btn'),
                        onPressed: _openFirstSavedFile,
                        icon: const Icon(Icons.open_in_new),
                        label: Text(t.receiveHistoryPage.entryActions.open),
                      ),
                    if (_destinationDirectory != null || _savedFilePaths.isNotEmpty)
                      OutlinedButton.icon(
                        key: const ValueKey('web-share-open-folder-btn'),
                        onPressed: _openSavedFolder,
                        icon: const Icon(Icons.folder_open),
                        label: Text(t.progressPage.actions.openFolder),
                      ),
                  ],
                ),
              ],
            ],
            if (checkPlatformIsDesktop())
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: TextButton(
                    onPressed: _openInBrowser,
                    child: Text(t.dialogs.qr.openInBrowser),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
