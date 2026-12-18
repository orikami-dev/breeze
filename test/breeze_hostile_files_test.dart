// Breeze 3.0.3 (security): files that come from outside (a playlist to
// import, a `.lrc` next to a song) are measured before they are read.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';

void main() {
  group('a playlist file', () {
    test('of an ordinary size is read', () {
      final playlist = parsePlaylistFile(
        Uint8List.fromList(utf8.encode('Title,Artist\nPaper Moons,Nova\n')),
        fileName: 'mix.csv',
      );
      expect(playlist.name, 'mix');
      expect(playlist.tracks.single.title, 'Paper Moons');
    });

    test('larger than the limit is refused, not read', () {
      final huge = Uint8List(playlistFileMaxBytes + 1);
      expect(
        () => parsePlaylistFile(huge, fileName: 'huge.csv'),
        throwsA(
          isA<PlaylistImportException>().having(
            (e) => e.error,
            'error',
            ImportError.badFile,
          ),
        ),
      );
    });
  });

  group('a .lrc file next to a song', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('breeze-lrc'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('is read', () async {
      File('${dir.path}/song.lrc')
          .writeAsStringSync('[00:01.00]First line\n[00:05.00]Second line\n');
      final lyrics = await ondeaSidecarLyrics('${dir.path}/song.mp3');
      expect(lyrics, isNotNull);
      expect(lyrics!.lines.map((l) => l.text), ['First line', 'Second line']);
    });

    test('is not read when it is huge', () async {
      final file = File('${dir.path}/song.lrc');
      final sink = file.openSync(mode: FileMode.write);
      final line = utf8.encode('[00:01.00]${'x' * 1000}\n');
      for (var i = 0; i <= ondeaLrcFileMaxBytes ~/ line.length; i++) {
        sink.writeFromSync(line);
      }
      sink.closeSync();
      expect(file.lengthSync(), greaterThan(ondeaLrcFileMaxBytes));
      expect(await ondeaSidecarLyrics('${dir.path}/song.mp3'), isNull);
    });

    test('missing gives nothing', () async {
      expect(await ondeaSidecarLyrics('${dir.path}/song.mp3'), isNull);
    });
  });
}
