import 'dart:typed_data';

import 'package:common/isolate.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:localsend_app/features/avatar/avatar_crop_page.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/alias_generator.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/device_avatar.dart';
import 'package:localsend_app/widget/dialogs/loading_dialog.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// 快捷编辑本机头像与设备名称的底部弹窗 / 对话框。
class DeviceProfileSheet extends StatefulWidget {
  const DeviceProfileSheet({super.key});

  static Future<void> open(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const DeviceProfileSheet(),
    );
  }

  @override
  State<DeviceProfileSheet> createState() => _DeviceProfileSheetState();
}

class _DeviceProfileSheetState extends State<DeviceProfileSheet> with Refena {
  late final TextEditingController _aliasController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final currentAlias = ref.read(settingsProvider).alias;
    _aliasController = TextEditingController(text: currentAlias);
  }

  @override
  void dispose() {
    _aliasController.dispose();
    super.dispose();
  }

  Future<void> _pickAndCrop() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) {
      return;
    }
    final bytes = await picked.readAsBytes();
    if (!mounted) {
      return;
    }
    await _cropAndSave(bytes);
  }

  Future<void> _editExisting() async {
    Uint8List? bytes;
    if (ref.read(avatarLocalProvider) > 0) {
      bytes = await AvatarService.readLocalAvatarBytes();
    } else {
      final url = ref.read(settingsProvider).avatarUrl?.trim();
      if (url == null || url.isEmpty || !mounted) {
        return;
      }
      // ignore: unawaited_futures
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const LoadingDialog(),
      );
      bytes = await AvatarService.fetchUrlImageBytes(url);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    if (bytes == null || img.decodeImage(bytes) == null) {
      if (mounted) {
        context.showSnackBar(t.settingsTab.network.avatar.fetchFailed);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    await _cropAndSave(bytes);
  }

  Future<void> _cropAndSave(Uint8List bytes) async {
    final cropped = await AvatarCropPage.open(context: context, imageBytes: bytes);
    if (cropped == null || !mounted) {
      return;
    }
    await ref.notifier(settingsProvider).setAvatarUrl(null);
    await ref.notifier(avatarLocalProvider).saveCropped(cropped, ref);
  }

  Future<void> _removeAvatar() async {
    if (ref.read(avatarLocalProvider) > 0) {
      await ref.notifier(avatarLocalProvider).clear(ref);
    }
    await ref.notifier(settingsProvider).setAvatarUrl(null);
  }

  Future<void> _saveAliasAndClose() async {
    if (_saving) {
      return;
    }
    final trimmed = _aliasController.text.trim();
    if (trimmed.isEmpty) {
      Navigator.of(context).pop();
      return;
    }

    setState(() => _saving = true);
    try {
      final oldAlias = ref.read(settingsProvider).alias;
      if (trimmed != oldAlias) {
        await ref.notifier(settingsProvider).setAlias(trimmed);
        final serverState = ref.read(serverProvider);
        if (serverState != null) {
          await ref.notifier(serverProvider).restartServer(
                alias: trimmed,
                port: serverState.port,
                https: serverState.https,
              );
          ref.redux(parentIsolateProvider).dispatch(IsolateSendMulticastRestartListenerAction());
        }
      }
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        context.showSnackBar(e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatarRevision = ref.watch(avatarLocalProvider);
    final avatarBytes = ref.watch(avatarLocalBytesProvider);
    final hasLocal = avatarRevision > 0 || avatarBytes != null;
    final avatarUrl = ref.watch(settingsProvider.select((s) => s.avatarUrl));
    final hasAvatar = hasLocal || (avatarUrl != null && avatarUrl.trim().isNotEmpty);
    final previewDevice = ref.watch(deviceFullInfoProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t.dialogs.deviceProfile.title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  DeviceAvatar(
                    device: previewDevice,
                    size: 64,
                    useLocalAvatarFile: hasLocal,
                    localAvatarRevision: avatarRevision,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _pickAndCrop,
                          icon: const Icon(Icons.image_outlined, size: 18),
                          label: Text(t.settingsTab.network.avatar.pickImage),
                        ),
                        if (hasAvatar) ...[
                          OutlinedButton.icon(
                            onPressed: _editExisting,
                            icon: const Icon(Icons.crop_outlined, size: 18),
                            label: Text(t.settingsTab.network.avatar.edit),
                          ),
                          OutlinedButton.icon(
                            onPressed: _removeAvatar,
                            icon: const Icon(Icons.delete_outline, size: 18),
                            label: Text(t.settingsTab.network.avatar.remove),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                t.dialogs.deviceProfile.aliasLabel,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _aliasController,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saveAliasAndClose(),
                      decoration: InputDecoration(
                        hintText: t.dialogs.deviceProfile.aliasHint,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: t.dialogs.deviceProfile.randomAlias,
                    onPressed: () {
                      setState(() {
                        _aliasController.text = generateRandomAlias();
                      });
                    },
                    icon: const Icon(Icons.casino_outlined),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: Text(t.general.cancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : _saveAliasAndClose,
                    child: Text(t.general.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
