// Breeze 2.5: the batch rules of « Modifier les infos ».

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/tags/tag_batch.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';

void main() {
  group('Plusieurs valeurs', () {
    const a = TagSnapshot(artist: 'Air', album: 'Moon Safari', year: '1998');
    const b = TagSnapshot(artist: 'Air', album: 'Talkie Walkie', year: '1998');
    const c = TagSnapshot(artist: 'Air', year: '1998');

    test('a shared value shows, differing ones are null', () {
      expect(tagSharedValue([a, b], TagField.artist), 'Air');
      expect(tagSharedValue([a, b], TagField.year), '1998');
      expect(tagSharedValue([a, b], TagField.album), isNull);
      // A missing value differs from a present one.
      expect(tagSharedValue([a, c], TagField.album), isNull);
      // None has one: shown empty, not « Plusieurs valeurs ».
      expect(tagSharedValue([a, b], TagField.genre), '');
    });

    test('only the touched fields are written', () {
      final edit = tagBatchEdit({TagField.album: 'Best of'});
      expect(edit.album, 'Best of');
      expect(edit.artist, isNull);
      expect(edit.year, isNull);
      expect(edit.title, isNull);
      expect(tagBatchEdit({}).isEmpty, isTrue);
    });
  });

  test('numbering follows the order, with the total', () {
    expect(tagTrackNumbers(3), ['1/3', '2/3', '3/3']);
    expect(tagTrackNumbers(0), isEmpty);
  });

  group('title from the file name', () {
    FilenameTags? read(String path, FilenamePattern p) =>
        tagsFromFilename(path, p);

    test('« Artiste - Titre »', () {
      final t = read(
        '/m/Daft Punk - One More Time.mp3',
        FilenamePattern.artistTitle,
      )!;
      expect(t.artist, 'Daft Punk');
      expect(t.title, 'One More Time');
      // Only the first separator splits: the title keeps its own dash.
      final u = read(
        '/m/Air - Sexy Boy - Live.flac',
        FilenamePattern.artistTitle,
      )!;
      expect(u.title, 'Sexy Boy - Live');
      // A dash inside a word is not a separator.
      expect(read('/m/Jean-Jacques.mp3', FilenamePattern.artistTitle), isNull);
      // Underscores of a name without spaces.
      final v = read(
        '/m/Nina_Simone_-_Sinnerman.mp3',
        FilenamePattern.artistTitle,
      )!;
      expect(v.artist, 'Nina Simone');
      expect(v.title, 'Sinnerman');
      // En dash.
      expect(
        read('/m/Zaz – Je veux.mp3', FilenamePattern.artistTitle)!.artist,
        'Zaz',
      );
    });

    test('« NN Titre »', () {
      final t = read('/m/03 La Javanaise.mp3', FilenamePattern.numberTitle)!;
      expect(t.track, '3');
      expect(t.title, 'La Javanaise');
      expect(
        read('/m/07. Intro.mp3', FilenamePattern.numberTitle)!.title,
        'Intro',
      );
      expect(
        read('/m/12 - Outro.mp3', FilenamePattern.numberTitle)!.track,
        '12',
      );
      expect(read('/m/La Javanaise.mp3', FilenamePattern.numberTitle), isNull);
      expect(read('/m/00 Rien.mp3', FilenamePattern.numberTitle), isNull);
      expect(read('/m/42.mp3', FilenamePattern.numberTitle), isNull);
    });

    test('« NN - Artiste - Titre »', () {
      final t = read(
        '/m/01 - Serge Gainsbourg - La Javanaise.mp3',
        FilenamePattern.numberArtistTitle,
      )!;
      expect(t.track, '1');
      expect(t.artist, 'Serge Gainsbourg');
      expect(t.title, 'La Javanaise');
      expect(
        read('/m/01 - La Javanaise.mp3', FilenamePattern.numberArtistTitle),
        isNull,
      );
    });

    test('odd names never throw', () {
      for (final name in [
        '',
        '/',
        '.mp3',
        '/m/ - .mp3',
        '/m/-.mp3',
        '/m/  -  - .mp3',
        '/m/${'x' * 600}.mp3',
        '/m/\u0000.mp3',
        r'C:\Musique\01 Titre.mp3',
      ]) {
        for (final p in FilenamePattern.values) {
          expect(() => tagsFromFilename(name, p), returnsNormally);
        }
      }
      expect(
        tagsFromFilename(
          r'C:\Musique\01 Titre.mp3',
          FilenamePattern.numberTitle,
        )!.title,
        'Titre',
      );
    });
  });
}
