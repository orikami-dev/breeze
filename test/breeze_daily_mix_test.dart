import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/decouverte/daily_mix.dart';

Map<String, dynamic> _s(String id, {String? artist, String? title}) => {
  'ytid': id,
  'title': title ?? 'Title $id',
  'artist': artist ?? 'Artist $id',
  'duration': 200,
};

List<Map> _many(String prefix, int n, {int artists = 0}) => [
  for (var i = 0; i < n; i++)
    _s('$prefix$i', artist: artists > 0 ? 'Art$prefix${i % artists}' : null),
];

void main() {
  final day = DateTime(2026, 12, 10, 8);
  final fav = _many('f', 40, artists: 8);
  final old = _many('o', 40, artists: 8);
  final fresh = _many('d', 40, artists: 8);

  List<Map> mix(DateTime d, {Set<String> yesterday = const {}}) => pickDailyMix(
    day: d,
    favourites: fav,
    forgotten: old,
    discoveries: fresh,
    yesterday: yesterday,
  );

  List<String> ids(List<Map> songs) => [
    for (final s in songs) s['ytid'] as String,
  ];

  test('same day, same mix; another day, another mix', () {
    final morning = ids(mix(day));
    final evening = ids(mix(DateTime(2026, 12, 10, 22)));
    final tomorrow = ids(mix(DateTime(2026, 12, 11, 8)));
    expect(morning, evening);
    expect(morning, isNot(tomorrow));
    expect(morning, hasLength(dailyMixSize));
  });

  test('no duplicates, also across uploads of the same song', () {
    final songs = pickDailyMix(
      day: day,
      favourites: [
        _s('a', artist: 'Nami', title: 'Lumière'),
        _s('b', artist: 'Nami', title: 'Lumière (Official Video)'),
        _s('a', artist: 'Nami', title: 'Lumière'),
      ],
      forgotten: [
        _s('a', artist: 'Nami', title: 'Lumière'),
        _s('c'),
      ],
      discoveries: [_s('c'), _s('d')],
    );
    expect(ids(songs).toSet(), hasLength(songs.length));
    expect(
      songs.where((s) => s['ytid'] == 'a' || s['ytid'] == 'b'),
      hasLength(1),
    );
    expect(ids(songs).toSet(), containsAll(['c', 'd']));
  });

  test('proportions: 12 favourites, 8 forgotten, 10 discoveries', () {
    final songs = mix(day);
    int count(String prefix) =>
        songs.where((s) => (s['ytid'] as String).startsWith(prefix)).length;
    expect(count('f'), 12);
    expect(count('o'), 8);
    expect(count('d'), 10);
  });

  test('a short group is filled by the others', () {
    final songs = pickDailyMix(
      day: day,
      favourites: fav,
      forgotten: _many('o', 2),
      discoveries: const [],
    );
    expect(songs, hasLength(dailyMixSize));
    expect(
      songs.where((s) => (s['ytid'] as String).startsWith('o')),
      hasLength(2),
    );
  });

  test('small library: everything, once', () {
    final songs = pickDailyMix(
      day: day,
      favourites: _many('f', 3),
      forgotten: _many('o', 2),
      discoveries: const [],
    );
    expect(ids(songs).toSet(), {'f0', 'f1', 'f2', 'o0', 'o1'});
    expect(
      pickDailyMix(
        day: day,
        favourites: const [],
        forgotten: const [],
        discoveries: const [],
      ),
      isEmpty,
    );
  });

  test("yesterday's songs are avoided when there is enough else", () {
    final yesterday = ids(mix(day.subtract(const Duration(days: 1)))).toSet();
    final today = ids(mix(day, yesterday: yesterday));
    expect(today.where(yesterday.contains), isEmpty);
    // Only yesterday's songs: they come anyway.
    final few = pickDailyMix(
      day: day,
      favourites: _many('f', 4),
      forgotten: const [],
      discoveries: const [],
      yesterday: {'f0', 'f1', 'f2', 'f3'},
    );
    expect(few, hasLength(4));
  });

  test('excluded songs never come; best scores come more often', () {
    var topDays = 0;
    var lowDays = 0;
    for (var d = 0; d < 30; d++) {
      final songs = ids(
        pickDailyMix(
          day: day.add(Duration(days: d)),
          favourites: fav,
          forgotten: old,
          discoveries: fresh,
          excluded: (s) => s['ytid'] == 'f0' || s['ytid'] == 'd1',
          // f39 best, then f38... f0 last.
          score: (s) {
            final id = s['ytid'] as String;
            return id.startsWith('f') ? double.parse(id.substring(1)) : 0;
          },
        ),
      );
      expect(songs, isNot(contains('f0')));
      expect(songs, isNot(contains('d1')));
      if (songs.contains('f39')) topDays++;
      if (songs.contains('f10')) lowDays++;
    }
    expect(topDays, greaterThan(lowDays));
    expect(topDays, greaterThan(12));
  });

  test('one artist does not play twice in a row when avoidable', () {
    final songs = mix(day);
    for (var i = 1; i < songs.length; i++) {
      expect(songs[i]['artist'], isNot(songs[i - 1]['artist']));
    }
    final same = spreadDailyMix([
      _s('1', artist: 'A'),
      _s('2', artist: 'A'),
      _s('3', artist: 'B'),
    ]);
    expect(ids(same), ['1', '3', '2']);
    expect(
      spreadDailyMix([_s('1', artist: 'A'), _s('2', artist: 'A')]),
      hasLength(2),
    );
  });

  test('pools: favourites, forgotten liked songs, discoveries', () {
    final now = DateTime(2026, 12, 10);
    final pools = dailyMixPools(
      liked: [_s('l1'), _s('l2'), _s('t1'), _s('l3')],
      topSongs: [_s('t1'), _s('t2')],
      recent: [_s('l3'), _s('r1')],
      discoveries: [_s('x1'), _s('l1'), _s('r1'), _s('t2'), _s('x2'), _s('x1')],
      lastPlayed: (id) => switch (id) {
        'l1' => now.subtract(const Duration(days: 3)),
        'l2' => now.subtract(const Duration(days: 90)),
        _ => null,
      },
      now: now,
    );
    expect(ids(pools.favourites), ['t1', 't2', 'l1', 'l3']);
    expect(ids(pools.forgotten), ['l2']);
    expect(ids(pools.discoveries), ['x1', 'x2']);
  });

  test('quotas', () {
    final full = dailyMixQuotas(favourites: 50, forgotten: 50, discoveries: 50);
    expect(full, (favourites: 12, forgotten: 8, discoveries: 10));
    final noDisc = dailyMixQuotas(favourites: 50, forgotten: 3, discoveries: 0);
    expect(noDisc, (favourites: 27, forgotten: 3, discoveries: 0));
  });

  test('kept mix round trip', () {
    final kept = DailyMix(
      day: '2026-12-10',
      songs: [_s('a'), _s('b')],
      previous: {'z'},
    );
    final back = DailyMix.fromJson(
      kept.toJson(),
      (s) => s is Map ? Map<String, dynamic>.from(s) : null,
    )!;
    expect(back.day, '2026-12-10');
    expect(back.ids, {'a', 'b'});
    expect(back.previous, {'z'});
    expect(DailyMix.fromJson({'v': 1, 'day': 'bad'}, (_) => null), isNull);
    expect(dailyKey(DateTime(2026, 1, 5)), '2026-01-05');
    expect(dailySeed(DateTime(2026, 1, 5)), 20260105);
  });
}
