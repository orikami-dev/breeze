import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/screens/ongaku_acoustic_test_page.dart';
import 'package:musify/ongaku/screens/ongaku_sound_page.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_math.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('ongaku_sound_page');
    Hive.init(dir.path);
    await Hive.openBox('settings');
  });

  testWidgets('a sound layer can be chosen', (tester) async {
    tester.view.physicalSize = const Size(390, 2400) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    OngakuSoundEngine.supported.value = true;
    await tester.pumpWidget(const MaterialApp(home: OngakuSoundPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rock'));
    await tester.pumpAndSettle();
    expect(soundLayer.value, SoundLayer.rock);
    await tester.tap(find.text('Jazz'));
    await tester.pumpAndSettle();
    expect(soundLayer.value, SoundLayer.jazz);
  });

  testWidgets("Breeze 3.3: a TV's own speakers are not a phone's", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 2400) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => BreezeTv.debugSet(false));
    await tester.pumpWidget(const MaterialApp(home: OngakuSoundPage()));
    expect(find.text('Phone speaker'), findsOneWidget);
    BreezeTv.debugSet(true);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpWidget(const MaterialApp(home: OngakuSoundPage()));
    expect(find.text('TV speakers'), findsOneWidget);
    expect(find.text('Phone speaker'), findsNothing);
    expect(find.byIcon(Icons.tv_rounded), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: OngakuAcousticTestPage()));
    expect(find.textContaining('hold the remote'), findsOneWidget);
    expect(find.textContaining('hold the phone'), findsNothing);
  });
}
