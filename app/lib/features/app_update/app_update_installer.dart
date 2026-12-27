import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/features/app_update/windows_updater_scripts.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/shared_preferences/shared_preferences_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class AppUpdateInstaller {
  static const primaryWindowsExeName = 'pulsedrop.exe';
  static const legacyWindowsExeName = 'localsend_app.exe';

  bool get isSupported {
    if (kIsWeb) {
      return false;
    }
    return Platform.isAndroid || Platform.isWindows;
  }

  Future<Directory> extractZip(File zipFile) async {
    final tempRoot = await getTemporaryDirectory();
    final out = Directory(p.join(tempRoot.path, 'pulsedrop_update_${DateTime.now().millisecondsSinceEpoch}'));
    if (await out.exists()) {
      await out.delete(recursive: true);
    }
    await out.create(recursive: true);
    await extractFileToDisk(zipFile.path, out.path);
    return resolveWindowsPayloadRoot(out);
  }

  @visibleForTesting
  static Future<({Directory rootDir, String exeName})> resolveWindowsPayload(
    Directory extracted, {
    String? preferredExeName,
  }) async {
    final candidates = <String>[];
    final seenLower = <String>{};
    for (final name in <String>[
      primaryWindowsExeName,
      if (preferredExeName != null && preferredExeName.trim().isNotEmpty) preferredExeName.trim(),
      legacyWindowsExeName,
    ]) {
      final lower = name.toLowerCase();
      if (seenLower.add(lower)) {
        candidates.add(name);
      }
    }

    final directExe = await _findCandidateExeInDir(extracted, candidates);
    if (directExe != null) {
      return (rootDir: extracted, exeName: directExe);
    }

    final dirs = (await extracted.list().toList()).whereType<Directory>().toList();
    if (dirs.length == 1) {
      final nestedExe = await _findCandidateExeInDir(dirs.first, candidates);
      if (nestedExe != null) {
        return (rootDir: dirs.first, exeName: nestedExe);
      }
    }
    for (final dir in dirs) {
      final nestedExe = await _findCandidateExeInDir(dir, candidates);
      if (nestedExe != null) {
        return (rootDir: dir, exeName: nestedExe);
      }
    }
    return (
      rootDir: extracted,
      exeName: (preferredExeName != null && preferredExeName.trim().isNotEmpty) ? preferredExeName.trim() : primaryWindowsExeName,
    );
  }

  static Future<String?> _findCandidateExeInDir(Directory dir, List<String> candidates) async {
    for (final candidate in candidates) {
      final file = File(p.join(dir.path, candidate));
      if (await file.exists()) {
        return candidate;
      }
    }
    return null;
  }

  @visibleForTesting
  static Future<Directory> resolveWindowsPayloadRoot(
    Directory extracted, {
    String? exeFileName,
  }) async {
    final payload = await resolveWindowsPayload(
      extracted,
      preferredExeName: exeFileName ?? (Platform.isWindows ? p.basename(Platform.resolvedExecutable) : primaryWindowsExeName),
    );
    return payload.rootDir;
  }

  Future<void> installAndroidApk(File apkFile) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('APK installation is supported only on Android');
    }
    final allowed = await android_channel.canRequestPackageInstalls();
    if (!allowed) {
      await android_channel.openUnknownSourcesSettings();
      throw StateError('Allow installation from unknown sources, then try the update again');
    }
    await android_channel.installApk(apkFile.path);
  }

  Future<void> applyWindowsZipUpdate(Directory extractedDir) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('ZIP self-update is supported only on Windows');
    }
    final exePath = Platform.resolvedExecutable;
    final installDir = File(exePath).parent.path;
    final payload = await resolveWindowsPayload(extractedDir, preferredExeName: p.basename(exePath));
    final payloadDir = payload.rootDir;
    final targetExePath = p.join(installDir, payload.exeName);
    final scriptFile = File(p.join(Directory.systemTemp.path, 'pulsedrop_updater_$pid.ps1'));
    await scriptFile.writeAsBytes(utf8.encode('\uFEFF$windowsUpdaterScript'), flush: true);
    final relaunchFile = File(p.join(Directory.systemTemp.path, 'pulsedrop_relaunch_$pid.ps1'));
    await relaunchFile.writeAsBytes(utf8.encode('\uFEFF$windowsRelaunchScript'), flush: true);

    await _startDetachedPowershell(
      scriptPath: scriptFile.path,
      extraArgs: [
        '-InstallDir',
        installDir,
        '-SourceDir',
        payloadDir.path,
        '-ExePath',
        targetExePath,
        '-OldExePath',
        exePath,
        '-TargetPid',
        '$pid',
        '-SkipLaunch',
      ],
    );
    await _startDetachedPowershell(
      scriptPath: relaunchFile.path,
      extraArgs: [
        '-InstallDir',
        installDir,
        '-ExePath',
        targetExePath,
        '-TargetPid',
        '$pid',
      ],
    );

    await Future<void>.delayed(const Duration(milliseconds: 800));
    SharedPreferencesFile.flushCurrentSync();
    exit(0);
  }
}

Future<void> _startDetachedPowershell({
  required String scriptPath,
  required List<String> extraArgs,
}) {
  return Process.start(
    'cmd.exe',
    [
      '/c',
      'start',
      '',
      '/min',
      'powershell.exe',
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      scriptPath,
      ...extraArgs,
    ],
    mode: ProcessStartMode.detached,
    runInShell: false,
  );
}
