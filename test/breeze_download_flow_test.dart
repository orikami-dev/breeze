// Breeze 2.3 « téléchargements fluides »: many songs downloading at once
// (a playlist, the favourites, the travel mode, the whole library again)
// must not slow the app down. A batch of fake downloads (no network) checks:
// how many run at once, the order, cancel and resume, how many times the
// list of downloads is written, and how often pages and song rows rebuild.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/storage/download_flow.dart';
import 'package:musify/ongaku/storage/download_queue.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/widgets/song_bar.dart';

String _id(int i) => 'song${i.toString().padLeft(7, '0')}';

Map<String, dynamic> _song(int i) => {
  'ytid': _id(i),
  'title': 'Song $i',
  'artist': 'Artist ${i % 7}',
  'duration': 200,
};

class _CountingStore extends MemoryDownloadQueueStore {
  int songWrites = 0;

  @override
  Future<void> writeSongs(List<Map<String, dynamic>> value) {
    songWrites++;
    return super.writeSongs(value);
  }
}

/// A fake fetcher: counts downloads running at once and the start order.
class _Fetcher {
  _Fetcher({this.duration = const Duration(milliseconds: 4)});

  final Duration duration;
  int running = 0;
  int peak = 0;
  final started = <String>[];

  Future<bool> fetch(Map song) async {
    started.add(song['ytid'] as String);
    running++;
    if (running > peak) peak = running;
    await Future<void>.delayed(duration);
    running--;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_download_flow');
    Hive.init(directory.path);
    for (final box in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(box);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() => userOfflineSongs.value = []);

  group('how many at once', () {
    test('policy: 3, 2 while streaming, 1 on mobile data or data saver', () {
      int cap({bool m = false, bool d = false, bool s = false}) =>
          downloadConcurrency(metered: m, dataSaver: d, streamingNow: s);
      expect(cap(), 3);
      expect(cap(s: true), 2);
      expect(cap(m: true), 1);
      expect(cap(d: true, s: true), 1);
    });

    test('40 songs asked at once: never more than 3 run, all done, in '
        'order', () async {
      final slots = DownloadSlots(capacity: () => 3);
      final tracker = DownloadTracker(_CountingStore(), slots: slots);
      final fetcher = _Fetcher();
      // Before: Musify's playlist download ran 3 per playlist, and a
      // selection, the travel mode, smart downloads and the resume after a
      // restart each added theirs: 2 playlists + a selection = 8 at once.
      final results = await Future.wait([
        for (var i = 0; i < 40; i++)
          tracker.track(_song(i), () => fetcher.fetch(_song(i))),
      ]);
      expect(results, everyElement(isTrue));
      expect(fetcher.peak, 3);
      expect(slots.peak, 3);
      expect(fetcher.started, [for (var i = 0; i < 40; i++) _id(i)]);
      expect(slots.idle, isTrue);
      expect(tracker.pending.value, 0);
    });

    test('three playlists, 3 workers each (Musify): still 3 at once, '
        'turns taken in the order asked', () async {
      final slots = DownloadSlots(capacity: () => 3);
      final tracker = DownloadTracker(_CountingStore(), slots: slots);
      final fetcher = _Fetcher();
      Future<void> playlist(int from) async {
        final queue = [for (var i = from; i < from + 12; i++) _song(i)];
        Future<void> worker() async {
          while (queue.isNotEmpty) {
            final song = queue.removeAt(0);
            await tracker.track(song, () => fetcher.fetch(song));
          }
        }

        await Future.wait([worker(), worker(), worker()]);
      }

      await Future.wait([playlist(0), playlist(100), playlist(200)]);
      expect(fetcher.peak, 3);
      expect(fetcher.started, hasLength(36));
      // Fair: the first songs of every playlist start before the end of
      // the first playlist.
      expect(fetcher.started.take(9).map((id) => id[8]).toSet(), {
        '0',
        '1',
        '2',
      });
    });

    test('mobile data: one at a time; back on Wi-Fi the waiting songs '
        'start', () async {
      var capacity = 1;
      final slots = DownloadSlots(capacity: () => capacity);
      final tracker = DownloadTracker(_CountingStore(), slots: slots);
      final gates = [for (var i = 0; i < 6; i++) Completer<bool>()];
      final futures = [
        for (var i = 0; i < 6; i++)
          tracker.track(_song(i), () => gates[i].future),
      ];
      await pumpEventQueue();
      expect(slots.running, 1);
      expect(slots.waiting, 5);
      capacity = 3;
      slots.capacityChanged();
      expect(slots.running, 3);
      for (final gate in gates) {
        gate.complete(true);
      }
      await Future.wait(futures);
      expect(slots.peak, 3);
    });
  });

  group('cancel and resume', () {
    test('a cancelled playlist: songs still waiting do not start and leave '
        'the queue', () async {
      final store = _CountingStore();
      final slots = DownloadSlots(capacity: () => 1);
      final tracker = DownloadTracker(store, slots: slots);
      final first = Completer<bool>();
      var cancelled = false;
      final fetched = <String>[];
      final futures = [
        for (var i = 0; i < 5; i++)
          runCancellableDownload(
            () => cancelled,
            () => tracker.track(_song(i), () {
              fetched.add(_id(i));
              return i == 0 ? first.future : Future.value(true);
            }),
          ),
      ];
      await pumpEventQueue();
      expect(store.songs, hasLength(5)); // Kept for a restart meanwhile.
      cancelled = true;
      first.complete(true);
      final results = await Future.wait(futures);
      expect(fetched, [_id(0)]);
      expect(results, [true, false, false, false, false]);
      expect(store.songs, isEmpty);
      expect(tracker.pending.value, 0);
    });

    test('a song downloaded stays in the queue until the list of downloads '
        'is written: after a crash it is downloaded again', () async {
      final store = _CountingStore();
      final tracker = DownloadTracker(store, slots: DownloadSlots())
        ..holdDone = true;
      expect(await tracker.track(_song(1), () async => true), isTrue);
      expect(tracker.pending.value, 0); // Not shown as waiting.
      expect(store.songs.single['ytid'], _id(1)); // But kept.

      // The app is killed before the list is written: next launch.
      final next = DownloadTracker(store, slots: DownloadSlots());
      final again = <String>[];
      await next.resume(
        download: (song) => next.track(song, () async {
          again.add(song['ytid'] as String);
          return true;
        }),
        isDone: (_) => false,
      );
      expect(again, [_id(1)]);
      expect(store.songs, isEmpty);

      // Normal case: the list is written, the song leaves the queue.
      expect(await tracker.track(_song(2), () async => true), isTrue);
      await tracker.releaseDone();
      expect(store.songs, isEmpty);
    });

    test('a failed song is kept for the next launch, then dropped after '
        '3 tries', () async {
      final store = _CountingStore();
      final tracker = DownloadTracker(store, slots: DownloadSlots())
        ..holdDone = true;
      for (var i = 0; i < 3; i++) {
        expect(await tracker.track(_song(9), () async => false), isFalse);
        if (i < 2) expect(store.songs.single['attempts'], i + 1);
      }
      expect(store.songs, isEmpty);
    });
  });

  group('writes and rebuilds', () {
    test('a batch of 40 songs: the list of downloads is written a few times, '
        'not 80', () async {
      final box = Hive.box('userNoBackup');
      var hiveWrites = 0;
      final watch = box.watch(key: 'offlineSongs').listen((_) => hiveWrites++);
      final save = CoalescedSave(
        () => box.put('offlineSongs', userOfflineSongs.value),
        delay: const Duration(milliseconds: 40),
        maxDelay: const Duration(milliseconds: 150),
      );
      final store = _CountingStore();
      final slots = DownloadSlots(capacity: () => 3);
      final tracker = DownloadTracker(store, slots: slots)..holdDone = true;
      save.addAfterWriteListener(() => unawaited(tracker.releaseDone()));
      slots.addIdleListener(() => unawaited(save.flush()));
      var listNotifications = 0;
      void count() => listNotifications++;
      userOfflineSongs.addListener(count);
      final view = CoalescedValueListenable<List>(
        userOfflineSongs,
        interval: const Duration(milliseconds: 100),
      );

      // What Musify's download does once the file is written: the song
      // joins the list, then its SponsorBlock segments are stored.
      Future<bool> download(int i) async {
        await Future<void>.delayed(const Duration(milliseconds: 6));
        userOfflineSongs.value = [...userOfflineSongs.value, _song(i)];
        save.schedule();
        final index = userOfflineSongs.value.length - 1;
        expect(
          replaceListItemQuietly(userOfflineSongs, index, {
            ..._song(i),
            'sponsorSegments': <Map>[],
          }),
          isTrue,
        );
        save.schedule();
        return true;
      }

      await Future.wait([
        for (var i = 0; i < 40; i++) tracker.track(_song(i), () => download(i)),
      ]);
      await save.flush();
      await tracker.releaseDone();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await watch.cancel();
      userOfflineSongs.removeListener(count);

      // Before: 2 writes and 2 notifications per song (80 and 80).
      expect(listNotifications, 40);
      expect(save.writes, lessThanOrEqualTo(8));
      expect(hiveWrites, save.writes);
      expect(view.notifications, lessThan(10));
      final saved = box.get('offlineSongs') as List;
      expect(saved, hasLength(40));
      expect((saved.last as Map)['sponsorSegments'], isEmpty);
      expect(store.songs, isEmpty);
      // The queue store: one write when a song is asked, none when done
      // (the held songs leave with the list), plus one per release.
      expect(store.songWrites, lessThanOrEqualTo(40 + save.writes + 1));
      view.dispose();
    });

    test('nothing is lost when the app goes to the background', () async {
      var written = <String>[];
      final save = CoalescedSave(
        () async =>
            written = [for (final s in userOfflineSongs.value) s['ytid']],
        delay: const Duration(seconds: 30),
      );
      userOfflineSongs.value = [_song(1), _song(2)];
      save.schedule();
      expect(written, isEmpty);
      await save.flush(); // onPause / onDetach
      expect(written, [_id(1), _id(2)]);
      expect(save.dirty, isFalse);
    });

    testWidgets('a page listing downloads rebuilds twice for 40 songs, not '
        '40 times', (tester) async {
      var rawBuilds = 0;
      var viewBuilds = 0;
      final view = CoalescedValueListenable<List>(userOfflineSongs);
      addTearDown(view.dispose);
      await tester.pumpWidget(
        Column(
          children: [
            ValueListenableBuilder<List>(
              valueListenable: userOfflineSongs,
              builder: (_, _, _) {
                rawBuilds++;
                return const SizedBox();
              },
            ),
            ValueListenableBuilder<List>(
              valueListenable: view,
              builder: (_, songs, _) {
                viewBuilds++;
                return SizedBox(height: songs.length.toDouble());
              },
            ),
          ],
        ),
      );
      rawBuilds = 0;
      viewBuilds = 0;
      for (var i = 0; i < 40; i++) {
        userOfflineSongs.value = [...userOfflineSongs.value, _song(i)];
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(seconds: 2));
      expect(rawBuilds, 40);
      expect(viewBuilds, 2);
      // The last build saw the whole list.
      expect(view.value, hasLength(40));
    });

    testWidgets('song rows (Musify\'s SongBar): rows whose song is not '
        'downloading do not rebuild', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: [
                for (var i = 500; i < 508; i++) SongBar(_song(i), false),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (_, _) => rebuilds++;
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var i = 0; i < 40; i++) {
        userOfflineSongs.value = [...userOfflineSongs.value, _song(i)];
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(rebuilds, 0);
      // The row of a song that finishes shows it (a few small widgets).
      userOfflineSongs.value = [...userOfflineSongs.value, _song(503)];
      await tester.pump();
      expect(rebuilds, inInclusiveRange(1, 10));
    });
  });
}
