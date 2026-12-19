// Breeze 3.1: Inter's weights (400, 500, 600, 700, 800), as the app uses
// them, at 100 % and 200 % text, in one family read from
// ONGAKU_FONT_FILES (comma separated). Run once with the five static
// files and once with the variable one, then compare the pictures
// (skipped in a normal run).
//
//   flutter test test/breeze_inter_weights_test.dart \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_FONT_FILES=a.ttf,b.ttf \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/inter-shots
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _files = String.fromEnvironment('ONGAKU_FONT_FILES');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/inter-shots',
);

const _weights = [
  FontWeight.w400,
  FontWeight.w500,
  FontWeight.w600,
  FontWeight.w700,
  FontWeight.w800,
];

class _Sample extends StatelessWidget {
  const _Sample();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final weight in _weights)
              for (final size in [13.0, 16.0, 34.0])
                Text(
                  'Écoutés · Synchro 0123 Àé fi Ω ${weight.value}',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: TextStyle(
                    fontFamily: 'InterUnderTest',
                    fontSize: size,
                    fontWeight: weight,
                    color: Colors.black,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The bundled variable Inter gives each weight its own width: the
  // weight reaches the font's axis (a single weight would give one width).
  test('the bundled Inter has its five weights', () async {
    final loader = FontLoader('InterBundled')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/inter/Inter-Variable.ttf').readAsBytesSync(),
          ),
        ),
      );
    await loader.load();
    double width(FontWeight weight) {
      final painter = TextPainter(
        text: TextSpan(
          text: 'Écoutés · Synchro 0123',
          style: TextStyle(
            fontFamily: 'InterBundled',
            fontSize: 34,
            fontWeight: weight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    final widths = [for (final weight in _weights) width(weight)];
    for (var i = 1; i < widths.length; i++) {
      expect(widths[i], greaterThan(widths[i - 1]), reason: '$widths');
    }
  });

  testWidgets('Inter weights', (tester) async {
    final loader = FontLoader('InterUnderTest');
    for (final path in _files.split(',')) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
      );
    }
    await loader.load();
    Directory(_outDir).createSync(recursive: true);
    for (final scale in [1.0, 2.0]) {
      tester.view.physicalSize = const Size(900, 1400) * 2;
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        const RepaintBoundary(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Material(
              color: Colors.white,
              child: Align(alignment: Alignment.topLeft, child: _Sample()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() async {
        final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
          find.byType(RepaintBoundary).first,
        );
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File('$_outDir/weights-${(scale * 100).round()}.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      });
    }
  }, skip: !_shots);
}
