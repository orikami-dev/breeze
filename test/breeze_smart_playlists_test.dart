// Breeze 2.3 « Playlist intelligente »: the library pool (one entry per
// song, likes, downloads, plays, dates) and the rules (each field, ALL or
// ANY, limit, order, templates, JSON).

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/playlists/smart_rules.dart';

final _now = DateTime(2026, 12, 10, 12);

DateTime _daysAgo(int n) => _now.subtract(Duration(days: n));

Map<String, dynamic> _song(
  String id, {
  String title = 'Song',
  String artist = 'Artist',
  String album = '',
  int duration = 200,
}) => {
  'ytid': id,
  'title': title,
  'artist': artist,
  'album': album,
  'duration': duration,
};

LibrarySong _lib(
  String id, {
  String title = 'Song',
  String artist = 'Artist',
  String album = '',
  int duration = 200,
  bool liked = false,
  bool downloaded = false,
  DateTime? addedAt,
  int plays = 0,
  DateTime? lastPlayed,
}) => LibrarySong(
  song: _song(
    id,
    title: title,
    artist: artist,
    album: album,
    duration: duration,
  ),
  id: id,
  liked: liked,
  downloaded: downloaded,
  addedAt: addedAt,
  plays: plays,
  lastPlayed: lastPlayed,
);

List<String> _ids(List<LibrarySong> songs) => [for (final s in songs) s.id];

SmartPlaylist _playlist(
  List<SmartRule> rules, {
  bool all = true,
  int? limit,
  SmartOrder order = SmartOrder.title,
}) => SmartPlaylist(
  id: 'p1',
  name: 'Test',
  rules: rules,
  matchAll: all,
  limit: limit,
  order: order,
);

void main() {
  group('library pool', () {
    test('merges every list into one entry per song', () {
      final pool = buildLibraryPool(
        liked: [_song('a'), _song('b')],
        playlists: [
          [_song('b'), _song('c')],
          [_song('a')],
        ],
        downloaded: [
          {..._song('c'), 'dateAdded': _daysAgo(3).millisecondsSinceEpoch},
        ],
        phone: [
          {
            ..._song('local_x'),
            'dateAdded': _daysAgo(10).millisecondsSinceEpoch,
          },
        ],
        history: [
          {..._song('a'), 'listeningCount': 4, 'lastPlayed': _daysAgo(1)},
          {..._song('d'), 'playCount': 2, 'lastPlayed': _daysAgo(40)},
        ],
      );
      expect(_ids(pool), ['a', 'b', 'c', 'local_x', 'd']);
      final byId = {for (final s in pool) s.id: s};
      expect(byId['a']!.liked, isTrue);
      expect(byId['c']!.liked, isFalse);
      expect(byId['c']!.downloaded, isTrue);
      expect(byId['c']!.addedAt, _daysAgo(3));
      expect(byId['local_x']!.addedAt, _daysAgo(10));
      expect(byId['a']!.plays, 4);
      expect(byId['a']!.lastPlayed, _daysAgo(1));
      expect(byId['d']!.plays, 2);
      expect(byId['b']!.plays, 0);
      expect(byId['b']!.lastPlayed, isNull);
    });

    test('keeps the highest count and the latest play of each place', () {
      final pool = buildLibraryPool(
        liked: [_song('a')],
        history: [
          {..._song('a'), 'listeningCount': 2, 'lastPlayed': _daysAgo(5)},
          {..._song('a'), 'playCount': 7, 'lastPlayed': _daysAgo(9)},
        ],
        plays: {
          'a': (plays: 3, lastPlayed: _daysAgo(2)),
          'unknown': (plays: 99, lastPlayed: _now),
        },
      );
      expect(pool, hasLength(1));
      expect(pool.single.plays, 7);
      expect(pool.single.lastPlayed, _daysAgo(2));
    });

    test('a play date without a count counts once', () {
      final pool = buildLibraryPool(
        history: [
          {..._song('a'), 'lastPlayed': _daysAgo(5).toIso8601String()},
        ],
      );
      expect(pool.single.plays, 1);
      expect(pool.single.lastPlayed, _daysAgo(5));
    });

    test('the earliest known date is the date added', () {
      final pool = buildLibraryPool(
        liked: [_song('a')],
        downloaded: [
          {..._song('a'), 'dateAdded': _daysAgo(2).millisecondsSinceEpoch},
        ],
        seen: {'a': _daysAgo(20), 'ghost': _daysAgo(1)},
      );
      expect(pool.single.addedAt, _daysAgo(20));
    });

    test('leaves out podcasts, radios, broken entries', () {
      final pool = buildLibraryPool(
        liked: [
          _song('src:podcast:ep1'),
          {..._song('live'), 'isLive': true},
          {'ytid': '', 'title': 'x'},
          {'ytid': 'notitle', 'title': ' '},
          'not a map',
          null,
          _song('ok'),
        ],
      );
      expect(_ids(pool), ['ok']);
    });

    test('origin of each kind of id', () {
      expect(songOriginOf('dQw4w9WgXcQ'), SongOrigin.youtube);
      expect(songOriginOf('local_abc'), SongOrigin.phone);
      expect(songOriginOf('src:jellyfin:s1:42'), SongOrigin.server);
      expect(songOriginOf('src:subsonic:s1:42'), SongOrigin.server);
      expect(songOriginOf('src:audius:42'), SongOrigin.free);
      expect(songOriginOf('src:jamendo:42'), SongOrigin.free);
      expect(songOriginOf('src:other:42'), SongOrigin.other);
    });

    test('duration in seconds, unknown when missing', () {
      expect(_lib('a', duration: 125).seconds, 125);
      expect(const LibrarySong(song: {'duration': '90'}, id: 'a').seconds, 90);
      expect(const LibrarySong(song: {}, id: 'a').seconds, isNull);
      expect(const LibrarySong(song: {'duration': 0}, id: 'a').seconds, isNull);
    });
  });

  group('rules', () {
    bool matches(SmartRule rule, LibrarySong song) =>
        smartRuleMatches(rule, song, _now);

    test('liked and not liked', () {
      expect(
        matches(const SmartRule(SmartField.liked), _lib('a', liked: true)),
        isTrue,
      );
      expect(matches(const SmartRule(SmartField.liked), _lib('a')), isFalse);
      expect(
        matches(const SmartRule(SmartField.liked, flag: false), _lib('a')),
        isTrue,
      );
    });

    test('artist is: exact name or one of the credited artists', () {
      const rule = SmartRule(SmartField.artistIs, text: 'Beyonce');
      expect(matches(rule, _lib('a', artist: 'Beyoncé')), isTrue);
      expect(matches(rule, _lib('a', artist: 'Jay-Z & Beyoncé')), isTrue);
      expect(matches(rule, _lib('a', artist: 'Beyoncé feat. Shakira')), isTrue);
      expect(matches(rule, _lib('a', artist: 'Beyoncé Tribute Band')), isFalse);
      expect(
        matches(
          const SmartRule(SmartField.artistIs, text: 'Simon & Garfunkel'),
          _lib('a', artist: 'Simon & Garfunkel'),
        ),
        isTrue,
      );
    });

    test('contains ignores case and accents', () {
      expect(
        matches(
          const SmartRule(SmartField.artistContains, text: 'STROMAE'),
          _lib('a', artist: 'Stromaé'),
        ),
        isTrue,
      );
      expect(
        matches(
          const SmartRule(SmartField.titleContains, text: 'elle'),
          _lib('a', title: 'Ça ira mon cœur, Belle'),
        ),
        isTrue,
      );
      expect(
        matches(
          const SmartRule(SmartField.albumContains, text: 'racine'),
          _lib('a', album: 'Racine Carrée'),
        ),
        isTrue,
      );
      expect(
        matches(
          const SmartRule(SmartField.albumContains, text: 'x'),
          _lib('a'),
        ),
        isFalse,
      );
    });

    test('an empty text is not active and does not filter', () {
      const rule = SmartRule(SmartField.titleContains, text: '  ');
      expect(rule.isActive, isFalse);
      final out = evaluateSmartPlaylist(_playlist([rule]), [
        _lib('a'),
        _lib('b'),
      ], now: _now);
      expect(out, hasLength(2));
    });

    test('added in the last N days', () {
      const rule = SmartRule(SmartField.addedWithin, number: 30);
      expect(matches(rule, _lib('a', addedAt: _daysAgo(29))), isTrue);
      expect(matches(rule, _lib('a', addedAt: _daysAgo(30))), isFalse);
      expect(matches(rule, _lib('a')), isFalse);
    });

    test('played at least / at most', () {
      expect(
        matches(
          const SmartRule(SmartField.playsAtLeast, number: 3),
          _lib('a', plays: 3),
        ),
        isTrue,
      );
      expect(
        matches(
          const SmartRule(SmartField.playsAtLeast, number: 3),
          _lib('a', plays: 2),
        ),
        isFalse,
      );
      expect(
        matches(
          const SmartRule(SmartField.playsAtMost, number: 2),
          _lib('a', plays: 2),
        ),
        isTrue,
      );
      expect(
        matches(const SmartRule(SmartField.playsAtMost), _lib('a', plays: 1)),
        isFalse,
      );
    });

    test('not played for N days counts never played songs', () {
      const rule = SmartRule(SmartField.notPlayedFor, number: 90);
      expect(matches(rule, _lib('a', lastPlayed: _daysAgo(90))), isTrue);
      expect(matches(rule, _lib('a', lastPlayed: _daysAgo(89))), isFalse);
      expect(matches(rule, _lib('a')), isTrue);
    });

    test('never played', () {
      const rule = SmartRule(SmartField.neverPlayed);
      expect(matches(rule, _lib('a')), isTrue);
      expect(matches(rule, _lib('a', plays: 1)), isFalse);
      expect(matches(rule, _lib('a', lastPlayed: _daysAgo(400))), isFalse);
    });

    test('downloaded or not', () {
      expect(
        matches(
          const SmartRule(SmartField.downloaded),
          _lib('a', downloaded: true),
        ),
        isTrue,
      );
      expect(
        matches(const SmartRule(SmartField.downloaded, flag: false), _lib('a')),
        isTrue,
      );
    });

    test('source', () {
      expect(
        matches(
          const SmartRule(SmartField.source, origin: SongOrigin.phone),
          _lib('local_1'),
        ),
        isTrue,
      );
      expect(
        matches(const SmartRule(SmartField.source), _lib('src:audius:1')),
        isFalse,
      );
      expect(
        matches(
          const SmartRule(SmartField.source, origin: SongOrigin.free),
          _lib('src:audius:1'),
        ),
        isTrue,
      );
    });

    test('shorter / longer than, unknown length never matches', () {
      expect(
        matches(
          const SmartRule(SmartField.shorterThan, number: 3),
          _lib('a', duration: 179),
        ),
        isTrue,
      );
      expect(
        matches(
          const SmartRule(SmartField.shorterThan, number: 3),
          _lib('a', duration: 180),
        ),
        isFalse,
      );
      expect(
        matches(
          const SmartRule(SmartField.longerThan, number: 6),
          _lib('a', duration: 361),
        ),
        isTrue,
      );
      expect(
        matches(
          const SmartRule(SmartField.longerThan),
          const LibrarySong(song: {'title': 'x'}, id: 'a'),
        ),
        isFalse,
      );
    });
  });

  group('evaluation', () {
    final pool = [
      _lib('a', title: 'Delta', liked: true, plays: 5, addedAt: _daysAgo(1)),
      _lib('b', title: 'alpha', plays: 9, lastPlayed: _daysAgo(2)),
      _lib('c', title: 'Charlie', liked: true, lastPlayed: _daysAgo(200)),
      _lib('d', title: 'Bravo', downloaded: true, addedAt: _daysAgo(10)),
    ];

    test('ALL keeps songs matching every rule', () {
      final out = evaluateSmartPlaylist(
        _playlist(const [
          SmartRule(SmartField.liked),
          SmartRule(SmartField.notPlayedFor, number: 90),
        ]),
        pool,
        now: _now,
      );
      expect(_ids(out), ['c', 'a']);
    });

    test('ANY keeps songs matching one rule', () {
      final out = evaluateSmartPlaylist(
        _playlist(const [
          SmartRule(SmartField.downloaded),
          SmartRule(SmartField.playsAtLeast, number: 9),
        ], all: false),
        pool,
        now: _now,
      );
      expect(_ids(out), ['b', 'd']);
    });

    test('no rule: the whole library', () {
      expect(
        evaluateSmartPlaylist(_playlist(const []), pool, now: _now),
        hasLength(4),
      );
    });

    test('orders', () {
      List<String> order(SmartOrder o) => _ids(
        evaluateSmartPlaylist(_playlist(const [], order: o), pool, now: _now),
      );
      expect(order(SmartOrder.title), ['b', 'd', 'c', 'a']);
      expect(order(SmartOrder.recentlyAdded), ['a', 'd', 'b', 'c']);
      expect(order(SmartOrder.mostPlayed), ['b', 'a', 'c', 'd']);
      expect(order(SmartOrder.leastRecentlyPlayed), ['a', 'd', 'c', 'b']);
    });

    test('random order follows the random source and keeps every song', () {
      final one = evaluateSmartPlaylist(
        _playlist(const [], order: SmartOrder.random),
        pool,
        now: _now,
        random: Random(1),
      );
      final again = evaluateSmartPlaylist(
        _playlist(const [], order: SmartOrder.random),
        pool,
        now: _now,
        random: Random(1),
      );
      expect(_ids(one), _ids(again));
      expect(_ids(one).toSet(), {'a', 'b', 'c', 'd'});
      // Same day, same order without a given random source.
      final day1 = evaluateSmartPlaylist(
        _playlist(const [], order: SmartOrder.random),
        pool,
        now: _now,
      );
      final day1Later = evaluateSmartPlaylist(
        _playlist(const [], order: SmartOrder.random),
        pool,
        now: _now.add(const Duration(hours: 3)),
      );
      expect(_ids(day1), _ids(day1Later));
    });

    test('limit cuts after ordering', () {
      final out = evaluateSmartPlaylist(
        _playlist(const [], limit: 2, order: SmartOrder.mostPlayed),
        pool,
        now: _now,
      );
      expect(_ids(out), ['b', 'a']);
    });

    test('does not change the pool', () {
      final copy = [...pool];
      evaluateSmartPlaylist(
        _playlist(const [], order: SmartOrder.random),
        copy,
        now: _now,
      );
      expect(_ids(copy), ['a', 'b', 'c', 'd']);
    });
  });

  group('templates', () {
    final pool = [
      _lib('never', liked: true),
      _lib('often', plays: 12, lastPlayed: _daysAgo(1), liked: true),
      _lib('new', addedAt: _daysAgo(3), plays: 1, lastPlayed: _daysAgo(1)),
      _lib('old', liked: true, plays: 4, lastPlayed: _daysAgo(120)),
    ];
    List<String> run(SmartTemplate t) => _ids(
      evaluateSmartPlaylist(
        smartTemplate(t, id: 't', name: 'T'),
        pool,
        now: _now,
      ),
    );

    test('Jamais écoutés', () {
      expect(run(SmartTemplate.neverPlayed), ['never']);
    });
    test('Les plus écoutés', () {
      expect(run(SmartTemplate.mostPlayed), ['often', 'old']);
    });
    test('Ajouts récents', () {
      expect(run(SmartTemplate.recentlyAdded), ['new']);
    });
    test('Oubliés: liked, not played for 90 days', () {
      expect(run(SmartTemplate.forgotten), ['never', 'old']);
    });
  });

  group('JSON', () {
    test('round trip', () {
      const playlist = SmartPlaylist(
        id: 'abc_1',
        name: 'Mix',
        matchAll: false,
        rules: [
          SmartRule(SmartField.artistIs, text: 'Nami'),
          SmartRule(SmartField.liked, flag: false),
          SmartRule(SmartField.addedWithin, number: 7),
          SmartRule(SmartField.source, origin: SongOrigin.server),
          SmartRule(SmartField.neverPlayed),
        ],
        limit: 25,
        order: SmartOrder.random,
        createdAt: 42,
      );
      final back = SmartPlaylist.fromJson(playlist.toJson())!;
      expect(back.id, 'abc_1');
      expect(back.name, 'Mix');
      expect(back.matchAll, isFalse);
      expect(back.rules, playlist.rules);
      expect(back.limit, 25);
      expect(back.order, SmartOrder.random);
      expect(back.createdAt, 42);
    });

    test('refuses broken entries and drops unknown rules', () {
      expect(SmartPlaylist.fromJson(null), isNull);
      expect(SmartPlaylist.fromJson({'id': '../x', 'name': 'a'}), isNull);
      expect(SmartPlaylist.fromJson({'id': 'a', 'name': ' '}), isNull);
      final p = SmartPlaylist.fromJson({
        'id': 'a',
        'name': 'N',
        'rules': [
          {'f': 'liked'},
          {'f': 'mood', 'n': 3},
          'x',
          {'f': 'playsAtLeast', 'n': 1000000},
          {'f': 'titleContains', 't': 'y' * 500},
        ],
        'limit': -3,
        'order': 'nope',
      })!;
      expect(p.rules.map((r) => r.field), [
        SmartField.liked,
        SmartField.playsAtLeast,
        SmartField.titleContains,
      ]);
      expect(p.rules[1].number, smartMaxNumber);
      expect(p.rules[2].text.length, smartMaxText);
      expect(p.limit, isNull);
      expect(p.order, SmartOrder.recentlyAdded);
      expect(p.matchAll, isTrue);
    });

    test('a new rule has a sensible value', () {
      expect(SmartRule.initial(SmartField.notPlayedFor).number, 90);
      expect(SmartRule.initial(SmartField.addedWithin).number, 30);
      expect(SmartRule.initial(SmartField.liked).flag, isTrue);
    });
  });
}
