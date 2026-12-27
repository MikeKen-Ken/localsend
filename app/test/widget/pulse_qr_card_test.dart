import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/widget/pulse_qr_card.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

void main() {
  testWidgets('PulseQrCard enforces white card, >=12px quiet zone, and black modules in light, dark, and OLED themes', (tester) async {
    for (final (mode, brightness) in [
      (ColorMode.localsend, Brightness.light),
      (ColorMode.localsend, Brightness.dark),
      (ColorMode.oled, Brightness.dark),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: getTheme(mode, brightness, null),
          home: const Scaffold(
            body: Center(
              child: PulseQrCard(
                data: 'http://192.168.1.10:53317?token=abc',
                size: 180,
                quietZonePadding: 4, // should clamp to >= 12
                caption: 'Scan me',
              ),
            ),
          ),
        ),
      );

      final material = tester.widget<Material>(
        find.descendant(of: find.byType(PulseQrCard), matching: find.byType(Material)).first,
      );
      expect(material.color, Colors.white, reason: 'Failed for $mode/$brightness');

      final padding = tester.widget<Padding>(
        find.descendant(of: find.byType(PulseQrCard), matching: find.byType(Padding)).first,
      );
      expect(padding.padding, const EdgeInsets.all(12.0));

      final card = tester.widget<PulseQrCard>(find.byType(PulseQrCard));
      expect(card.errorCorrectLevel, QrErrorCorrectLevel.Q);

      final qrView = tester.widget<PrettyQrView>(find.byType(PrettyQrView));
      final props = DiagnosticPropertiesBuilder();
      qrView.debugFillProperties(props);
      final decoration = props.properties
          .whereType<DiagnosticsProperty<PrettyQrDecoration>>()
          .first
          .value!;
      expect(decoration.shape, isA<PrettyQrSmoothSymbol>());
      final smooth = decoration.shape as PrettyQrSmoothSymbol;
      expect(smooth.color, Colors.black);
      expect(find.text('Scan me'), findsOneWidget);
    }
  });

  testWidgets('PulseQrCard avoids PrettyQrView rebuilds when parent rebuilds with same data', (tester) async {
    var tapped = 0;

    Widget buildHost(String caption) {
      return MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.dark, null),
        home: Scaffold(
          body: PulseQrCard(
            data: 'http://192.168.1.10:53317?token=stable',
            caption: caption,
            onTap: () => tapped++,
          ),
        ),
      );
    }

    await tester.pumpWidget(buildHost('Caption A'));

    var qrDataRebuilds = 0;
    var qrViewRebuilds = 0;
    final prev = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is PrettyQrView) {
        qrViewRebuilds++;
      }
      if (element.widget.runtimeType.toString() == 'PrettyQrDataView') {
        qrDataRebuilds++;
      }
      prev?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = prev);

    await tester.pumpWidget(buildHost('Caption B'));
    expect(qrViewRebuilds, 0);
    expect(qrDataRebuilds, 0);
    expect(find.text('Caption B'), findsOneWidget);

    await tester.tap(find.byType(PulseQrCard));
    expect(tapped, 1);

    await tester.pumpWidget(
      MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.dark, null),
        home: const Scaffold(
          body: PulseQrCard(
            data: 'http://192.168.1.10:53317?token=changed',
            caption: 'Caption B',
          ),
        ),
      ),
    );
    expect(qrDataRebuilds, 1);
  });
}
