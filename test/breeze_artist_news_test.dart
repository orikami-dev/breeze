// Breeze 3.1: Home's one « Nouveautés de vos artistes » joins the followed
// artists' releases (« Sorties ») and those of the artists heard most
// (Home's feed). Made-up releases.

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/ongaku/home/artist_news.dart';

void main() {
  final now = DateTime(2026, 12, 19);

  SortieRelease sortie(String id, {int? year, bool opened = false}) =>
      SortieRelease(
        id: id,
        title: 'S $id',
        artist: 'Nami',
        artistId: 'UCnami',
        foundAt: now,
        year: year,
        type: 'Single',
        opened: opened,
      );

  Map<String, dynamic> feed(String id, String? year) => {
    'ytid': id,
    'title': 'F $id',
    'artist': 'Kai',
    'year': ?year,
    'source': 'youtube-album',
    'isAlbum': true,
  };

  test('one card per release, the followed artist one wins', () {
    final news = mergeArtistNews(
      [sortie('MPREb_a', year: 2026)],
      [feed('MPREb_a', '2026'), feed('MPREb_b', '2026')],
      now: now,
    );
    expect([for (final n in news) n.id], ['MPREb_a', 'MPREb_b']);
    expect(news.first.sortie, isNotNull);
    expect(news.first.isNew, isTrue);
    expect(news.last.isNew, isFalse);
    expect(news.last.albumMap['ytid'], 'MPREb_b');
  });

  test('newest first by year, followed artists first in a year', () {
    final news = mergeArtistNews(
      [
        sortie('MPREb_s25', year: 2025),
        sortie('MPREb_s26', year: 2026, opened: true),
        sortie('MPREb_sNone'),
      ],
      [feed('MPREb_f26', '2026'), feed('MPREb_f25', '2025'), feed('X', null)],
      now: now,
    );
    expect(
      [for (final n in news) n.id],
      ['MPREb_s26', 'MPREb_sNone', 'MPREb_f26', 'MPREb_s25', 'MPREb_f25', 'X'],
    );
  });

  test('empty, unusable and capped', () {
    expect(mergeArtistNews(const [], const [], now: now), isEmpty);
    expect(
      mergeArtistNews(const [], [
        {'ytid': '', 'title': 'x'},
        {'ytid': 'MPREb_a'},
      ], now: now),
      isEmpty,
    );
    final many = mergeArtistNews(
      [for (var i = 0; i < 20; i++) sortie('MPREb_$i', year: 2026)],
      [for (var i = 0; i < 20; i++) feed('MPREb_f$i', '2026')],
      now: now,
    );
    expect(many.length, artistNewsLimit);
  });

  test('subtitle: artist, type, year', () {
    final news = mergeArtistNews(
      [sortie('MPREb_a', year: 2026)],
      const [
        {'ytid': 'MPREb_b', 'title': 'B', 'artist': 'Kai', 'year': '2025'},
      ],
      now: now,
    );
    expect(news.first.subtitle, 'Nami · Single · 2026');
    expect(news.last.subtitle, 'Kai · 2025');
  });
}
