import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart';
import 'package:localsend_app/util/native/ios_channel.dart';
import 'package:localsend_app/util/native/macos_channel.dart';
import 'package:refena_flutter/refena_flutter.dart';

Future<bool> getSystemAnimationsStatus() async {
  if (Platform.isAndroid) {
    return await getSystemAnimationsStatusAndroid();
  } else if (Platform.isIOS) {
    bool isReduceMotionEnabledBool = await isReduceMotionEnabledIOS();
    return !isReduceMotionEnabledBool;
  } else if (Platform.isMacOS) {
    bool isReduceMotionEnabledBool = await isReduceMotionEnabledMacOs();
    return !isReduceMotionEnabledBool;
  }

  return true; // Default to true for other platforms.
}

/// Safely resolves whether animations are enabled in both live app and isolated widget tests.
///
/// Falls back to [fallback] when [RefenaScope] or `persistenceProvider` is unavailable
/// (e.g., isolated widget tests that run `pumpAndSettle` without overriding persistence).
bool tryWatchAnimationEnabled(BuildContext context, {bool fallback = false}) {
  if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
    return false;
  }
  try {
    return context.ref.watch(animationProvider);
  } catch (_) {
    return fallback;
  }
}
