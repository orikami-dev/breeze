import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/sound/equalizer_page.dart';
import 'package:musify/ongaku/sound/ondea_sound_page.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('ondea_sound');
    Hive.init(dir.path);
    await Hive.openBox('settings');
  });

  testWidgets('the Son page turns even volume and skipped silences on', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1800) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: OndeaSoundPage()));
    await tester.pumpAndSettle();

    expect(find.text('Even volume'), findsOneWidget);
    expect(evenVolume.value, isFalse);
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Even volume'),
          matching: find.byType(Row),
        ),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect(evenVolume.value, isTrue);
    expect(Hive.box('settings').get('ondeaEvenVolume'), isTrue);

    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Skip silences'),
          matching: find.byType(Row),
        ),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect(skipSilence.value, isTrue);
    expect(smartTransitions.value, isTrue);
  });

  test('presets fit the bands of the phone', () {
    expect(presetGains('balanced', 5, -15, 15), [0, 0, 0, 0, 0]);
    expect(presetGains('bassBoost', 5, -15, 15), [8, 8, 3, -2, -2]);
    // A phone with a narrower range: clamped.
    expect(presetGains('electronic', 3, -6, 6), [6, 3, 6]);
  });

  testWidgets('dragging a band of the equalizer sets its gain', (
    tester,
  ) async {
    final changes = <(int, double)>[];
    var gains = [0.0, 0.0, 0.0, 0.0, 0.0];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 360,
              child: EqualizerBoard(
                frequencies: const [60, 230, 910, 3600, 14000],
                gains: gains,
                min: -15,
                max: 15,
                onChanged: (band, gain) {
                  changes.add((band, gain));
                  setState(() => gains = [...gains]..[band] = gain);
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('14k'), findsOneWidget);
    expect(find.text('910'), findsOneWidget);

    // Band 1 (230 Hz) pulled to the top: +15 dB.
    final column = tester.getTopLeft(find.byType(EqualizerBoard));
    final x = column.dx + 360 / 5 * 1.5;
    final gesture = await tester.startGesture(Offset(x, column.dy + 115));
    await gesture.moveBy(const Offset(0, -40));
    await gesture.moveBy(const Offset(0, -200));
    await gesture.up();
    await tester.pump();

    expect(changes.last, (1, 15.0));
    expect(gains[1], 15);
    expect(find.text('+15 dB'), findsOneWidget);
  });
}
