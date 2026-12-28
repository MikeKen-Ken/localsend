import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/util/native/tray_helper.dart';
import 'package:tray_manager/tray_manager.dart' as tm;

FavoriteDevice _fav(int idx) => FavoriteDevice(
      id: 'id-$idx',
      fingerprint: 'fp-$idx',
      ip: '192.168.1.${100 + idx}',
      port: 53317,
      alias: 'Device$idx',
    );

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  group('buildTrayMenuItems', () {
    test('builds Windows submenu layout with #visualId status, Quick Save checks, Web Workspace, and top-3 favorites', () {
      final items = buildTrayMenuItems(
        alias: 'HostPC',
        localIps: const ['192.168.1.105', 'fe80::1'],
        quickSave: false,
        quickSaveFromFavorites: true,
        webWorkspaceActive: true,
        favorites: [_fav(1), _fav(2), _fav(3), _fav(4)],
        supportsSubmenu: true,
        platform: TargetPlatform.windows,
      );

      final status = items.first;
      expect(status.key, TrayMenuKey.status);
      expect(status.label, 'HostPC · #105');
      expect(status.disabled, isTrue);

      expect(items.any((i) => i.key == TrayEntry.open.name && i.label == t.tray.open), isTrue);

      final quickSave = items.firstWhere((i) => i.key == TrayMenuKey.quickSave);
      expect(quickSave.type, 'submenu');
      expect(quickSave.label, t.tray.quickSaveLabel(mode: t.receiveTab.quickSave.favorites));
      final qsChildren = quickSave.submenu!.items!;
      expect(qsChildren.firstWhere((i) => i.key == TrayMenuKey.quickSaveOff).checked, isFalse);
      expect(qsChildren.firstWhere((i) => i.key == TrayMenuKey.quickSaveFavorites).checked, isTrue);
      expect(qsChildren.firstWhere((i) => i.key == TrayMenuKey.quickSaveOn).checked, isFalse);

      final wsItem = items.firstWhere((i) => i.key == TrayMenuKey.webWorkspace);
      expect(wsItem.label, t.tray.webWorkspaceOpen);

      final clipSub = items.firstWhere((i) => i.key == TrayMenuKey.sendClipboard);
      expect(clipSub.type, 'submenu');
      final clipChildren = clipSub.submenu!.items!;
      expect(clipChildren.length, 3);
      expect(clipChildren.map((e) => e.key).toList(), ['send_clip_0', 'send_clip_1', 'send_clip_2']);
      expect(clipChildren.map((e) => e.label).toList(), ['Device1', 'Device2', 'Device3']);

      expect(
        items.any((i) => i.key == TrayMenuKey.openReceiveDir && i.label == t.tray.openReceiveFolder),
        isTrue,
      );
      expect(
        items.last,
        isA<tm.MenuItem>()
            .having((i) => i.key, 'key', TrayEntry.close.name)
            .having((i) => i.label, 'label', t.tray.closeWindows),
      );
    });

    test('handles empty IPs, empty favorites, quickSave=true precedence, and inactive workspace', () {
      final items = buildTrayMenuItems(
        alias: 'Desk',
        localIps: const [],
        quickSave: true,
        quickSaveFromFavorites: true,
        webWorkspaceActive: false,
        favorites: const [],
        supportsSubmenu: true,
        platform: TargetPlatform.windows,
      );

      expect(items.first.label, 'Desk');
      final quickSave = items.firstWhere((i) => i.key == TrayMenuKey.quickSave);
      final qsItems = quickSave.submenu!.items!;
      expect(qsItems.firstWhere((i) => i.key == TrayMenuKey.quickSaveOn).checked, isTrue);
      expect(qsItems.firstWhere((i) => i.key == TrayMenuKey.quickSaveFavorites).checked, isFalse);

      final wsItem = items.firstWhere((i) => i.key == TrayMenuKey.webWorkspace);
      expect(wsItem.label, t.tray.webWorkspaceStart);

      final clipSub = items.firstWhere((i) => i.key == TrayMenuKey.sendClipboard);
      final clipItems = clipSub.submenu!.items!;
      expect(clipItems.length, 1);
      expect(clipItems.single.key, TrayMenuKey.noFavorites);
      expect(clipItems.single.label, t.tray.noFavorites);
      expect(clipItems.single.disabled, isTrue);
    });

    test('falls back to flat menu items without submenus on Linux', () {
      final items = buildTrayMenuItems(
        alias: 'LinuxBox',
        localIps: const ['10.0.0.42'],
        quickSave: false,
        quickSaveFromFavorites: false,
        webWorkspaceActive: false,
        favorites: [_fav(1), _fav(2)],
        supportsSubmenu: false,
        platform: TargetPlatform.linux,
      );

      expect(items.any((i) => i.type == 'submenu'), isFalse);
      expect(items.first.label, 'LinuxBox · #42');
      expect(
        items.any((i) => i.key == TrayMenuKey.quickSaveCycle && i.label == t.tray.quickSaveLabel(mode: t.receiveTab.quickSave.off)),
        isTrue,
      );
      expect(items.any((i) => i.key == 'send_clip_0' && i.label == '${t.tray.sendClipboardTo}: Device1'), isTrue);
      expect(items.any((i) => i.key == 'send_clip_1' && i.label == '${t.tray.sendClipboardTo}: Device2'), isTrue);
      expect(items.last.label, t.tray.close);
    });

    test('parses send_clip index keys safely', () {
      expect(TrayMenuKey.parseSendClipIndex('send_clip_0'), 0);
      expect(TrayMenuKey.parseSendClipIndex('send_clip_2'), 2);
      expect(TrayMenuKey.parseSendClipIndex('send_clip_x'), isNull);
      expect(TrayMenuKey.parseSendClipIndex('open'), isNull);
      expect(TrayMenuKey.parseSendClipIndex(null), isNull);
    });
  });

  group('refreshTrayMenu macOS guard', () {
    test('returns immediately on macOS without invoking tray_manager channel', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      await refreshTrayMenu(
        alias: 'MacHost',
        localIps: const ['192.168.1.50'],
        quickSave: false,
        quickSaveFromFavorites: false,
        webWorkspaceActive: false,
        favorites: [_fav(1)],
      );
    });
  });
}
