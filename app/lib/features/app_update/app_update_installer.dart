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
    await extractZipSafe(zipFile, out);
    return resolveWindowsPayloadRoot(out);
  }

  @visibleForTesting
  static Future<void> extractZipSafe(File zipFile, Directory outDir) async {
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }

    final input = InputFileStream(zipFile.path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      try {
        final canonicalOut = p.canonicalize(outDir.path);
        final drivePrefixPattern = RegExp(r'^[A-Za-z]:');
        final validatedEntries = <({ArchiveFile entry, String targetPath})>[];

        for (final entry in archive) {
          if (entry.isSymbolicLink) {
            throw FormatException('Unsafe symlink entry in update archive: ${entry.name}');
          }
          final normalized = entry.name.replaceAll('\\', '/');
          if (normalized.isEmpty ||
              normalized.contains('\x00') ||
              drivePrefixPattern.hasMatch(normalized) ||
              normalized.startsWith('/')) {
            throw FormatException('Unsafe entry path in update archive: ${entry.name}');
          }
          final rawSegments = normalized.split('/');
          if (normalized.endsWith('/') && rawSegments.isNotEmpty) {
            rawSegments.removeLast();
          }
          if (rawSegments.isEmpty ||
              rawSegments.any((segment) => segment.isEmpty || segment == '.' || segment == '..')) {
            throw FormatException('Unsafe path segment in update archive: ${entry.name}');
          }
          final targetPath = p.joinAll([outDir.path, ...rawSegments]);
          if (!p.isWithin(canonicalOut, p.canonicalize(targetPath))) {
            throw FormatException('Path traversal entry in update archive: ${entry.name}');
          }
          validatedEntries.add((entry: entry, targetPath: targetPath));
        }

        for (final item in validatedEntries) {
          final entry = item.entry;
          final targetPath = item.targetPath;
          if (entry.isDirectory) {
            await Directory(targetPath).create(recursive: true);
          } else if (entry.isFile) {
            await Directory(p.dirname(targetPath)).create(recursive: true);
            final output = OutputFileStream(targetPath);
            try {
              entry.writeContent(output);
            } finally {
              await output.close();
            }
          }
        }
      } finally {
        await archive.clear();
      }
    } catch (_) {
      if (await outDir.exists()) {
        await outDir.delete(recursive: true);
      }
      rethrow;
    } finally {
      await input.close();
    }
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

  @visibleForTesting
  static bool isDirectoryWritable(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      return false;
    }
    final probe = File(p.join(dirPath, '.pulsedrop_write_probe_$pid'));
    try {
      probe.writeAsStringSync('probe', flush: true);
      if (probe.existsSync()) {
        probe.deleteSync();
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @visibleForTesting
  static String buildWindowsElevationArgumentList(List<String> args) {
    for (final arg in args) {
      if (arg.contains('"') || arg.contains('\r') || arg.contains('\n') || arg.contains('\x00')) {
        throw ArgumentError.value(arg, 'args', 'Illegal character in Windows updater argument');
      }
    }
    return args.map((arg) => '"$arg"').join(' ');
  }

  @visibleForTesting
  static String buildElevationBootstrapperScript(List<String> updaterArgs) {
    final quotedArgList = buildWindowsElevationArgumentList(updaterArgs);
    final escaped = quotedArgList.replaceAll("'", "''");
    return '''
\$ErrorActionPreference = 'Stop'
Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList '$escaped'
''';
  }

  Future<void> applyWindowsZipUpdate(
    Directory extractedDir, {
    String? receiptPath,
    Future<void> Function()? beforeExit,
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('ZIP self-update is supported only on Windows');
    }
    final exePath = Platform.resolvedExecutable;
    final installDir = File(exePath).parent.path;
    final payload = await resolveWindowsPayload(extractedDir, preferredExeName: p.basename(exePath));
    final payloadDir = payload.rootDir;
    final targetExePath = p.join(installDir, payload.exeName);
    final tempDir = Directory.systemTemp;
    final scriptFile = File(p.join(tempDir.path, 'pulsedrop_updater_$pid.ps1'));
    await scriptFile.writeAsBytes(utf8.encode('\uFEFF$windowsUpdaterScript'), flush: true);
    final relaunchFile = File(p.join(tempDir.path, 'pulsedrop_relaunch_$pid.ps1'));
    await relaunchFile.writeAsBytes(utf8.encode('\uFEFF$windowsRelaunchScript'), flush: true);

    final updaterLogPath = p.join(tempDir.path, 'pulsedrop_updater_$pid.log');
    final relaunchLogPath = p.join(tempDir.path, 'pulsedrop_relaunch_$pid.log');
    final updaterArgs = <String>[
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
      '-LogPath',
      updaterLogPath,
      if (receiptPath != null && receiptPath.isNotEmpty) ...['-ReceiptPath', receiptPath],
      '-SkipLaunch',
    ];

    if (isDirectoryWritable(installDir)) {
      await _startDetachedPowershell(
        scriptPath: scriptFile.path,
        extraArgs: updaterArgs,
      );
    } else {
      final elevationArgs = <String>[
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        scriptFile.path,
        ...updaterArgs,
      ];
      final elevationLauncherFile = File(p.join(tempDir.path, 'pulsedrop_elevate_$pid.ps1'));
      await elevationLauncherFile.writeAsBytes(
        utf8.encode('\uFEFF${buildElevationBootstrapperScript(elevationArgs)}'),
        flush: true,
      );
      ProcessResult result;
      try {
        result = await Process.run(
          'powershell.exe',
          [
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-WindowStyle',
            'Hidden',
            '-File',
            elevationLauncherFile.path,
          ],
          runInShell: false,
        );
      } finally {
        if (await elevationLauncherFile.exists()) {
          await elevationLauncherFile.delete();
        }
      }
      if (result.exitCode != 0) {
        if (await scriptFile.exists()) {
          await scriptFile.delete();
        }
        if (await relaunchFile.exists()) {
          await relaunchFile.delete();
        }
        throw StateError('Administrator permission is required to update $installDir');
      }
    }

    await _startDetachedPowershell(
      scriptPath: relaunchFile.path,
      extraArgs: [
        '-InstallDir',
        installDir,
        '-ExePath',
        targetExePath,
        '-TargetPid',
        '$pid',
        '-LogPath',
        relaunchLogPath,
        '-UpdaterLogPath',
        updaterLogPath,
      ],
    );

    if (beforeExit != null) {
      await beforeExit();
    }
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
    'powershell.exe',
    [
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
