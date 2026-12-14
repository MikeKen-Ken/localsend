import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';

final windowsFirewallProvider = NotifierProvider<WindowsFirewallService, WindowsFirewallState>((ref) {
  return WindowsFirewallService();
});

class WindowsFirewallService extends Notifier<WindowsFirewallState> {
  final WindowsFirewallHelper _helper;

  WindowsFirewallService({WindowsFirewallHelper? helper})
      : _helper = helper ?? WindowsFirewallHelper();

  @override
  WindowsFirewallState init() {
    if (!checkPlatform([TargetPlatform.windows])) {
      return const WindowsFirewallState(status: WindowsFirewallStatus.unsupported);
    }

    unawaited(Future<void>.microtask(refresh));
    return WindowsFirewallState(
      status: WindowsFirewallStatus.unknown,
      executablePath: _helper.executablePath,
    );
  }

  Future<void> refresh() async {
    if (!checkPlatform([TargetPlatform.windows]) || state.isBusy) {
      return;
    }
    state = state.copyWith(isBusy: true);
    state = await _helper.checkStatus();
  }

  Future<void> allowApp() async {
    if (!checkPlatform([TargetPlatform.windows]) || state.isBusy) {
      return;
    }
    state = state.copyWith(isBusy: true);
    state = await _helper.allowApp();
  }

  Future<void> removeRules() async {
    if (!checkPlatform([TargetPlatform.windows]) || state.isBusy) {
      return;
    }
    state = state.copyWith(isBusy: true);
    state = await _helper.removeRules();
  }
}
