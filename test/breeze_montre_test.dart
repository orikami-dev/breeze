// Breeze 3.0 « Écrans »: what a Wear OS watch gets from the phone's media
// session (lib/ongaku/montre/): J'aime first among the custom actions,
// shuffle/repeat/Mode doux only where they mean something, and every
// custom action the session offers is one the app handles.
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/montre/montre_actions.dart';
import 'package:musify/ongaku/services/ongaku_notification.dart';
import 'package:musify/services/settings_manager.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_montre_test');
    Hive.init(directory.path);
    for (final box in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(box);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  List<String> customNames(List<MediaControl> controls) => [
    for (final c in controls)
      if (c.customAction != null) c.customAction!.name,
  ];

  test('a song: J\'aime first, then Aléatoire, Répéter, Mode doux', () {
    shuffleNotifier.value = true;
    repeatNotifier.value = AudioServiceRepeatMode.all;
    final controls = ongakuControls(
      playing: true,
      hasMultipleTracks: true,
      currentSong: {'ytid': 'song', 'title': 'Titre'},
    );
    expect(controls.first.customAction?.name, ongakuLikeAction);
    expect(customNames(controls), [
      ongakuLikeAction,
      ongakuShuffleAction,
      ongakuRepeatAction,
      'ongakuCrossfade',
    ]);
    // Each one has an icon and a label for the watch's list.
    for (final c in controls.where((c) => c.customAction != null)) {
      expect(c.androidIcon, startsWith('drawable/ic_breeze_action_'));
      expect(c.label, isNotEmpty);
    }
    expect(controls.where((c) => c.customAction == null).map((c) => c.action), [
      MediaAction.skipToPrevious,
      MediaAction.pause,
      MediaAction.skipToNext,
    ]);
  });

  test('a live radio keeps J\'aime only', () {
    final live = {'ytid': 'radio', 'title': 'FIP', 'isLive': true};
    expect(breezeSessionQueueActions(live), isFalse);
    expect(breezeSessionQueueActions({'ytid': 'song'}), isTrue);
    expect(breezeSessionQueueActions(null), isTrue);
    final controls = ongakuControls(
      playing: true,
      hasMultipleTracks: false,
      currentSong: live,
    );
    expect(customNames(controls), [ongakuLikeAction]);
    expect(controls.where((c) => c.customAction == null).map((c) => c.action), [
      MediaAction.rewind,
      MediaAction.pause,
      MediaAction.fastForward,
    ]);
  });

  test('an unknown action is left to upstream', () async {
    expect(await ongakuCustomAction('somethingElse'), isFalse);
  });
}
