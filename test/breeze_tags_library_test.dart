// Breeze 2.5: after « Modifier les infos » the song keeps its identity and
// every copy of it (favourites, playlists) shows the new tags.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/tags/tag_access.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';
import 'package:musify/ongaku/tags/tag_library_sync.dart';
import 'package:musify/ongaku/tags/tag_writer.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/playlists_manager.dart';

import 'breeze_tags_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_tags_lib');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    applicationDirPath = '${directory.path}/app';
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('withUpdatedSongs refreshes the tag keys only, null when nothing '
      'matches', () {
    final list = [
      {'ytid': 'local_a', 'title': 'Old', 'likedAt': 5},
      {'ytid': 'yt1', 'title': 'Other'},
      'not a song',
    ];
    final out = withUpdatedSongs(list, {
      'local_a': {'ytid': 'local_a', 'title': 'New', 'artist': 'A'},
    })!;
    expect(out[0], {
      'ytid': 'local_a',
      'title': 'New',
      'artist': 'A',
      'likedAt': 5,
    });
    expect(out[1], list[1]);
    expect(out[2], 'not a song');
    expect(
      withUpdatedSongs(list, {
        'zzz': {'title': 'x'},
      }),
      isNull,
    );
  });

  test('same id, same date added; favourites and playlists follow', () async {
    final folder = Directory('${directory.path}/Music')..createSync();
    final path = '${folder.path}/01 Titre.mp3';
    File(path).writeAsBytesSync(mp3Fixture(id3Major: 3, withBackCover: true));
    expect(await importLocalFolderPath(folder.path), 1);
    final before = localSongs.value.single;
    expect(before['title'], 'Ancien titre');
    expect(before['artist'], 'Ancien artiste');
    final id = before['ytid'].toString();
    expect(id, localSongIdForPath(path));

    userLikedSongsList.value = [
      {...before, 'likedAt': 42},
    ];
    userCustomPlaylists.value = [
      {
        'ytid': 'p1',
        'title': 'Ma liste',
        'list': [before],
      },
    ];

    final result = await runTagJobs(
      [
        TagJob(
          path: path,
          edit: TagEdit(title: 'Nouveau', artist: 'Moi', cover: tinyJpeg()),
          id: id,
        ),
      ],
      access: const PlainTagFileAccess(),
      workDir: '${directory.path}/work',
      useIsolate: false,
    );
    expect(result.written, [path]);
    await syncEditedLocalSongs(result.written);

    final after = localSongs.value.single;
    expect(after['ytid'], id);
    expect(after['dateAdded'], before['dateAdded']);
    expect(after['title'], 'Nouveau');
    expect(after['artist'], 'Moi');
    // A new cover is a new file: no list shows the old one from a cache.
    expect(after['artworkPath'], isNot(before['artworkPath']));
    expect(File(after['artworkPath'] as String).readAsBytesSync(), tinyJpeg());
    expect(File(before['artworkPath'] as String).existsSync(), isFalse);

    final liked = userLikedSongsList.value.single as Map;
    expect(liked['title'], 'Nouveau');
    expect(liked['likedAt'], 42);
    final playlist = userCustomPlaylists.value.single;
    expect((playlist['list'] as List).single['title'], 'Nouveau');
    expect(Hive.box('user').get('likedSongs').single['title'], 'Nouveau');
  });
}
