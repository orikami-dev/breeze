// Ongaku 1.3 kept its data in the documents folder; Ondéa reads it from
// <documents>/Musify. An update must bring the whole library along.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/storage/ongaku_data_move.dart';

void main() {
  late Directory documents;
  late String target;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('ondea_move');
    target = '${documents.path}/Musify';
  });

  tearDown(() async {
    await Hive.close();
    await documents.delete(recursive: true);
  });

  Future<void> writeBoxes(String dir, Map<String, Object> user) async {
    Hive.init(dir);
    final box = await Hive.openBox('user');
    await box.putAll(user);
    await (await Hive.openBox('settings')).put('accent', 7);
    await Hive.close();
  }

  test(
    'an update from Ongaku 1.3 finds its library, downloads and paths',
    () async {
      final old = documents.path;
      await writeBoxes(old, {
        'playlists': ['Road trip'],
        'offline': [
          {'ytid': 'a', 'audioPath': '$old/tracks/a.m4a'},
        ],
      });
      await Directory('$old/tracks').create();
      await File('$old/tracks/a.m4a').writeAsString('audio');
      await Directory('$old/ongaku_local_music').create();

      expect(await ondeaMoveOngakuData(old, target), isTrue);
      expect(File('$target/user.hive').existsSync(), isTrue);
      expect(File('$target/tracks/a.m4a').existsSync(), isTrue);
      expect(Directory('$target/ongaku_local_music').existsSync(), isTrue);
      expect(File('$old/user.hive').existsSync(), isFalse);

      Hive.init(target);
      await Hive.openBox('user');
      await Hive.openBox('settings');
      await ondeaFixMovedPaths(old, target);
      final user = Hive.box('user');
      expect(user.get('playlists'), ['Road trip']);
      expect(
        (user.get('offline') as List).single['audioPath'],
        '$target/tracks/a.m4a',
      );
      expect(Hive.box('settings').get('accent'), 7);
      await Hive.close();

      // Once only.
      expect(await ondeaMoveOngakuData(old, target), isFalse);
    },
  );

  test(
    'Breeze opened first: the old library wins, its own boxes are kept aside',
    () async {
      final old = documents.path;
      await writeBoxes(old, {
        'playlists': ['Old'],
      });
      await Directory(target).create();
      await writeBoxes(target, {
        'playlists': ['New'],
      });
      await Directory('$target/tracks').create();

      expect(await ondeaMoveOngakuData(old, target), isTrue);
      Hive.init(target);
      expect((await Hive.openBox('user')).get('playlists'), ['Old']);
      await Hive.close();
      Hive.init('$target/ondea-avant-reprise');
      expect((await Hive.openBox('user')).get('playlists'), ['New']);
    },
  );

  test('a new install moves nothing', () async {
    expect(await ondeaMoveOngakuData(documents.path, target), isFalse);
    expect(Directory(target).existsSync(), isTrue);
    expect(await ondeaMoveOngakuData(documents.path, target), isFalse);
  });
}
