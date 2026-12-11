import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/ui/snackbar.dart';

class ShortCodeEntryCard extends StatelessWidget {
  final Key? cardKey;
  final String shortAddress;
  final String shortCode;
  final ShortCodeGuardState guardState;
  final bool isSingleUse;
  final VoidCallback? onRotateShortCode;
  final Key? copyCodeButtonKey;
  final Key? rotateCodeButtonKey;
  final Key? anomalyRotateButtonKey;
  final bool compact;

  const ShortCodeEntryCard({
    super.key,
    this.cardKey,
    required this.shortAddress,
    required this.shortCode,
    required this.guardState,
    required this.isSingleUse,
    this.onRotateShortCode,
    this.copyCodeButtonKey,
    this.rotateCodeButtonKey,
    this.anomalyRotateButtonKey,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final formattedCode = formatShortCode(shortCode);
    final showGlobalAnomaly = guardState.hasGlobalAnomaly;
    final showSingleUseWarning = !showGlobalAnomaly && isSingleUse && guardState.hasAnyLockedIp;
    final showAnomalyBanner = showGlobalAnomaly || showSingleUseWarning;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: cardKey,
          padding: EdgeInsets.fromLTRB(12, compact ? 8 : 10, 6, compact ? 8 : 10),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: colorScheme.primary.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.language_rounded, size: 16, color: colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectableText(
                        shortAddress,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: t.general.copy,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.content_copy, size: 17),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: shortAddress));
                      if (context.mounted && checkPlatformIsDesktop()) {
                        context.showSnackBar(t.general.copiedToClipboard);
                      }
                    },
                  ),
                ],
              ),
              Divider(height: compact ? 8 : 12, color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          t.dialogs.shortCodeConnect.codeLabel,
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                        SelectableText(
                          formattedCode,
                          style: (compact
                                  ? Theme.of(context).textTheme.titleLarge
                                  : Theme.of(context).textTheme.headlineSmall)
                              ?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: copyCodeButtonKey,
                    tooltip: t.general.copy,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.content_copy, size: 17),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: shortCode));
                      if (context.mounted && checkPlatformIsDesktop()) {
                        context.showSnackBar(t.general.copiedToClipboard);
                      }
                    },
                  ),
                  if (onRotateShortCode != null)
                    IconButton(
                      key: rotateCodeButtonKey,
                      tooltip: t.dialogs.shortCodeConnect.rotateCode,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.refresh, size: 18),
                      onPressed: onRotateShortCode,
                    ),
                ],
              ),
            ],
          ),
        ),
        if (showAnomalyBanner) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colorScheme.warning.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 20, color: colorScheme.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    showGlobalAnomaly
                        ? t.dialogs.shortCodeConnect.anomalyGlobalWarning(count: guardState.totalFailedAttempts)
                        : t.dialogs.shortCodeConnect.anomalySingleUseWarning,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                  ),
                ),
                if (onRotateShortCode != null) ...[
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    key: anomalyRotateButtonKey,
                    onPressed: onRotateShortCode,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    child: Text(t.dialogs.shortCodeConnect.rotateCodeAction),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
