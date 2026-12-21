// Breeze 3.1.1: which search result is the song of an imported playlist
// (every import: Apple Music, Spotify, Deezer, SoundCloud, files). No
// network: the searches are played by the test.

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/import/track_match_rules.dart';
import 'package:musify/ongaku/import/track_matcher.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

MatchCandidate _c(String title, String artist, [int? seconds]) =>
    MatchCandidate(title: title, artist: artist, seconds: seconds);

var _ids = 0;

Video _video(String title, String author, {int seconds = 200}) => Video(
  VideoId('vid${(_ids++).toString().padLeft(8, '0')}'),
  title,
  author,
  ChannelId('UCaaaaaaaaaaaaaaaaaaaaaa'),
  null,
  null,
  null,
  '',
  Duration(seconds: seconds),
  const ThumbnailSet('vid00000000'),
  null,
  const Engagement(0, null, null),
  false,
);

void main() {
  group('names', () {
    test('a title without what services add around it', () {
      expect(importTitleCore('MIRRORS (feat. CyHi)'), 'MIRRORS');
      expect(importTitleCore('IN MY HEAD (ft. James Blake)'), 'IN MY HEAD');
      expect(
        importTitleCore('Playboi Carti x YE  ALIVE [OG BEAT].mp3'),
        'Playboi Carti x YE ALIVE',
      );
      expect(
        importTitleCore('Bohemian Rhapsody - Remastered 2011'),
        'Bohemian Rhapsody',
      );
      expect(importTitleCore('Stan feat. Dido'), 'Stan');
      // A dash that is part of the name stays.
      expect(importTitleCore('Anti-Hero'), 'Anti-Hero');
      expect(
        importTitleCore('Marvin Gaye - Trouble Man'),
        'Marvin Gaye - Trouble Man',
      );
      // Nothing but brackets: the title as it is.
      expect(importTitleCore('(Interlude)'), '(Interlude)');
    });

    test('the names credited', () {
      expect(importArtistNames('Ye, Kanye West, Tony Williams'), [
        'Ye',
        'Kanye West',
        'Tony Williams',
      ]);
      expect(importArtistNames('Kanye West & André Troutman'), [
        'Kanye West',
        'André Troutman',
      ]);
      expect(importArtistNames('Lil Nas X'), ['Lil Nas X']);
      expect(importPrimaryArtist('Ye, Kanye West'), 'Ye');
      expect(importPrimaryArtist(''), '');
    });
  });

  group('fit', () {
    test('titles', () {
      expect(importTitleFit('MIRRORS (feat. CyHi)', 'Mirrors'), 3);
      expect(importTitleFit('BIANCA / WEDDING CAKE', 'BIANCA'), 3);
      expect(
        importTitleFit('HOLY ART THOU/MISSION CONTROL', 'Mission Control'),
        3,
      );
      expect(
        importTitleFit('ALL THE LOVE (IAPW Version w Hass)', 'ALL THE LOVE'),
        3,
      );
      expect(
        importTitleFit('Alors on danse', 'Alors on danse - Radio Edit'),
        3,
      );
      expect(
        importTitleFit('Formidable', 'Formidable (ceci n\'est pas une leçon)'),
        3,
      );
      expect(importTitleFit('Hey Jude', 'Hey Jude Blues'), 2);
      // One word of three: as before, a last resort only.
      expect(importTitleFit('ALL THE LOVE', 'Love'), 1);
      expect(importTitleFit('KAMIKAZE', 'Heartless'), 0);
    });

    test('artists: one shared name is enough', () {
      expect(
        importArtistFits('Ye, Kanye West, Hass', 'Kanye West & André Troutman'),
        isTrue,
      );
      expect(importArtistFits('Ye, Kanye West', 'Kanye West'), isTrue);
      expect(importArtistFits('Stromae', 'Stromae & Pomme'), isTrue);
      expect(importArtistFits('Ye', 'Kanye West'), isFalse);
      expect(importArtistFits('Ye', 'Yeat'), isFalse);
      expect(
        importArtistFits('Ye', 'Kanye West', alsoKnown: ['Kanye West']),
        isTrue,
      );
      // Nothing to compare: not refused.
      expect(importArtistFits('', 'Anyone'), isTrue);
      expect(importArtistFits('Ye', '¥\$'), isTrue);
    });

    test('names a playlist keeps crediting together are one artist', () {
      final known = importKnownTogether([
        'Ye, Kanye West',
        'Ye, Kanye West, Hass',
        'Ye, Kanye West, Tony Williams',
        'Ye, Kanye West, Tony Williams',
        'ye',
        'datbb',
      ]);
      expect(importAlsoKnown('ye', known), {'Kanye West'});
      // Twice only: a guest.
      expect(importAlsoKnown('Tony Williams', known), isEmpty);
      expect(importAlsoKnown('datbb', known), isEmpty);
    });
  });

  group('picking', () {
    test('the song of the right artist with the closest title', () {
      final songs = [
        _c('Hallelujah', 'Leonard Cohen'),
        _c('Hallelujah Anyway', 'Kanye West'),
        _c('HALLELUJAH', 'Kanye West'),
      ];
      expect(pickImportSong('HALLELUJAH', 'Ye, Kanye West', songs), 2);
      expect(
        pickImportSong('HALLELUJAH', 'Ye, Kanye West', songs.take(2).toList()),
        1,
      );
      expect(
        pickImportSong('HALLELUJAH', 'Ye, Kanye West', songs.take(1).toList()),
        isNull,
      );
    });

    test('what is asked for a song YouTube Music does not list', () {
      expect(importVideoQueries('KAMIKAZE', 'Ye, Kanye West'), [
        'KAMIKAZE Ye',
        'KAMIKAZE Kanye West',
      ]);
      expect(importVideoQueries('WISH', 'ye', alsoKnown: ['Kanye West']), [
        'WISH ye',
        'WISH Kanye West',
      ]);
      // An uploader's name helps nobody: a long title is asked alone.
      expect(
        importVideoQueries(
          'Playboi Carti x YE x NBA YoungBoy  ALIVE [OG BEAT].mp3',
          'datbb',
        ),
        [
          'Playboi Carti x YE x NBA YoungBoy ALIVE datbb',
          'Playboi Carti x YE x NBA YoungBoy ALIVE',
        ],
      );
      expect(importVideoQueries('Papaoutai', 'Stromae'), ['Papaoutai Stromae']);
      expect(importVideoQueries('Papaoutai', ''), ['Papaoutai']);
    });

    test('a video seen on YouTube for a playlist of unreleased songs', () {
      const also = ['Kanye West'];
      // « Ye » is also a word: a hymn is not his song.
      expect(
        pickImportVideo('HALLELUJAH', 'Ye, Kanye West', [
          _c(
            'Praise Ye the Lord Hallelujah (NEW VERSION)',
            'Listener Kids',
            128,
          ),
          _c('Ye, Kanye West - HALLELUJAH (2026 Remaster)', 'A Rolodolo', 137),
        ]),
        1,
      );
      // Another song whose name starts the same.
      expect(
        pickImportVideo('JESUS (feat. Tony Williams)', 'Ye, Kanye West', [
          _c('Kanye West - Jesus Lord (Audio)', 'Kanye West', 539),
          _c('Kanye West - Jesus Walks (Version 2)', 'Kanye West', 247),
        ]),
        isNull,
      );
      expect(
        pickImportVideo('JESUS (feat. Tony Williams)', 'Ye, Kanye West', [
          _c(
            'Ye - JESUS (ref. The WRLDFMS Tony Williams) | NEW LEAK | IN A PERFECT WORLD',
            'YE LEAKS HUB',
            150,
          ),
        ]),
        0,
      );
      expect(
        pickImportVideo('BIANCA / WEDDING CAKE', 'Ye, Kanye West', [
          _c('Ye - BIANCA/WEEDING CAKE | New (CUCK)', 'Kane 095', 332),
        ]),
        0,
      );
      expect(
        pickImportVideo('WISH', 'ye', [
          _c('Ye - WISH | IN A PERFECT WORLD', 'YE LEAKS HUB', 144),
        ], alsoKnown: also),
        0,
      );
      expect(
        pickImportVideo('SHE LOVES YE N JESUS (feat. Tony Williams)', 'Ye', [
          _c(
            'Chase Matthew - She Loves Jesus (Official Music Video)',
            'Chase Matthew',
            241,
          ),
          _c('Ye - SHE LOVES YE N JESUS | NEW LEAK', 'YE LEAKS HUB', 104),
        ]),
        1,
      );
      // A long name tells enough when no result names the artist; a
      // result that does comes first.
      const alive = 'Playboi Carti x YE x NBA YoungBoy  ALIVE [OG BEAT].mp3';
      expect(
        pickImportVideo(alive, 'datbb', [
          _c(
            'Playboi Carti x YE x NBA YoungBoy – ALIVE [FULL VERSION]',
            'KOUNVIBZ',
            191,
          ),
        ]),
        0,
      );
      expect(
        pickImportVideo('HOLY ART THOU/MISSION CONTROL', 'Ye, Kanye West', [
          _c('MISSION CONTROL/Holy Art Thou (YEDIT)', 'Yeezus.loverrr', 152),
          _c(
            'Kanye West - MISSION CONTROL (Sub. al Español)',
            'Dustin Creepy',
            113,
          ),
        ]),
        1,
      );
      expect(
        pickImportVideo('KING OF SOUL', 'Ye, Kanye West', [
          _c('YE - KING (Official music video)', 'YE', 134),
          _c(
            '(FREE) Kanye West x Travis Scott Type Beat - The King of Soul',
            'Twen9',
            97,
          ),
        ]),
        isNull,
      );
    });

    test('a video: the song itself, by one of its artists', () {
      final videos = [
        _c('Kanye West KAMIKAZE REACTION', 'Some Fan', 600),
        _c('Kamikaze', 'Eminem - Topic', 216),
        _c('Kanye West - Kamikaze (Remix)', 'Dj', 200),
        _c('Kanye West - In A Perfect World (full album)', 'Leaks', 3600),
        _c('Kanye West #shorts kamikaze', 'Clips', 20),
        _c('Ye - KAMIKAZE (Unreleased)', 'Leaks', 190),
      ];
      expect(pickImportVideo('KAMIKAZE', 'Ye, Kanye West', videos), 5);
      expect(
        pickImportVideo('KAMIKAZE', 'Ye, Kanye West', videos.take(5).toList()),
        isNull,
      );
      // The channel names the artist.
      expect(pickImportVideo('WISH', 'ye', [_c('WISH', 'Ye', 150)]), 0);
      // A remix asked for is a remix found.
      expect(pickImportVideo('Kamikaze (Remix)', 'Kanye West', videos), 2);
    });
  });

  group('matchTracks', () {
    const playlist = [
      ImportedTrack(
        'SISTERS AND BROTHERS (feat. King Combs)',
        'Ye, Kanye West, King Combs',
      ),
      ImportedTrack(
        'ALL THE LOVE (IAPW Version w Hass)',
        'Ye, Kanye West, Hass',
      ),
      ImportedTrack('KAMIKAZE', 'Ye, Kanye West'),
      ImportedTrack('WISH', 'ye'),
      ImportedTrack('VIRGIL', 'Ye, Kanye West'),
      ImportedTrack('NITROUS', 'Ye, Kanye West'),
    ];

    test('songs first, then videos; what is nowhere is missing', () async {
      final songQueries = <String>[];
      final videoQueries = <String>[];
      var progress = (0, 0);
      final result = await matchTracks(
        playlist,
        batchPause: Duration.zero,
        onProgress: (done, total) => progress = (done, total),
        searchSongs: (query) async {
          songQueries.add(query);
          if (query.startsWith('SISTERS')) {
            return [_video('SISTERS AND BROTHERS', 'Kanye West')];
          }
          if (query.startsWith('ALL THE LOVE')) {
            return [
              _video('Love', 'Kanye West'),
              _video('ALL THE LOVE', 'Kanye West & André Troutman'),
            ];
          }
          if (query.startsWith('VIRGIL')) throw StateError('no network');
          return [_video('Heartless', 'Kanye West')];
        },
        searchVideos: (query) async {
          videoQueries.add(query);
          if (query.startsWith('KAMIKAZE')) {
            return [_video('Kanye West - KAMIKAZE (leak)', 'Leaks')];
          }
          if (query.startsWith('WISH')) {
            return [_video('Kanye West - WISH', 'Leaks')];
          }
          if (query.startsWith('VIRGIL')) throw StateError('no network');
          return [_video('Something else', 'Nobody')];
        },
      );
      expect(
        [for (final song in result.found) song['title']],
        ['SISTERS AND BROTHERS', 'ALL THE LOVE', 'KAMIKAZE', 'WISH'],
      );
      // A video keeps the playlist's credit.
      expect(result.found[2]['artist'], 'Ye, Kanye West');
      expect(result.found[3]['ytid'], isNotNull);
      expect(result.missing.map((t) => t.title), ['VIRGIL', 'NITROUS']);
      expect(result.rateLimited, isFalse);
      // Found at once: one search. The bare title is asked only when it
      // differs.
      expect(songQueries.where((q) => q.startsWith('SISTERS')), hasLength(1));
      expect(songQueries.where((q) => q.startsWith('KAMIKAZE')), hasLength(2));
      // Searched and not there: not asked again. A search that failed is
      // (twice per search, on each of the two passes).
      expect(videoQueries.where((q) => q.startsWith('NITROUS')), [
        'NITROUS Ye',
        'NITROUS Kanye West',
      ]);
      expect(videoQueries.where((q) => q.startsWith('VIRGIL')), hasLength(8));
      expect(progress, (7, 7));
    });

    test('stops when YouTube refuses the device', () async {
      final result = await matchTracks(
        playlist,
        batchPause: Duration.zero,
        onProgress: (_, _) {},
        searchSongs: (query) async =>
            throw RequestLimitExceededException('limited'),
        searchVideos: (query) async => const [],
      );
      expect(result.found, isEmpty);
      expect(result.missing, hasLength(playlist.length));
      expect(result.rateLimited, isTrue);
    });
  });
}
