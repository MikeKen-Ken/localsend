import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';

final windowsFirewallProvider = NotifierProvider<WindowsFirewallService, WindowsFirewallState>((ref) {
  return WindowsFirewallService(initialRefreshDelay: const Duration(milliseconds: 600));
});

class WindowsFirewallService extends Notifier<WindowsFirewallState> {
  final WindowsFirewallHelper _helper;
  final Duration _initialRefreshDelay;
  Timer? _initTimer;

  WindowsFirewallService({
    WindowsFirewallHelper? helper,
    Duration initialRefreshDelay = Duration.zero,
  })  : _helper = helper ?? WindowsFirewallHelper(),
        _initialRefreshDelay = initialRefreshDelay;

  @override
  WindowsFirewallState init() {
    if (!checkPlatform([TargetPlatform.windows])) {
      return const WindowsFirewallState(status: WindowsFirewallStatus.unsupported);
    }

    if (_initialRefreshDelay <= Duration.zero) {
      unawaited(Future<void>.microtask(refresh));
    } else {
      _initTimer = Timer(_initialRefreshDelay, () => unawaited(refresh()));
    }
    return WindowsFirewallState(
      status: WindowsFirewallStatus.unknown,
      executablePath: _helper.executablePath,
    );
  }

  @override
  void dispose() {
    _initTimer?.cancel();
    _initTimer = null;
    super.dispose();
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
