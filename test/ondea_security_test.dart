import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/securite/safe_paths.dart';
import 'package:musify/services/io_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ondea_security_test');
    applicationDirPath = '${root.path}/app';
    Directory(applicationDirPath).createSync(recursive: true);
    Hive.init('${root.path}/hive');
    ondeaBackupDirectory = () async => Directory('${root.path}/support');
    for (final name in ['user', 'settings', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  test('a path is inside a folder only without "." or ".." on the way', () {
    expect(ondeaIsInside('/a/b/c.mp3', '/a/b'), isTrue);
    expect(ondeaIsInside('/a/b/c/d.mp3', '/a/b/'), isTrue);
    expect(ondeaIsInside('/a/b/../user.hive', '/a/b'), isFalse);
    expect(ondeaIsInside('/a/b/./c.mp3', '/a/b'), isFalse);
    expect(ondeaIsInside('/a/bc/d.mp3', '/a/b'), isFalse);
    expect(ondeaIsInside('/a/b', '/a/b'), isFalse);
    expect(ondeaIsInside('/a/b/', '/a/b'), isFalse);
    expect(ondeaIsInside('', '/a/b'), isFalse);
  });

  test('download paths keep a song id inside its folder', () {
    final tracks = '$applicationDirPath/${FilePaths.tracksDir}';
    final artworks = '$applicationDirPath/${FilePaths.artworksDir}';
    // Real ids are unchanged, so existing downloads keep their files.
    expect(FilePaths.getAudioPath('dQw4w9WgXcQ'), '$tracks/dQw4w9WgXcQ.m4a');
    expect(
      FilePaths.getArtworkPath('local_0123456789abcdef'),
      '$artworks/local_0123456789abcdef.jpg',
    );
    for (final id in ['../../user', r'..\..\user', '../x/../../y']) {
      expect(ondeaIsInside(FilePaths.getAudioPath(id), tracks), isTrue);
      expect(ondeaIsInside(FilePaths.getArtworkPath(id), artworks), isTrue);
    }
  });

  test('removing a local song only deletes the copies the app made', () async {
    final copies = Directory('$applicationDirPath/ongaku_local_music')
      ..createSync(recursive: true);
    final copy = File('${copies.path}/a.mp3')..writeAsStringSync('a');
    final library = File('$applicationDirPath/user.hive')
      ..writeAsStringSync('the library');
    final other = Directory('$applicationDirPath/ongaku_local_music_x')
      ..createSync();
    final otherFile = File('${other.path}/b.mp3')..writeAsStringSync('b');

    // Paths as an imported backup could hold them.
    await removeLocalSong({
      'ytid': 'local_1',
      'audioPath': '${copies.path}/../user.hive',
    });
    await removeLocalSong({'ytid': 'local_2', 'audioPath': otherFile.path});
    expect(library.existsSync(), isTrue);
    expect(otherFile.existsSync(), isTrue);

    await removeLocalSong({'ytid': 'local_3', 'audioPath': copy.path});
    expect(copy.existsSync(), isFalse);
  });

  test('an import leaves out values the app could not start with', () async {
    final user = Hive.box('user');
    final settings = Hive.box('settings');
    await user.putAll({
      'likedSongs': 'not a list',
      'playlists': [1, 2],
      'playlistFolders': ['not a folder'],
      'customPlaylists': [
        {'title': 'Mine', 'list': []},
      ],
    });
    await settings.putAll({
      'useProxy': 'yes',
      'repeatMode': 9,
      'themeIndex': 1,
      'ondeaDownloadRoot': '/storage/0000-0000/Android/data/x/files/Ondea',
    });
    final file = await createOndeaBackup();

    await user.clear();
    await user.put('likedSongs', [
      {'ytid': 'here', 'title': 'Here'},
    ]);
    await settings.clear();
    await settings.put('ondeaDownloadRoot', '/this/phone/Ondea');

    final backup = await readOndeaBackup(file);
    final backupUser = backup.contents['user']!;
    final backupSettings = backup.contents['settings']!;
    expect(backupUser.containsKey('likedSongs'), isFalse);
    expect(backupUser.containsKey('playlists'), isFalse);
    expect(backupUser.containsKey('playlistFolders'), isFalse);
    expect(backupUser['customPlaylists'], hasLength(1));
    expect(backupSettings.containsKey('useProxy'), isFalse);
    expect(backupSettings.containsKey('repeatMode'), isFalse);
    expect(backupSettings['themeIndex'], 1);

    await restoreOndeaBackup(backup, keepUndo: false);
    // What Musify's start-up code reads, with its types.
    expect(user.get('likedSongs', defaultValue: []), isA<List>());
    expect(
      () => List<String>.from(user.get('playlists', defaultValue: [])),
      returnsNormally,
    );
    expect(settings.get('useProxy', defaultValue: false), isA<bool>());
    expect(settings.get('repeatMode', defaultValue: 0), 0);
    expect(settings.get('themeIndex'), 1);
    expect(user.get('customPlaylists'), hasLength(1));
    // The downloads folder is this phone's, not the backup's.
    expect(settings.get('ondeaDownloadRoot'), '/this/phone/Ondea');
  });
}
