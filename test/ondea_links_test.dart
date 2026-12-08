import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/navigation/ondea_links.dart';

void main() {
  group('player links', () {
    test('artist line splits on commas and feat., keeps duos', () {
      expect(ondeaArtistNames('Nami, Kazu feat. Sora'), [
        'Nami',
        'Kazu',
        'Sora',
      ]);
      expect(ondeaArtistNames('Simon & Garfunkel'), ['Simon & Garfunkel']);
      expect(ondeaArtistNames('A ft. B'), ['A', 'B']);
      expect(ondeaArtistNames('  '), isEmpty);
    });

    test('live radio and local files have no links', () {
      const song = MediaItem(id: '1', title: 'T', artist: 'A');
      expect(
        ondeaCanOpenLinks(song.copyWith(extras: {'isLive': true})),
        isFalse,
      );
      expect(
        ondeaCanOpenLinks(song.copyWith(extras: {'isLocal': true})),
        isFalse,
      );
    });

    test('the album is the first one that lists the song', () async {
      const song = MediaItem(
        id: '1',
        title: 'Paper Cranes',
        artist: 'Nami, Kazu',
        extras: {'ytid': 'aaaaaaaaaa1'},
      );
      final queries = <String>[];
      final album = await ondeaFindAlbum(
        song,
        search: (q) async {
          queries.add(q);
          return [
            {'ytid': 'OLAK-best-of', 'title': 'Best of'},
            {'ytid': 'OLAK-cranes', 'title': 'Cranes'},
          ];
        },
        songsOf: (id) async => id == 'OLAK-cranes'
            ? [
                {'ytid': 'zzzzzzzzzzz', 'title': 'Intro'},
                {'ytid': 'other', 'title': 'Paper cranes'},
              ]
            : [
                {'ytid': 'zzzzzzzzzzz', 'title': 'Intro'},
              ],
      );
      expect(queries.single, 'Paper Cranes Nami');
      expect(album?['ytid'], 'OLAK-cranes');
    });

    test('no album when none lists the song', () async {
      const song = MediaItem(id: '1', title: 'X', artist: 'Y');
      final album = await ondeaFindAlbum(
        song,
        search: (_) async => [
          {'ytid': 'OLAK-1'},
        ],
        songsOf: (_) async => [],
      );
      expect(album, isNull);
    });
  });
}
