import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show applicationDirPath;
import 'package:musify/ongaku/profils/profils_data.dart';
import 'package:musify/ongaku/profils/profils_engine.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/io_service.dart';

/// Breeze 3.0 « Profils »: a downloaded file is shared by the profiles
/// that downloaded the song, and stays while one of them keeps it.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('breeze_profils_files');
    applicationDirPath = root.path;
    Hive.init('${root.path}/hive');
    for (final name in {
      ...profilLibraryBoxes,
      'settings',
      'userNoBackup',
      'cache',
      ProfilsEngine.registryBox,
    }) {
      await Hive.openBox(name);
    }
    BreezeProfils.engine = ProfilsEngine();
    userOfflineSongs.value = [];
  });

  tearDown(() async {
    BreezeProfils.registry.value = null;
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<void> download(String ytid) async {
    final file = File(FilePaths.getAudioPath(ytid));
    await file.parent.create(recursive: true);
    await file.writeAsString('audio');
    final list = [
      ...(Hive.box('userNoBackup').get('offlineSongs', defaultValue: [])
          as List),
      {'ytid': ytid, 'title': ytid, 'audioPath': file.path},
    ];
    await Hive.box('userNoBackup').put('offlineSongs', list);
  }

  test('one profile alone: nothing changes', () async {
    await BreezeProfils.start();
    await download('aaaaaaaaaaa');
    expect(await BreezeProfils.keptByAnotherProfile('aaaaaaaaaaa'), isFalse);
    expect(await BreezeProfils.adoptSharedDownload('aaaaaaaaaaa'), isFalse);
  });

  test(
    'a second profile takes the file instead of downloading it again',
    () async {
      await BreezeProfils.start();
      await download('aaaaaaaaaaa');
      final lea = (await BreezeProfils.add(name: 'Léa'))!;
      await BreezeProfils.engine.switchTo(lea.id);
      BreezeProfils.registry.value = await BreezeProfils.engine.load();

      expect(await BreezeProfils.adoptSharedDownload('bbbbbbbbbbb'), isFalse);
      expect(await BreezeProfils.adoptSharedDownload('aaaaaaaaaaa'), isTrue);
      expect(
        userOfflineSongs.value.single['audioPath'],
        FilePaths.getAudioPath('aaaaaaaaaaa'),
      );
      // Removing it from Léa keeps the file: the first profile still has it.
      expect(await BreezeProfils.keptByAnotherProfile('aaaaaaaaaaa'), isTrue);
      await removeSongFromOffline('aaaaaaaaaaa');
      expect(File(FilePaths.getAudioPath('aaaaaaaaaaa')).existsSync(), isTrue);
    },
  );

  test('deleting a profile frees only the files nobody else keeps', () async {
    await BreezeProfils.start();
    await download('aaaaaaaaaaa');
    final lea = (await BreezeProfils.add(name: 'Léa'))!;
    await BreezeProfils.engine.switchTo(lea.id);
    await download('aaaaaaaaaaa');
    await download('ccccccccccc');
    await BreezeProfils.engine.switchTo('main');
    BreezeProfils.registry.value = await BreezeProfils.engine.load();

    expect(await BreezeProfils.delete(lea.id), isTrue);
    expect(File(FilePaths.getAudioPath('aaaaaaaaaaa')).existsSync(), isTrue);
    expect(File(FilePaths.getAudioPath('ccccccccccc')).existsSync(), isFalse);
  });

  testWidgets('a switch stops playback, swaps the boxes and reloads the '
      'lists the pages show', (tester) async {
    final calls = <String>[];
    BreezeProfils.stopPlayback = () async => calls.add('stop');
    BreezeProfils.reloadApp = (_) async => calls.add('reload');
    addTearDown(() {
      BreezeProfils.stopPlayback = () async {};
      OndeaGuestMode.active.value = false;
    });
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    await tester.runAsync(() async {
      await BreezeProfils.start();
      await Hive.box('user').put('likedSongs', [
        {'ytid': 'aaaaaaaaaaa'},
      ]);
      await download('aaaaaaaaaaa');
      userOfflineSongs.value = List.of(
        Hive.box('userNoBackup').get('offlineSongs') as List,
      );
      final lea = (await BreezeProfils.add(name: 'Léa'))!;

      // Guest mode on: refused, nothing moves.
      OndeaGuestMode.active.value = true;
      expect(
        await BreezeProfils.switchTo(context, lea.id),
        ProfilSwitchBlock.guest,
      );
      expect(calls, isEmpty);
      OndeaGuestMode.active.value = false;

      expect(await BreezeProfils.switchTo(context, lea.id), isNull);
      expect(calls, ['stop', 'reload']);
      expect(BreezeProfils.current?.name, 'Léa');
      expect(BreezeProfils.switching.value, isFalse);
      expect(Hive.box('user').get('likedSongs'), isNull);
      expect(userOfflineSongs.value, isEmpty);

      await BreezeProfils.switchTo(context, 'main');
      expect(BreezeProfils.current?.id, 'main');
      expect(
        (Hive.box('user').get('likedSongs') as List).single['ytid'],
        'aaaaaaaaaaa',
      );
      expect(userOfflineSongs.value.single['ytid'], 'aaaaaaaaaaa');
    });
  });
}
