import 'dart:async';

import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/web_receive_upload_page.dart';
import 'package:localsend_app/pages/web_share_download_page.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/short_code_client.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/web_share_url.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:url_launcher/url_launcher.dart';

class ShortCodeConnectDialog extends StatefulWidget {
  final ShortCodeClient? client;

  const ShortCodeConnectDialog({super.key, this.client});

  static Future<void> open(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => const ShortCodeConnectDialog(),
    );
  }

  @override
  State<ShortCodeConnectDialog> createState() => _ShortCodeConnectDialogState();
}

class _ShortCodeConnectDialogState extends State<ShortCodeConnectDialog> with Refena {
  late final ShortCodeClient _client = widget.client ?? ShortCodeClient();
  final _codeController = TextEditingController();
  final _targetController = TextEditingController();

  bool _showManualTarget = false;
  bool _submitting = false;
  String? _statusMessage;
  bool _isWarningStatus = false;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _codeController.dispose();
    _targetController.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() {
      _cooldownSeconds = seconds.clamp(1, kShortCodeCooldownDuration.inSeconds);
      _isWarningStatus = true;
      _statusMessage = t.dialogs.shortCodeConnect.cooldown(seconds: _cooldownSeconds);
    });

    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() {
          _cooldownSeconds = 0;
          _statusMessage = null;
        });
        return;
      }
      setState(() {
        _cooldownSeconds -= 1;
        _statusMessage = t.dialogs.shortCodeConnect.cooldown(seconds: _cooldownSeconds);
      });
    });
  }

  Future<void> _submit() async {
    if (_submitting || _cooldownSeconds > 0) {
      return;
    }

    final manualInput = _targetController.text.trim();
    final directLink = manualInput.isNotEmpty ? ShortCodeClient.tryParseDirectLink(manualInput) : null;
    if (directLink != null) {
      if (!mounted) {
        return;
      }
      context.pop();
      await _navigateFromDirectLink(directLink);
      return;
    }

    final code = normalizeShortCode(_codeController.text);
    if (code == null) {
      setState(() {
        _isWarningStatus = true;
        _statusMessage = t.dialogs.shortCodeConnect.incompleteCode;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _statusMessage = null;
    });

    final ShortCodeResolveResult result;
    if (manualInput.isNotEmpty) {
      final localIps = ref.read(localIpProvider).localIps;
      final settings = ref.read(settingsProvider);
      result = await _client.resolveManualTarget(
        targetInput: manualInput,
        localIps: localIps,
        defaultServerPort: settings.port,
        defaultHttps: settings.https,
        code: code,
      );
    } else {
      final devices = ref.read(nearbyDevicesProvider).allDevices.values.toList();
      result = await _client.resolveAcrossDevices(
        devices: devices,
        code: code,
      );
    }

    if (!mounted) {
      return;
    }

    setState(() => _submitting = false);

    switch (result.status) {
      case ShortCodeResolveStatus.matched:
        context.pop();
        await _navigateFromResolved(result);
        return;
      case ShortCodeResolveStatus.invalidCode:
        final remaining = result.remainingAttempts ?? 1;
        setState(() {
          _isWarningStatus = false;
          _statusMessage = result.isPostCooldown
              ? t.dialogs.shortCodeConnect.invalidCodeFinalWarning(n: remaining)
              : t.dialogs.shortCodeConnect.invalidCode(n: remaining);
        });
        return;
      case ShortCodeResolveStatus.cooldown:
        _startCooldown(result.retryAfterSeconds ?? kShortCodeCooldownDuration.inSeconds);
        return;
      case ShortCodeResolveStatus.ipBlocked:
        setState(() {
          _isWarningStatus = false;
          _statusMessage = t.dialogs.shortCodeConnect.ipBlocked;
        });
        return;
      case ShortCodeResolveStatus.expired:
        setState(() {
          _isWarningStatus = false;
          _statusMessage = t.dialogs.shortCodeConnect.expiredError;
        });
        return;
      case ShortCodeResolveStatus.consumed:
        setState(() {
          _isWarningStatus = false;
          _statusMessage = t.dialogs.shortCodeConnect.consumedError;
        });
        return;
      case ShortCodeResolveStatus.notFound:
        setState(() {
          _showManualTarget = true;
          _isWarningStatus = true;
          _statusMessage = t.dialogs.shortCodeConnect.notFoundHint;
        });
        return;
      case ShortCodeResolveStatus.networkError:
        setState(() {
          _showManualTarget = true;
          _isWarningStatus = false;
          _statusMessage = result.message ?? t.dialogs.shortCodeConnect.networkError;
        });
        return;
    }
  }

  Future<void> _navigateFromDirectLink(ParsedDirectLink link) async {
    if (link.mode == ShortCodeTargetMode.workspace) {
      final url = Uri(
        scheme: link.scheme,
        host: link.host,
        port: link.port,
        path: '/workspace',
        queryParameters: {
          'token': link.token,
          if (link.pin != null) 'pin': link.pin!,
        },
      );
      await launchUrl(url, mode: LaunchMode.externalApplication);
      return;
    }

    if (link.mode == ShortCodeTargetMode.send) {
      await context.push(
        () => WebShareDownloadPage(
          url: WebShareUrl(
            scheme: link.scheme,
            host: link.host,
            port: link.port,
            token: link.token,
            pin: link.pin,
          ),
        ),
      );
      return;
    }

    final files = ref.read(selectedSendingFilesProvider);
    await context.push(
      () => WebReceiveUploadPage(
        scheme: link.scheme,
        host: link.host,
        port: link.port,
        token: link.token,
        initialFiles: files,
      ),
    );
  }

  Future<void> _navigateFromResolved(ShortCodeResolveResult result) async {
    if (result.mode == ShortCodeTargetMode.workspace) {
      final useHttp = result.httpPort != null;
      final url = Uri(
        scheme: useHttp ? 'http' : result.scheme!,
        host: stripIpv6ZoneId(result.host!),
        port: result.httpPort ?? result.port!,
        path: '/workspace',
        queryParameters: {'token': result.token!},
      );
      await launchUrl(url, mode: LaunchMode.externalApplication);
      return;
    }

    if (result.mode == ShortCodeTargetMode.send) {
      await context.push(
        () => WebShareDownloadPage(
          url: WebShareUrl(
            scheme: result.scheme!,
            host: result.host!,
            port: result.port!,
            token: result.token,
          ),
        ),
      );
      return;
    }

    final files = ref.read(selectedSendingFilesProvider);
    await context.push(
      () => WebReceiveUploadPage(
        scheme: result.scheme!,
        host: result.host!,
        port: result.port!,
        httpPort: result.httpPort,
        token: result.token!,
        initialFiles: files,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canSubmit = !_submitting && _cooldownSeconds == 0;

    return AlertDialog(
      title: Text(t.dialogs.shortCodeConnect.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t.dialogs.shortCodeConnect.description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('short-code-input'),
                controller: _codeController,
                autofocus: true,
                enabled: canSubmit,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 11,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                decoration: InputDecoration(
                  counterText: '',
                  labelText: t.dialogs.shortCodeConnect.codeLabel,
                  hintText: '482 917',
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('manual-target-toggle'),
                  onPressed: () {
                    setState(() => _showManualTarget = !_showManualTarget);
                  },
                  icon: Icon(_showManualTarget ? Icons.expand_less : Icons.expand_more, size: 18),
                  label: Text(t.dialogs.shortCodeConnect.manualTargetToggle),
                ),
              ),
              if (_showManualTarget) ...[
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('manual-target-input'),
                  controller: _targetController,
                  enabled: canSubmit,
                  decoration: InputDecoration(
                    labelText: t.dialogs.shortCodeConnect.manualTargetLabel,
                    hintText: t.dialogs.shortCodeConnect.manualTargetHint,
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('short-code-status'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: (_isWarningStatus ? colorScheme.warning : colorScheme.error).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: _isWarningStatus ? colorScheme.warning : colorScheme.error,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => context.pop(),
          child: Text(t.general.cancel),
        ),
        FilledButton(
          key: const ValueKey('short-code-submit-btn'),
          onPressed: canSubmit ? _submit : null,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(t.dialogs.shortCodeConnect.connectAction),
        ),
      ],
    );
  }
}
