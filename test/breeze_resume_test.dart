import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/l10n/reprise_strings.dart';
import 'package:musify/ongaku/reprise/resume_controller.dart';
import 'package:musify/ongaku/reprise/resume_session.dart';
import 'package:musify/ongaku/reprise/resume_settings.dart';
import 'package:musify/ongaku/reprise/resume_store.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/settings_manager.dart';

Map<String, dynamic> _song(String id, {String? entry, int duration = 200}) => {
  'id': id,
  'ytid': id,
  'title': 'Title $id',
  'artist': 'Artist',
  'duration': duration,
  'queueEntryId': entry ?? 'queue-$id',
};

void main() {
  group('session records', () {
    test('a queue, its current song and the position come back', () {
      final queue = [_song('a'), _song('b'), _song('c')];
      final snapshot = ResumeSnapshot.capture(queue, const [], 1)!;
      final spot = ResumeSnapshot.spot(
        queue[1],
        1,
        const Duration(seconds: 42),
      );
      final session = ResumeSession.fromRecords(snapshot.queueRecord, spot)!;
      expect(session.songs.map((s) => s['ytid']), ['a', 'b', 'c']);
      expect(session.index, 1);
      expect(session.position, const Duration(seconds: 42));
      expect(session.original, isEmpty);
      expect(session.entryId, 'queue-b');
    });

    test('local files, downloads and other sources keep their fields', () {
      final queue = [
        {
          ..._song('local_1'),
          'isLocal': true,
          'audioPath': '/storage/emulated/0/Music/a.mp3',
          'artworkPath': '/data/art.jpg',
        },
        {..._song('src:jellyfin:42'), 'source': 'jellyfin'},
        {..._song('dQw4w9WgXcQ'), 'audioPath': '/data/tracks/x.m4a'},
      ];
      final snapshot = ResumeSnapshot.capture(queue, const [], 1)!;
      final spot = ResumeSnapshot.spot(queue[1], 1, Duration.zero);
      final session = ResumeSession.fromRecords(snapshot.queueRecord, spot)!;
      expect(session.songs[0]['audioPath'], '/storage/emulated/0/Music/a.mp3');
      expect(session.songs[0]['isLocal'], true);
      expect(session.current['ytid'], 'src:jellyfin:42');
      expect(session.current['source'], 'jellyfin');
      expect(session.songs[2]['audioPath'], '/data/tracks/x.m4a');
    });

    test('the order before shuffle is kept with the queue', () {
      final original = [_song('a'), _song('b'), _song('c')];
      final shuffled = [original[2], original[0], original[1]];
      final snapshot = ResumeSnapshot.capture(shuffled, original, 0)!;
      final spot = ResumeSnapshot.spot(shuffled[0], 0, Duration.zero);
      final session = ResumeSession.fromRecords(snapshot.queueRecord, spot)!;
      expect(session.original.map((s) => s['ytid']), ['a', 'b', 'c']);
      expect(session.current['ytid'], 'c');
    });

    test('a long queue keeps a window around the current song', () {
      final queue = [for (var i = 0; i < 1000; i++) _song('s$i')];
      final snapshot = ResumeSnapshot.capture(queue, const [], 200)!;
      expect(snapshot.offset, 150);
      expect(snapshot.length, resumeMaxSongs);
      expect(snapshot.covers(200), isTrue);
      expect(snapshot.covers(100), isFalse);
      expect(snapshot.covers(449), isTrue);
      expect(snapshot.covers(450), isFalse);
      // At the end of the queue the window ends with it.
      expect(ResumeSnapshot.capture(queue, const [], 990)!.offset, 700);
      final spot = ResumeSnapshot.spot(queue[200], 200, Duration.zero);
      final session = ResumeSession.fromRecords(snapshot.queueRecord, spot)!;
      expect(session.songs, hasLength(resumeMaxSongs));
      expect(session.index, 50);
      expect(session.current['ytid'], 's200');
    });

    test('the index, then the song, are used without an entry id', () {
      final queue = [_song('a'), _song('b'), _song('a', entry: 'second-a')];
      final snapshot = ResumeSnapshot.capture(queue, const [], 2)!;
      final byIndex = ResumeSession.fromRecords(snapshot.queueRecord, {
        'v': resumeFormat,
        'ytid': 'a',
        'index': 2,
        'ms': 1000,
      })!;
      expect(byIndex.index, 2);
      final bySong = ResumeSession.fromRecords(snapshot.queueRecord, {
        'v': resumeFormat,
        'ytid': 'b',
        'entry': 'gone',
        'index': 99,
        'ms': 0,
      })!;
      expect(bySong.index, 1);
    });

    test('odd values are dropped, long texts cut', () {
      final song = cleanSong({
        'ytid': 'a',
        'title': 'x' * 5000,
        'when': DateTime(2026),
        'callback': () {},
        'duration': const Duration(seconds: 90),
        'tags': [
          'rock',
          3,
          DateTime(2026),
          {'deep': true},
        ],
        42: 'not a text key',
      })!;
      expect((song['title'] as String).length, 2000);
      expect(song.containsKey('when'), isFalse);
      expect(song.containsKey('callback'), isFalse);
      expect(song['duration'], 90);
      expect(song['tags'], [
        'rock',
        3,
        {'deep': true},
      ]);
      expect(song.length, 4);
      expect(cleanSong({'title': 'no id'}), isNull);
      expect(cleanSong({'ytid': '   '}), isNull);
    });

    test('broken or foreign records give no session', () {
      final queue = [_song('a'), _song('b')];
      final record = ResumeSnapshot.capture(queue, const [], 0)!.queueRecord;
      final spot = ResumeSnapshot.spot(queue[0], 0, Duration.zero)!;
      expect(ResumeSession.fromRecords(null, spot), isNull);
      expect(ResumeSession.fromRecords(record, null), isNull);
      expect(ResumeSession.fromRecords('text', spot), isNull);
      expect(ResumeSession.fromRecords({...record, 'v': 99}, spot), isNull);
      expect(
        ResumeSession.fromRecords({...record, 'songs': 'x'}, spot),
        isNull,
      );
      expect(
        ResumeSession.fromRecords({
          ...record,
          'songs': [1, 'two', null],
        }, spot),
        isNull,
      );
      expect(ResumeSession.fromRecords(record, {...spot, 'ytid': 7}), isNull);
      expect(
        ResumeSession.fromRecords(record, {
          ...spot,
          'ytid': 'missing',
          'entry': 'missing',
        }),
        isNull,
      );
    });

    test('positions are checked', () {
      final queue = [_song('a')];
      final record = ResumeSnapshot.capture(queue, const [], 0)!.queueRecord;
      Duration at(Object? ms) => ResumeSession.fromRecords(record, {
        'v': resumeFormat,
        'ytid': 'a',
        'ms': ms,
      })!.position;
      expect(at(-5000), Duration.zero);
      expect(at('12'), Duration.zero);
      expect(at(12500.4), const Duration(milliseconds: 12500));
      // Near the end: from the start.
      expect(at(198500), Duration.zero);
      final long = ResumeSnapshot.capture(
        [_song('b', duration: 0)],
        const [],
        0,
      )!.queueRecord;
      final huge = ResumeSession.fromRecords(long, {
        'v': resumeFormat,
        'ytid': 'b',
        'ms': 999999999999,
      })!;
      expect(huge.position, const Duration(hours: 24));
    });

    test('a live stream is never put back', () {
      final queue = [
        {..._song('radio'), 'isLive': true},
      ];
      final record = ResumeSnapshot.capture(queue, const [], 0)!.queueRecord;
      final spot = ResumeSnapshot.spot(queue[0], 0, Duration.zero);
      expect(ResumeSession.fromRecords(record, spot), isNull);
    });

    test('an empty queue or a bad index gives nothing to save', () {
      expect(ResumeSnapshot.capture(const [], const [], 0), isNull);
      expect(ResumeSnapshot.capture([_song('a')], const [], 3), isNull);
      expect(ResumeSnapshot.capture([_song('a')], const [], -1), isNull);
      expect(
        ResumeSnapshot.capture(
          [
            {'title': 'no id'},
          ],
          const [],
          0,
        ),
        isNull,
      );
    });
  });

  group('resume controller', () {
    late _FakeHost host;
    late _MemoryStore store;
    late ValueNotifier<bool> enabled;
    ResumeController? controller;

    setUp(() {
      host = _FakeHost();
      store = _MemoryStore();
      enabled = ValueNotifier(true);
    });

    tearDown(() {
      controller?.dispose();
      controller = null;
      host.close();
    });

    ResumeController make() => controller = ResumeController(
      host,
      store,
      enabled: enabled,
      debounce: const Duration(milliseconds: 10),
    );

    void storeSession(List<Map<String, dynamic>> queue, int index, int ms) {
      store
        ..queue = ResumeSnapshot.capture(queue, const [], index)!.queueRecord
        ..spot = ResumeSnapshot.spot(
          queue[index],
          index,
          Duration(milliseconds: ms),
        );
    }

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 40));

    test('the playing session is saved, the position as it moves', () async {
      await make().start();
      host
        ..setQueue([_song('a'), _song('b'), _song('c')], 1)
        ..holds = true
        ..isPlaying = true;
      await settle();
      expect(store.queueWrites, 1);
      expect(store.queue!['songs'] as List, hasLength(3));
      expect(store.spot!['entry'], 'queue-b');

      // One position every 250 ms for 30 s: a few writes, not 120.
      final before = store.spotWrites;
      for (var ms = 0; ms <= 30000; ms += 250) {
        host.moveTo(Duration(milliseconds: ms));
        await Future<void>.delayed(Duration.zero);
      }
      await settle();
      final writes = store.spotWrites - before;
      expect(writes, inInclusiveRange(2, 4));

      host
        ..moveTo(const Duration(seconds: 33))
        ..pause();
      await settle();
      expect(store.spot!['ms'], 33000);
      expect(store.queueWrites, 1);

      final session = ResumeSession.fromRecords(store.queue, store.spot)!;
      expect(session.current['ytid'], 'b');
      expect(session.position, const Duration(seconds: 33));
    });

    // Breeze 2.5 « Mode invité ».
    test('a guest\'s queue never becomes the resume point', () async {
      await make().start();
      host
        ..setQueue([_song('a'), _song('b')], 0)
        ..holds = true;
      await settle();
      final queueWrites = store.queueWrites;
      final spotWrites = store.spotWrites;
      OndeaGuestMode.active.value = true;
      addTearDown(() => OndeaGuestMode.active.value = false);
      host
        ..setQueue([_song('x'), _song('y'), _song('z')], 2)
        ..moveTo(const Duration(seconds: 40))
        ..pause();
      await settle();
      await controller!.flush();
      expect(store.queueWrites, queueWrites);
      expect(store.spotWrites, spotWrites);
      expect(
        ResumeSession.fromRecords(store.queue, store.spot)!.current['ytid'],
        'a',
      );
      OndeaGuestMode.active.value = false;
    });

    test('after the guest leaves, the point put back stays until the next '
        'song', () async {
      await make().start();
      host
        ..setQueue([_song('a'), _song('b')], 0)
        ..holds = true;
      await settle();
      OndeaGuestMode.active.value = true;
      addTearDown(() => OndeaGuestMode.active.value = false);
      host.setQueue([_song('x'), _song('y'), _song('z')], 1);
      await settle();
      OndeaGuestMode.active.value = false;
      // The guest's song goes on: nothing written over the owner's point.
      host
        ..moveTo(const Duration(seconds: 50))
        ..pause();
      await settle();
      await controller!.flush();
      expect(
        ResumeSession.fromRecords(store.queue, store.spot)!.current['ytid'],
        'a',
      );
      // The next song: the queue as it is now is kept, whole and coherent.
      host.select(2);
      await settle();
      final session = ResumeSession.fromRecords(store.queue, store.spot)!;
      expect(session.current['ytid'], 'z');
    });

    test('a song change writes the small record only', () async {
      await make().start();
      host
        ..setQueue([_song('a'), _song('b')], 0)
        ..holds = true;
      await settle();
      host.select(1);
      await settle();
      expect(store.queueWrites, 1);
      expect(store.spot!['ytid'], 'b');
      expect(store.spot!['ms'], 0);
    });

    test('a radio clears the session', () async {
      await make().start();
      host
        ..setQueue([_song('a')], 0)
        ..holds = true;
      await settle();
      expect(store.queue, isNotNull);
      host.showItem(
        const MediaItem(id: 'radio', title: 'FIP', extras: {'isLive': true}),
      );
      await settle();
      expect(store.queue, isNull);
      expect(store.spot, isNull);
      host
        ..moveTo(const Duration(seconds: 50))
        ..pause();
      await settle();
      expect(store.queue, isNull);
    });

    test('at start the session comes back paused, nothing loads', () async {
      storeSession([_song('a'), _song('b'), _song('c')], 2, 75000);
      await make().start();
      expect(host.queue.map((s) => s['ytid']), ['a', 'b', 'c']);
      expect(host.queueIndex, 2);
      expect(host.currentItem?.id, 'queue-c');
      expect(host.loads, isEmpty);
      expect(host.isPlaying, isFalse);
      expect(controller!.hasPendingSession, isTrue);
      await settle();
      // Nothing rewritten just for coming back.
      expect(store.queueWrites, 0);
      expect(store.spotWrites, 0);
    });

    test('with the app on screen the song loads paused at its place', () async {
      storeSession([_song('a')], 0, 75000);
      await make().start(loadNow: true);
      await settle();
      expect(host.loads, [const Duration(seconds: 75)]);
      expect(host.isPlaying, isFalse);
      expect(await controller!.beforePlay(), isFalse);
      expect(host.loads, hasLength(1));
    });

    test('play loads the song where it stopped, then plays it', () async {
      storeSession([_song('a'), _song('b')], 1, 64000);
      await make().start();
      expect(await controller!.beforePlay(), isFalse);
      expect(host.loads, [const Duration(seconds: 64)]);
      expect(host.played, isEmpty);
      // A second play is a normal play.
      expect(await controller!.beforePlay(), isFalse);
      expect(host.loads, hasLength(1));
    });

    test('a play arriving before the store is read waits for it', () async {
      storeSession([_song('a')], 0, 5000);
      store.delay = const Duration(milliseconds: 30);
      final started = make().start();
      final handled = controller!.beforePlay();
      expect(await handled, isFalse);
      await started;
      expect(host.loads, [const Duration(seconds: 5)]);
    });

    test('a song that cannot load plays the usual way, quietly', () async {
      storeSession([_song('a'), _song('b')], 1, 64000);
      host.loadWorks = false;
      await make().start(loadNow: true);
      await settle();
      expect(host.loads, hasLength(1));
      expect(host.played, isEmpty);
      expect(await controller!.beforePlay(), isTrue);
      expect(host.loads, hasLength(2));
      expect(host.played, [1]);
    });

    test('a load that throws does not break anything', () async {
      storeSession([_song('a')], 0, 1000);
      host.loadThrows = true;
      await make().start(loadNow: true);
      await settle();
      expect(await controller!.beforePlay(), isTrue);
      expect(host.played, [0]);
    });

    test('something already playing is kept', () async {
      storeSession([_song('a')], 0, 1000);
      host.setQueue([_song('z')], 0);
      await make().start();
      expect(host.queue.single['ytid'], 'z');
      expect(controller!.hasPendingSession, isFalse);
      expect(await controller!.beforePlay(), isFalse);
      expect(host.loads, isEmpty);
    });

    test('another song chosen first wins over the session', () async {
      storeSession([_song('a'), _song('b')], 0, 30000);
      await make().start();
      host.select(1);
      expect(controller!.hasPendingSession, isFalse);
      expect(await controller!.beforePlay(), isFalse);
      expect(host.loads, isEmpty);
      expect(controller!.isPendingSong(_song('b')), isFalse);
    });

    test('the "recent" song of the system is the pending one', () async {
      storeSession([_song('a'), _song('b')], 1, 30000);
      await make().start();
      expect(controller!.isPendingSong(_song('b')), isTrue);
      expect(controller!.isPendingSong(_song('a')), isFalse);
    });

    test('broken data in the store: no session, no crash', () async {
      store
        ..queue = {'v': 1, 'songs': 'oops'}
        ..spot = {'v': 1, 'ytid': 3};
      await make().start();
      expect(host.queue, isEmpty);
      expect(await controller!.beforePlay(), isFalse);
    });

    test('a store that fails to read: no session, no crash', () async {
      store.readFails = true;
      await make().start();
      expect(host.queue, isEmpty);
      expect(await controller!.beforePlay(), isFalse);
    });

    test('turned off: nothing comes back and nothing is kept', () async {
      storeSession([_song('a')], 0, 1000);
      enabled.value = false;
      await make().start();
      expect(host.queue, isEmpty);
      expect(store.queue, isNull);
      host
        ..setQueue([_song('b')], 0)
        ..holds = true;
      await settle();
      expect(store.queue, isNull);
      enabled.value = true;
      await settle();
      expect(store.spot!['ytid'], 'b');
      enabled.value = false;
      await settle();
      expect(store.queue, isNull);
    });

    test('the position of a session not loaded yet is kept', () async {
      storeSession([_song('a'), _song('b')], 0, 42000);
      await make().start();
      // The app leaves the screen before any play.
      await controller!.flush();
      final session = ResumeSession.fromRecords(store.queue, store.spot)!;
      expect(session.position, const Duration(seconds: 42));
    });

    test('an emptied queue forgets the session', () async {
      await make().start();
      host
        ..setQueue([_song('a')], 0)
        ..holds = true;
      await settle();
      expect(store.queue, isNotNull);
      host.setQueue([], -1);
      await settle();
      expect(store.queue, isNull);
    });
  });

  group('Hive store', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('breeze_resume');
      Hive.init(dir.path);
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('records read back from Hive give the same session', () async {
      final queue = [
        _song('a'),
        {
          ..._song('local_2'),
          'isLocal': true,
          'audioPath': '/x/y.flac',
          'tags': ['a', 'b'],
        },
      ];
      final store = HiveResumeStore(boxName: 'resume_test');
      await store.writeQueue(
        ResumeSnapshot.capture(queue, const [], 1)!.queueRecord,
      );
      await store.writeSpot(
        ResumeSnapshot.spot(queue[1], 1, const Duration(seconds: 9))!,
      );
      await Hive.close();

      final again = HiveResumeStore(boxName: 'resume_test');
      final (queueRecord, spotRecord) = await again.read();
      final session = ResumeSession.fromRecords(queueRecord, spotRecord)!;
      expect(session.current['audioPath'], '/x/y.flac');
      expect(session.current['tags'], ['a', 'b']);
      expect(session.position, const Duration(seconds: 9));
      await again.clear();
      final (q, s) = await again.read();
      expect(q, isNull);
      expect(s, isNull);
    });
  });

  group('play counts', () {
    late Directory dir;
    late DateTime now;
    late ListeningStatsService stats;
    final song = {'ytid': 'track', 'title': 'Track', 'duration': 300};

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('breeze_resume_stats');
      Hive.init(dir.path);
      await Hive.openBox('settings');
      await Hive.openBox('user');
      wrappedEnabled.value = true;
      now = DateTime(2026, 12, 8, 12);
      stats = ListeningStatsService(now: () => now);
    });

    tearDown(() async {
      await stats.flush();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    int plays() {
      final songs = stats.monthStats('2026-12')?['songs'] as Map?;
      final entry = songs?['track'] as Map?;
      return entry?['playCount'] as int? ?? 0;
    }

    int seconds() => stats.monthStats('2026-12')?['totalSeconds'] as int? ?? 0;

    void listen(int secs) {
      stats.handlePlayerStateForListeningStats(
        PlayerState(true, ProcessingState.ready),
        currentSong: song,
      );
      now = now.add(Duration(seconds: secs));
      stats.handlePlayerStateForListeningStats(
        PlayerState(false, ProcessingState.ready),
        currentSong: song,
      );
    }

    test('a song resumed past its counting point is not counted twice', () {
      // Loaded paused after a restart: nothing counts until it plays.
      stats.startListeningSession(song, isPlaying: false);
      now = now.add(const Duration(minutes: 5));
      stats.recordListeningSessionProgress(wasPlaying: false);
      expect(seconds(), 0);
      expect(plays(), 0);

      stats.ondeaMarkSessionCounted('track');
      listen(90);
      expect(seconds(), 90);
      expect(plays(), 0);
    });

    test('a resumed song that had not counted yet still counts', () {
      stats.startListeningSession(song, isPlaying: false);
      listen(60);
      expect(plays(), 1);
    });

    test('marking another song changes nothing', () {
      stats
        ..startListeningSession(song, isPlaying: false)
        ..ondeaMarkSessionCounted('other');
      listen(60);
      expect(plays(), 1);
    });
  });

  testWidgets('the settings row switches the resume off and on', (
    tester,
  ) async {
    addTearDown(() => ondeaResumeEnabled.value = true);
    ondeaResumeEnabled.value = true;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Builder(builder: ondeaResumeSettingsEntry)),
      ),
    );
    expect(find.text('Resume on open'), findsOneWidget);
    expect(
      find.text('Your last song comes back, paused, when you reopen.'),
      findsOneWidget,
    );
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(ondeaResumeEnabled.value, isFalse);
    await tester.tap(find.text('Resume on open'));
    await tester.pump();
    expect(ondeaResumeEnabled.value, isTrue);
  });

  test('strings are short, French says vous', () {
    final fr = RepriseStrings.forLanguage('fr');
    final en = RepriseStrings.forLanguage('en');
    expect(fr.title, 'Reprise à l’ouverture');
    expect(en.title, 'Resume on open');
    expect(RepriseStrings.forLanguage('de').title, en.title);
    expect(fr.terms, contains('reprise'));
    for (final text in [fr.title, fr.description]) {
      expect(text.split(' ').length, lessThan(10));
    }
  });
}

class _MemoryStore implements ResumeStore {
  Map<String, dynamic>? queue;
  Map<String, dynamic>? spot;
  int queueWrites = 0;
  int spotWrites = 0;
  Duration delay = Duration.zero;
  bool readFails = false;

  @override
  Future<(Object?, Object?)> read() async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (readFails) throw const FileSystemException('broken');
    return (queue, spot);
  }

  @override
  Future<void> writeQueue(Map<String, dynamic> record) async {
    queueWrites++;
    queue = record;
  }

  @override
  Future<void> writeSpot(Map<String, dynamic> record) async {
    spotWrites++;
    spot = record;
  }

  @override
  Future<void> clear() async {
    queue = null;
    spot = null;
  }
}

/// A player with Musify's queue rules, no audio.
class _FakeHost implements ResumeHost {
  final _queue = <Map>[];
  final _original = <Map>[];
  int _index = -1;
  final _items = StreamController<MediaItem?>.broadcast();
  final _queues = StreamController<List<Map>>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  MediaItem? _item;
  Duration _position = Duration.zero;
  bool isPlaying = false;
  bool holds = false;
  bool loadWorks = true;
  bool loadThrows = false;
  final loads = <Duration>[];
  final played = <int>[];

  void close() {
    _items.close();
    _queues.close();
    _playing.close();
    _positions.close();
  }

  MediaItem _itemFor(Map song) => MediaItem(
    id: song['queueEntryId'].toString(),
    title: song['title'].toString(),
    extras: {'ytid': song['ytid'], 'isLive': song['isLive'] ?? false},
  );

  void setQueue(List<Map> songs, int index) {
    _queue
      ..clear()
      ..addAll(songs);
    _queues.add(List.of(_queue));
    if (index >= 0) {
      select(index);
    } else {
      _index = -1;
    }
  }

  void select(int index) {
    _index = index;
    _position = Duration.zero;
    showItem(_itemFor(_queue[index]));
  }

  void showItem(MediaItem item) {
    _item = item;
    _items.add(item);
  }

  void moveTo(Duration position) {
    _position = position;
    _positions.add(position);
  }

  void pause() {
    isPlaying = false;
    _playing.add(false);
  }

  @override
  List<Map> get queue => _queue;

  @override
  List<Map> get originalQueue => _original;

  @override
  int get queueIndex => _index;

  @override
  MediaItem? get currentItem => _item;

  @override
  Stream<MediaItem?> get itemChanges => _items.stream;

  @override
  Stream<List<Map>> get queueChanges => _queues.stream;

  @override
  Stream<bool> get playingChanges => _playing.stream;

  @override
  Stream<Duration> get positionChanges => _positions.stream;

  @override
  Duration get position => _position;

  @override
  bool get playing => isPlaying;

  @override
  bool get holdsCurrentSong => holds;

  @override
  void restoreQueue(
    List<Map<String, dynamic>> songs,
    List<Map<String, dynamic>> original,
    int index,
  ) {
    _original
      ..clear()
      ..addAll(original);
    _queue
      ..clear()
      ..addAll(songs);
    _index = index;
    _item = _itemFor(songs[index]);
  }

  @override
  Future<bool> loadPaused(Duration position) async {
    loads.add(position);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (loadThrows) throw StateError('player gone');
    if (!loadWorks) return false;
    holds = true;
    _position = position;
    return true;
  }

  @override
  Future<void> playFromQueue(int index) async {
    played.add(index);
    holds = true;
    isPlaying = true;
  }
}
