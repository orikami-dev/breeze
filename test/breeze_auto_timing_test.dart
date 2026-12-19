import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/android/auto_ids.dart';
import 'package:musify/ongaku/services/auto_timing.dart';
import 'package:musify/ongaku/services/ongaku_auto_browser.dart';
import 'package:musify/ongaku/services/ongaku_logs.dart';

/// Breeze 3.1: the time of the car's requests in the journal (« ça lag
/// parfois sans raison apparente »).
void main() {
  late List<String> lines;
  late int now;
  AutoTiming timing() => AutoTiming(log: lines.add, now: () => now);

  setUp(() {
    lines = [];
    now = 1000;
  });

  test('one line per request kind every 10 s, the rest folded', () {
    final t = timing();
    for (var i = 0; i < 20; i++) {
      t.record('children', 'page:liked', rows: 100, ms: 40 + i);
      now += 100;
    }
    expect(lines, ['Car timing: children page:liked rows=100 ms=40']);
    now += 10000;
    t.record('children', 'page:liked', rows: 100, ms: 30);
    expect(
      lines.last,
      'Car timing: children page:liked rows=100 ms=30 (+19 more, max 59 ms)',
    );
    // Another kind has its own line.
    t.record('children', 'home', rows: 8, ms: 12);
    expect(lines.last, 'Car timing: children home rows=8 ms=12');
  });

  test('a slow request is noted at once, six a minute at most', () {
    final t = timing()
      ..record('children', 'home', rows: 8, ms: 20)
      ..record('children', 'home', rows: 8, ms: 1500);
    expect(lines.last, 'Car timing: children home rows=8 ms=1500 slow');
    for (var i = 0; i < 10; i++) {
      t.record('play', 'song:liked', rows: 1, ms: 900 + i);
    }
    expect(lines.where((l) => l.endsWith('slow')), hasLength(6));
    now += 61000;
    t.record('play', 'song:liked', rows: 1, ms: 2000);
    expect(
      lines.last,
      'Car timing: play song:liked rows=1 ms=2000 slow (+5 more, max 909 ms)',
    );
  });

  test(
    'measure counts the rows, notes a failure and throws it again',
    () async {
      final t = timing();
      final rows = await t.measure('search', 'search', () async {
        now += 250;
        return [1, 2, 3];
      }, rows: (r) => r.length);
      expect(rows, [1, 2, 3]);
      expect(lines.last, 'Car timing: search search rows=3 ms=250');
      await expectLater(
        t.measure<void>('voice', 'voice', () async {
          now += 5;
          throw StateError('x');
        }),
        throwsStateError,
      );
      expect(lines.last, 'Car timing: voice voice ms=5 failed');
    },
  );

  test('a broken journal never breaks the car', () async {
    final t = AutoTiming(log: (_) => throw StateError('full'), now: () => now);
    expect(await t.measure('children', 'home', () async => 3), 3);
  });

  test('kinds: fixed words, never what is listened to', () {
    expect(autoRequestKind('ongaku_home'), 'home');
    expect(autoRequestKind(AudioService.browsableRootId), 'root');
    expect(autoRequestKind(AudioService.suggestedRootId), 'suggested');
    expect(autoRequestKind('ongaku_artist:Daft Punk'), 'artist');
    expect(autoRequestKind('ongaku_album:Discovery'), 'album');
    expect(autoRequestKind('playlist:youtube:PLabcdefghijkl'), 'playlist');
    expect(autoRequestKind('bz_pl:PLxyz'), 'net_playlist');
    expect(autoRequestKind('bz_srvl:home:al-1'), 'server_list');
    expect(autoRequestKind('bz_srv:home'), 'server');
    expect(autoRequestKind('bz_free'), 'free_music');
    expect(autoRequestKind('bz_free:jamendo'), 'free_music_list');
    expect(autoRequestKind('ongaku_radio:abc'), 'radio');
    expect(autoRequestKind('ongaku_page:2:ongaku_all'), 'page:songs');
    expect(
      autoRequestKind(autoSongId('ongaku_artist:Daft Punk', 'dQw4w9WgXcQ')),
      'song:artist',
    );
    expect(autoRequestKind(autoSongId('current_queue', 'q-12')), 'song:queue');
    expect(autoRequestKind('song:dQw4w9WgXcQ'), 'song_old');
    expect(autoRequestKind('something else'), 'other');
  });

  test('the report keeps the lines readable', () {
    final scrubber = OngakuScrubber(
      titles: ['Aoi Sora', 'Discovery'],
      artists: ['Daft Punk'],
      searches: ['daft'],
    );
    const sample = [
      'Car timing: children page:songs rows=100 ms=85 (+3 more, max 120 ms)',
      'Car timing: play song:server_list rows=1 ms=1430 slow',
      'Car timing: children free_music_list rows=12 ms=40',
      'Car timing: search search rows=0 ms=9 failed',
    ];
    for (final line in sample) {
      expect(scrubber.scrub(line), line);
    }
  });
}
