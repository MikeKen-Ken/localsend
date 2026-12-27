import 'package:common/model/device.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/util/native/file_picker.dart';
import 'package:localsend_app/widget/dialogs/custom_bottom_sheet.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

class NoFilesDialog extends StatelessWidget {
  final Device? targetDevice;
  final bool background;

  const NoFilesDialog({
    super.key,
    this.targetDevice,
    this.background = false,
  });

  Future<void> _onPickOption(BuildContext context, FilePickerOption option) async {
    final ref = context.ref;
    final navigator = Navigator.of(context);
    final hostContext = Routerino.navigatorKey.currentContext ?? navigator.context;
    final beforeCount = ref.read(selectedSendingFilesProvider).length;

    navigator.pop();

    await ref.global.dispatchAsync(
      PickFileAction(
        option: option,
        context: hostContext,
      ),
    );

    if (targetDevice != null) {
      final afterFiles = ref.read(selectedSendingFilesProvider);
      if (afterFiles.length > beforeCount) {
        await ref.notifier(sendProvider).startSession(
              target: targetDevice!,
              files: afterFiles,
              background: background,
            );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = FilePickerOption.getOptionsForPlatform();
    final title = targetDevice != null ? t.dialogs.noFiles.sendToTitle(alias: targetDevice!.alias) : t.dialogs.noFiles.title;

    return CustomBottomSheet(
      title: title,
      description: t.dialogs.noFiles.content,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (MediaQuery.sizeOf(context).height * 0.28).clamp(120.0, 260.0),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: options.map((option) {
                  return FilledButton.tonalIcon(
                    key: ValueKey('no-files-pick-${option.name}'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(48, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    ),
                    onPressed: () => _onPickOption(context, option),
                    icon: Icon(option.icon, size: 16),
                    label: Text(option.label),
                  );
                }).toList(),
              ),
              const SizedBox(height: 6),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(48, 32),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(t.general.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
