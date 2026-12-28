import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/app_chunked_transfer_client.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/util/web_receive_client.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

enum _UploadPageState { loading, ready, uploading, paused, error }

class WebReceiveUploadPage extends StatefulWidget {
  final String scheme;
  final String host;
  final int port;
  final int? httpPort;
  final String token;
  final List<CrossFile> initialFiles;

  const WebReceiveUploadPage({
    super.key,
    required this.scheme,
    required this.host,
    required this.port,
    this.httpPort,
    required this.token,
    this.initialFiles = const [],
  });

  @override
  State<WebReceiveUploadPage> createState() => _WebReceiveUploadPageState();
}

class _WebReceiveUploadPageState extends State<WebReceiveUploadPage> with Refena {
  final _client = WebReceiveClient();
  final _senderNameController = TextEditingController();
  final _messageController = TextEditingController();

  _UploadPageState _pageState = _UploadPageState.loading;
  WebReceiveTargetInfo? _info;
  String? _error;
  late List<CrossFile> _files;
  final Map<String, double> _progress = {};
  final Set<String> _uploadedIds = {};
  bool _canceled = false;
  bool _paused = false;
  String? _activeSessionId;
  List<({String id, CrossFile file})>? _activeFileEntries;
  Map<String, String>? _activeFileTokens;
  VoidCallback? _abortPrepare;

  @override
  void initState() {
    super.initState();
    _files = List<CrossFile>.from(widget.initialFiles);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _senderNameController.text = ref.read(settingsProvider).alias;
      await _loadInfo();
    });
  }

  @override
  void dispose() {
    _canceled = true;
    _abortPrepare?.call();
    _abortPrepare = null;
    _senderNameController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    setState(() {
      _pageState = _UploadPageState.loading;
      _error = null;
    });

    final result = await _client.fetchInfo(
      scheme: widget.scheme,
      host: widget.host,
      port: widget.port,
      token: widget.token,
    );

    if (!mounted) {
      return;
    }

    if (result.statusCode != 200 || result.info == null) {
      setState(() {
        _pageState = _UploadPageState.error;
        _error = switch (result.reason) {
          'expired' => t.webReceivePage.webUpload.expiredError,
          'consumed' => t.webReceivePage.webUpload.consumedError,
          'invalid' => t.webReceivePage.webUpload.invalidLinkError,
          _ => result.message ?? t.dialogs.qr.error,
        };
      });
      return;
    }

    setState(() {
      _info = result.info;
      _pageState = _UploadPageState.ready;
    });
  }

  Future<void> _pickFiles() async {
    try {
      final picked = <CrossFile>[];
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final result = await android_channel.pickFilesAndroid();
        if (result != null) {
          for (final item in result) {
            picked.add(await CrossFileConverters.convertFileInfo(item));
          }
        }
      } else {
        final result = await openFiles();
        for (final item in result) {
          picked.add(await CrossFileConverters.convertXFile(item));
        }
      }

      if (!mounted || picked.isEmpty) {
        return;
      }

      setState(() {
        _files.addAll(picked);
      });
    } catch (e) {
      if (mounted) {
        context.showSnackBar(e.toString());
      }
    }
  }

  Future<String?> _promptPin({required bool showInvalid}) async {
    return showDialog<String>(
      context: context,
      builder: (_) => PinDialog(
        obscureText: true,
        showInvalidPin: showInvalid,
      ),
    );
  }

  Future<void> _sendFiles([String? pin]) async {
    if (_files.isEmpty) {
      context.showSnackBar(t.webReceivePage.webUpload.noFilesSelected);
      return;
    }

    final fileEntries = <({String id, CrossFile file})>[
      for (var i = 0; i < _files.length; i++) (id: 'f_$i', file: _files[i]),
    ];

    setState(() {
      _pageState = _UploadPageState.uploading;
      _canceled = false;
      _paused = false;
      _activeSessionId = null;
      _activeFileEntries = null;
      _activeFileTokens = null;
      _progress.clear();
      _uploadedIds.clear();
    });

    final senderAlias = _senderNameController.text.trim().isEmpty
        ? ref.read(settingsProvider).alias
        : _senderNameController.text.trim();

    final prep = await _client.prepareUpload(
      scheme: widget.scheme,
      host: widget.host,
      port: widget.port,
      token: widget.token,
      senderName: senderAlias,
      files: fileEntries,
      pin: pin,
      onAbortReady: (abort) => _abortPrepare = abort,
    );
    _abortPrepare = null;

    if (!mounted) {
      return;
    }

    if (_canceled || prep.reason == 'canceled') {
      setState(() => _pageState = _UploadPageState.ready);
      context.showSnackBar(t.webReceivePage.webUpload.canceled);
      return;
    }

    if (prep.statusCode == 401) {
      setState(() => _pageState = _UploadPageState.ready);
      final entered = await _promptPin(showInvalid: pin != null);
      if (entered != null && entered.isNotEmpty && mounted) {
        await _sendFiles(entered);
      }
      return;
    }

    if (prep.statusCode != 200 || prep.sessionId == null) {
      setState(() => _pageState = _UploadPageState.ready);
      context.showSnackBar(_describePrepareError(prep));
      return;
    }

    _activeSessionId = prep.sessionId;
    _activeFileEntries = fileEntries;
    _activeFileTokens = prep.fileTokens;
    await _uploadRemainingFiles();
  }

  Future<void> _resumeUpload() async {
    if (_activeSessionId == null || _activeFileEntries == null || _activeFileTokens == null) {
      await _sendFiles();
      return;
    }
    setState(() {
      _pageState = _UploadPageState.uploading;
      _paused = false;
      _canceled = false;
    });
    await _uploadRemainingFiles();
  }

  void _pauseUpload() {
    setState(() {
      _paused = true;
      _pageState = _UploadPageState.paused;
    });
  }

  Future<void> _uploadRemainingFiles() async {
    final sessionId = _activeSessionId;
    final fileEntries = _activeFileEntries;
    final fileTokens = _activeFileTokens;
    if (sessionId == null || fileEntries == null || fileTokens == null) {
      return;
    }

    var allSucceeded = true;

    for (final entry in fileEntries) {
      if (!mounted || _canceled || _paused) {
        allSucceeded = false;
        break;
      }
      if (_uploadedIds.contains(entry.id)) {
        continue;
      }
      final fileToken = fileTokens[entry.id];
      if (fileToken == null) {
        allSucceeded = false;
        continue;
      }

      try {
        final useChunked = entry.file.size > kAppChunkedResumeThresholdBytes;
        if (useChunked) {
          final finished = await _client.uploadFileChunked(
            scheme: widget.scheme,
            host: widget.host,
            port: widget.port,
            token: widget.token,
            sessionId: sessionId,
            fileId: entry.id,
            fileToken: fileToken,
            file: entry.file,
            isPaused: () => _paused,
            isCanceled: () => _canceled,
            onProgress: (sentBytes) {
              if (mounted && entry.file.size > 0) {
                setState(() {
                  _progress[entry.id] = (sentBytes / entry.file.size).clamp(0.0, 1.0);
                });
              }
            },
          );
          if (!finished) {
            allSucceeded = false;
            break;
          }
        } else {
          await _client.uploadFile(
            scheme: widget.scheme,
            host: widget.host,
            port: widget.port,
            token: widget.token,
            sessionId: sessionId,
            fileId: entry.id,
            fileToken: fileToken,
            file: entry.file,
            isCanceled: () => _canceled || _paused,
            onProgress: (sentBytes) {
              if (mounted && entry.file.size > 0) {
                setState(() {
                  _progress[entry.id] = (sentBytes / entry.file.size).clamp(0.0, 1.0);
                });
              }
            },
          );
        }
        if (mounted) {
          setState(() {
            _progress[entry.id] = 1.0;
            _uploadedIds.add(entry.id);
          });
        }
      } catch (e) {
        allSucceeded = false;
        if (mounted && !_canceled && !_paused) {
          context.showSnackBar('${entry.file.name}: $e');
        }
      }
    }

    if (!mounted) {
      return;
    }

    if (_paused) {
      setState(() => _pageState = _UploadPageState.paused);
      return;
    }

    setState(() {
      _activeSessionId = null;
      _activeFileEntries = null;
      _activeFileTokens = null;
      _pageState = _UploadPageState.ready;
      if (allSucceeded) {
        _files.clear();
      }
    });

    if (allSucceeded) {
      context.showSnackBar(t.webReceivePage.webUpload.uploadSuccess);
      await _loadInfo();
    } else if (_canceled) {
      context.showSnackBar(t.webReceivePage.webUpload.canceled);
    }
  }

  Future<void> _sendMessage([String? pin]) async {
    final text = _messageController.text.trim();
    if (text.isEmpty) {
      context.showSnackBar(t.webReceivePage.webUpload.emptyMessage);
      return;
    }

    setState(() {
      _pageState = _UploadPageState.uploading;
      _canceled = false;
    });

    final prep = await _client.prepareUpload(
      scheme: widget.scheme,
      host: widget.host,
      port: widget.port,
      token: widget.token,
      senderName: _senderNameController.text.trim().isEmpty
          ? ref.read(settingsProvider).alias
          : _senderNameController.text.trim(),
      messageText: text,
      pin: pin,
      onAbortReady: (abort) => _abortPrepare = abort,
    );
    _abortPrepare = null;

    if (!mounted) {
      return;
    }

    if (_canceled || prep.reason == 'canceled') {
      setState(() => _pageState = _UploadPageState.ready);
      context.showSnackBar(t.webReceivePage.webUpload.canceled);
      return;
    }

    if (prep.statusCode == 401) {
      setState(() => _pageState = _UploadPageState.ready);
      final entered = await _promptPin(showInvalid: pin != null);
      if (entered != null && entered.isNotEmpty && mounted) {
        await _sendMessage(entered);
      }
      return;
    }

    setState(() => _pageState = _UploadPageState.ready);
    if (prep.statusCode == 200) {
      _messageController.clear();
      context.showSnackBar(t.webReceivePage.webUpload.messageSuccess);
      await _loadInfo();
    } else {
      context.showSnackBar(_describePrepareError(prep));
    }
  }

  Future<void> _cancelUpload() async {
    _canceled = true;
    _abortPrepare?.call();
    _abortPrepare = null;
    final sessionId = _activeSessionId;
    if (sessionId != null) {
      await _client.cancelSession(
        scheme: widget.scheme,
        host: widget.host,
        port: widget.port,
        token: widget.token,
        sessionId: sessionId,
      );
    }
    if (mounted) {
      setState(() {
        _pageState = _UploadPageState.ready;
        _paused = false;
        _activeSessionId = null;
        _activeFileEntries = null;
        _activeFileTokens = null;
      });
    }
  }

  String _describePrepareError(WebReceivePrepareResult prep) {
    if (prep.statusCode == 429) {
      return t.webReceivePage.webUpload.tooManyAttempts;
    }
    if (prep.statusCode == 403) {
      return switch (prep.reason) {
        'expired' => t.webReceivePage.webUpload.expiredError,
        'consumed' => t.webReceivePage.webUpload.consumedError,
        'rejected' => t.webReceivePage.webUpload.rejected,
        _ => t.webReceivePage.webUpload.invalidLinkError,
      };
    }
    return prep.message ?? t.webReceivePage.webUpload.uploadFailed;
  }

  Future<void> _openInBrowser() async {
    final useHttpPort = widget.httpPort != null;
    final uri = Uri(
      scheme: useHttpPort ? 'http' : widget.scheme,
      host: widget.host,
      port: useHttpPort ? widget.httpPort! : widget.port,
      path: webReceivePageRoute,
      queryParameters: {'token': widget.token},
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isUploading = _pageState == _UploadPageState.uploading;
    final isPaused = _pageState == _UploadPageState.paused;
    final isActiveTransfer = isUploading || isPaused;

    return Scaffold(
      appBar: basicLocalSendAppbar(t.webReceivePage.webUpload.title),
      body: ResponsiveListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_pageState == _UploadPageState.loading) ...[
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 16),
            Center(child: Text(t.dialogs.qr.connecting)),
          ] else if (_pageState == _UploadPageState.error) ...[
            Icon(Icons.error_outline_rounded, size: 48, color: context.pulseTokens.warning),
            const SizedBox(height: 12),
            Text(_error ?? t.dialogs.qr.error, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Center(
              child: TextButton(
                onPressed: _openInBrowser,
                child: Text(t.dialogs.qr.openInBrowser),
              ),
            ),
          ] else if (_info != null) ...[
            Card(
              color: colorScheme.secondaryContainer.withValues(alpha: 0.55),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.webReceivePage.webUpload.sendTo(alias: _info!.receiverAlias),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _info!.maxUses == null
                          ? t.webReceivePage.webUpload.usesStatusUnlimited
                          : t.webReceivePage.webUpload.usesStatusLimited(
                              remaining: _info!.remainingUses ?? 0,
                              total: _info!.maxUses!,
                            ),
                      style: PulseTypography.tabular(
                        Theme.of(context).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant) ??
                            TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _senderNameController,
              enabled: !isUploading,
              decoration: InputDecoration(
                labelText: t.webReceivePage.webUpload.senderNameLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.webReceivePage.webUpload.selectedFiles,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: isActiveTransfer ? null : _pickFiles,
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(t.webReceivePage.webUpload.selectFiles),
                        ),
                      ],
                    ),
                    if (_files.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      for (var i = 0; i < _files.length; i++) ...[
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(_files[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _files[i].size.asReadableFileSize,
                                style: PulseTypography.tabular(const TextStyle()),
                              ),
                              if (isActiveTransfer) ...[
                                const SizedBox(height: 4),
                                CustomProgressBar(
                                  progress: _uploadedIds.contains('f_$i') ? 1.0 : _progress['f_$i'],
                                ),
                              ],
                            ],
                          ),
                          trailing: isActiveTransfer
                              ? (_uploadedIds.contains('f_$i')
                                  ? Icon(Icons.check_circle, color: colorScheme.primary)
                                  : null)
                              : IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    setState(() => _files.removeAt(i));
                                  },
                                ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 10),
                    if (isUploading)
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const ValueKey('web-receive-pause-btn'),
                              onPressed: _pauseUpload,
                              icon: const Icon(Icons.pause_rounded),
                              label: Text(t.general.pause),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _cancelUpload,
                              icon: const Icon(Icons.cancel_outlined),
                              label: Text(t.webReceivePage.webUpload.cancel),
                            ),
                          ),
                        ],
                      )
                    else if (isPaused)
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              key: const ValueKey('web-receive-resume-btn'),
                              onPressed: _resumeUpload,
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: Text(t.general.resume),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _cancelUpload,
                              icon: const Icon(Icons.cancel_outlined),
                              label: Text(t.webReceivePage.webUpload.cancel),
                            ),
                          ),
                        ],
                      )
                    else
                      FilledButton.icon(
                        onPressed: _files.isEmpty ? null : () => _sendFiles(),
                        icon: const Icon(Icons.upload_rounded),
                        label: Text(t.webReceivePage.webUpload.sendFiles),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      t.webReceivePage.webUpload.sendMessageTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _messageController,
                      enabled: !isActiveTransfer,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: t.webReceivePage.webUpload.messagePlaceholder,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        onPressed: isActiveTransfer ? null : () => _sendMessage(),
                        child: Text(t.webReceivePage.webUpload.sendMessage),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: _openInBrowser,
                child: Text(t.dialogs.qr.openInBrowser),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
