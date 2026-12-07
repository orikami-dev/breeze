import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/storage/download_queue.dart';
import 'package:musify/ongaku/storage/listen_cache.dart';
import 'package:musify/ongaku/storage/storage_breakdown.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:ondea_storage/ondea_storage.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('ondea_storage'));
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  File write(String path, int bytes) {
    return File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(bytes, 7));
  }

  group('breakdown', () {
    test('measures each category once, nested directories apart', () async {
      // Temporary directory with the listening cache and the image cache
      // inside, counted for themselves, not as "other".
      write('tmp/listen/a.m4a', 3000);
      write('tmp/listen/b.webm', 2000);
      write('tmp/images/x.jpg', 700);
      write('tmp/leftover.bin', 50);
      write('docs/tracks/a.m4a', 10000);
      write('docs/artworks/a.jpg', 400);
      write('docs/cache.hive', 900);
      write('sd/tracks/c.m4a', 5000);
      final missing = '${root.path}/nowhere';

      final breakdown = await measureStorage(
        StorageLocations(
          directories: {
            StorageCategory.listenCache: ['${root.path}/tmp/listen'],
            StorageCategory.downloads: [
              '${root.path}/docs/tracks',
              '${root.path}/docs/artworks',
              '${root.path}/sd/tracks/',
              missing,
            ],
            StorageCategory.artwork: ['${root.path}/tmp/images'],
            StorageCategory.other: ['${root.path}/tmp'],
          },
          files: {
            StorageCategory.other: ['${root.path}/docs/cache.hive'],
          },
          extraBytes: {StorageCategory.lyrics: 300},
        ),
      );

      expect(breakdown[StorageCategory.listenCache], 5000);
      expect(breakdown[StorageCategory.downloads], 15400);
      expect(breakdown[StorageCategory.artwork], 700);
      expect(breakdown[StorageCategory.lyrics], 300);
      // 50 left in tmp + 900 of the database, minus the lyrics inside it.
      expect(breakdown[StorageCategory.other], 650);
      expect(breakdown.used, 5000 + 15400 + 700 + 300 + 650);
      expect(
        breakdown.fraction(StorageCategory.downloads),
        closeTo(15400 / breakdown.used, 1e-9),
      );
    });

    test(
      'lyrics larger than the database never make "other" negative',
      () async {
        write('db.hive', 100);
        final breakdown = await measureStorage(
          StorageLocations(
            files: {
              StorageCategory.other: ['${root.path}/db.hive'],
            },
            extraBytes: {StorageCategory.lyrics: 500},
          ),
        );
        expect(breakdown[StorageCategory.other], 0);
        expect(breakdown[StorageCategory.lyrics], 500);
      },
    );

    test('empty and missing places weigh nothing', () async {
      final breakdown = await measureStorage(
        StorageLocations(
          directories: {
            StorageCategory.listenCache: ['${root.path}/none'],
          },
        ),
      );
      expect(breakdown.used, 0);
      expect(breakdown.fraction(StorageCategory.listenCache), 0);
    });

    test('directorySize does not follow links', () async {
      write('real/big.bin', 4000);
      Directory('${root.path}/walk').createSync();
      Link('${root.path}/walk/link').createSync('${root.path}/real');
      write('walk/small.bin', 10);
      expect(await directorySize(Directory('${root.path}/walk')), 10);
    });

    test('entry estimate', () {
      expect(estimateEntryBytes('k', 'été'), 1 + 5);
      expect(estimateEntryBytes('k', null), 1);
      expect(estimateEntryBytes('k', {'a': 1}), 1 + '{"a":1}'.length);
    });

    test('byte formatting', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(999), '999 B');
      expect(formatBytes(1500), '2 kB');
      expect(formatBytes(1234567), '1.2 MB');
      expect(formatBytes(1234567, language: 'fr'), '1,2 Mo');
      expect(formatBytes(500 * 1000 * 1000, language: 'fr'), '500 Mo');
      expect(formatBytes(2000 * 1000 * 1000), '2 GB');
      expect(formatBytes(10500 * 1000 * 1000, language: 'fr'), '10,5 Go');
    });
  });

  group('eviction plan', () {
    ListenCacheEntry entry(
      String id, {
      int bytes = 100,
      int plays = 0,
      int lastPlayed = 0,
      int cachedAt = 0,
    }) => ListenCacheEntry(
      id: id,
      file: '$id.m4a',
      bytes: bytes,
      plays: plays,
      cachedAt: DateTime(2026, 1, 1 + cachedAt),
      lastPlayed: DateTime(2026, 1, 1 + lastPlayed),
    );

    test('nothing when it fits', () {
      expect(planEviction([entry('a'), entry('b')], 200), isEmpty);
    });

    test('least played first, then heard longest ago', () {
      final entries = [
        entry('loved', plays: 9, lastPlayed: 1),
        entry('old-once', plays: 1, lastPlayed: 1),
        entry('new-once', plays: 1, lastPlayed: 5),
        entry('never', lastPlayed: 9),
        entry('twice', plays: 2),
      ];
      expect(planEviction(entries, 200).map((e) => e.id), [
        'never',
        'old-once',
        'new-once',
      ]);
      expect(planEviction(entries, 0).map((e) => e.id), [
        'never',
        'old-once',
        'new-once',
        'twice',
        'loved',
      ]);
    });

    test('same plays and date: oldest in the cache first', () {
      final entries = [entry('b', cachedAt: 2), entry('a', cachedAt: 1)];
      expect(planEviction(entries, 100).single.id, 'a');
    });

    test('the song playing is kept', () {
      final entries = [entry('playing'), entry('other', plays: 5)];
      expect(planEviction(entries, 0, keep: {'playing'}).map((e) => e.id), [
        'other',
      ]);
    });

    test('big songs free the space faster', () {
      final entries = [
        entry('big', bytes: 900),
        entry('small', bytes: 50, plays: 1),
      ];
      expect(planEviction(entries, 500).map((e) => e.id), ['big']);
    });
  });

  group('listening cache on disk', () {
    late Directory dir;
    var now = DateTime(2026, 3);

    setUp(() {
      dir = Directory('${root.path}/listen');
      now = DateTime(2026, 3);
    });

    Future<ListenCache> cacheWith(Map<String, int> songs) async {
      final cache = ListenCache(dir, now: () => now);
      await cache.load();
      for (final MapEntry(key: id, value: bytes) in songs.entries) {
        final part = cache.partFileFor(id)
          ..writeAsBytesSync(List.filled(bytes, 1));
        now = now.add(const Duration(minutes: 1));
        await cache.commit(id, part);
      }
      return cache;
    }

    test('commit, play counts and eviction delete the right files', () async {
      final cache = await cacheWith({'aaa': 400, 'bbb': 300, 'ccc': 300});
      expect(cache.totalBytes, 1000);
      expect(await cache.fileFor('aaa'), isNotNull);

      await cache.recordPlay('aaa');
      await cache.recordPlay('aaa');
      await cache.recordPlay('ccc');

      final freed = await cache.enforce(700);
      expect(freed, 300);
      expect(cache.contains('bbb'), isFalse);
      expect(File('${dir.path}/bbb.m4a').existsSync(), isFalse);
      expect(File('${dir.path}/aaa.m4a').existsSync(), isTrue);

      // Same plays: the one heard longest ago goes.
      await cache.recordPlay('ccc');
      now = now.add(const Duration(hours: 1));
      await cache.recordPlay('aaa');
      await cache.enforce(400);
      expect(cache.entries.map((e) => e.id), ['aaa']);
    });

    test('the index survives a restart', () async {
      final cache = await cacheWith({'aaa': 100, 'bbb': 100});
      await cache.recordPlay('bbb');
      await cache.recordPlay('bbb');
      // Let the queued index write finish.
      await cache.enforce(1 << 30);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final again = ListenCache(dir, now: () => now);
      await again.load();
      expect(again.totalBytes, 200);
      expect(
        again.entries.firstWhere((e) => e.id == 'bbb').plays,
        3,
        reason: 'one play when cached, two since',
      );
    });

    test('load reconciles the index with the files', () async {
      final cache = await cacheWith({'aaa': 100, 'bbb': 100});
      await cache.enforce(1 << 30);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      File('${dir.path}/aaa.m4a').deleteSync();
      File('${dir.path}/zzz.webm').writeAsBytesSync(List.filled(55, 0));
      File('${dir.path}/half.part').writeAsBytesSync(List.filled(10, 0));
      File('${dir.path}/../evil name.m4a').writeAsBytesSync(List.filled(1, 0));

      final again = ListenCache(dir, now: () => now);
      await again.load();
      expect(again.entries.map((e) => e.id).toSet(), {'bbb', 'zzz'});
      expect(again.totalBytes, 155);
      expect(File('${dir.path}/half.part').existsSync(), isFalse);
    });

    test('a damaged index is rebuilt from the files', () async {
      await cacheWith({'aaa': 100});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      File('${dir.path}/index.json').writeAsStringSync('{not json');
      final again = ListenCache(dir, now: () => now);
      await again.load();
      expect(again.entries.single.id, 'aaa');
      expect(
        jsonDecode(File('${dir.path}/index.json').readAsStringSync()),
        isA<List>(),
      );
    });

    test('clear keeps the song playing', () async {
      final cache = await cacheWith({'aaa': 100, 'bbb': 100});
      expect(await cache.clear(keep: {'bbb'}), 100);
      expect(cache.entries.single.id, 'bbb');
      expect(await cache.clear(), 100);
      expect(cache.totalBytes, 0);
    });

    test('unsafe ids never become paths', () async {
      final cache = await cacheWith({});
      final part = File('${dir.path}/x.part')..writeAsStringSync('x');
      expect(await cache.commit('../../etc', part), isNull);
      expect(part.existsSync(), isFalse);
      expect(isSafeCacheId('dQw4w9WgXcQ'), isTrue);
      expect(isSafeCacheId('a/b'), isFalse);
      expect(isSafeCacheId(''), isFalse);
    });
  });

  group('data policy', () {
    const wifi = NetworkState(NetworkKind.wifi);
    const hotspot = NetworkState(NetworkKind.wifi, metered: true);
    const mobile = NetworkState(NetworkKind.cellular, metered: true);
    const none = NetworkState(NetworkKind.none);
    const unknown = NetworkState(NetworkKind.unknown);

    test('metered networks', () {
      expect(isMeteredNetwork(wifi), isFalse);
      expect(isMeteredNetwork(hotspot), isTrue);
      expect(isMeteredNetwork(mobile), isTrue);
      expect(isMeteredNetwork(unknown), isFalse);
      expect(isMeteredNetwork(null), isFalse);
      expect(isFreeNetwork(wifi), isTrue);
      expect(isFreeNetwork(mobile), isFalse);
      expect(isFreeNetwork(none), isFalse);
      expect(isFreeNetwork(unknown), isTrue);
    });

    test('streaming quality per network', () {
      String q({
        bool metered = false,
        bool saver = false,
        String? mobile,
        String? override,
      }) => effectiveStreamQuality(
        wifiQuality: 'high',
        mobileQuality: mobile,
        metered: metered,
        dataSaver: saver,
        override: override,
      );
      expect(q(), 'high');
      expect(q(metered: true), 'high', reason: 'no mobile choice yet');
      expect(q(metered: true, mobile: 'medium'), 'medium');
      expect(q(metered: true, mobile: 'medium', saver: true), 'low');
      expect(q(saver: true), 'high', reason: 'saver only on mobile data');
      expect(q(metered: true, saver: true, override: 'high'), 'high');
      expect(q(mobile: 'bogus', metered: true), 'high');
    });

    test('no preloading on mobile data with the saver', () {
      expect(shouldPreload(metered: true, dataSaver: true), isFalse);
      expect(shouldPreload(metered: true, dataSaver: false), isTrue);
      expect(shouldPreload(metered: false, dataSaver: true), isTrue);
    });

    test('song size estimate', () {
      expect(estimateSongBytes({'duration': 200}), 200 * 160 * 1000 ~/ 8);
      expect(
        estimateSongBytes({'duration': '200'}, quality: 'low'),
        200 * 56 * 1000 ~/ 8,
      );
      expect(estimateSongBytes({}), 4000000);
    });
  });

  group('smart downloads', () {
    Map song(String id, {int duration = 100, bool live = false}) => {
      'ytid': id,
      'duration': duration,
      'isLive': live,
    };

    test('liked first, then the most played, without repeats', () {
      final targets = smartDownloadTargets(
        liked: [
          song('l1'),
          song('l2'),
          song('local_x'),
          song('live', live: true),
        ],
        mostPlayed: [song('l2'), song('t1'), song('t2'), song('t3')],
        topLimit: 2,
      );
      expect(targets.map((s) => s['ytid']), ['l1', 'l2', 't1']);
    });

    test('top limit counts the liked ones among the most played', () {
      final targets = smartDownloadTargets(
        liked: const [],
        mostPlayed: [for (var i = 0; i < 80; i++) song('t$i')],
      );
      expect(targets, hasLength(50));
    });

    test('plan respects the budget and skips downloaded songs', () {
      final plan = planSmartDownloads(
        targets: [song('a'), song('b'), song('c'), song('d')],
        isOffline: (id) => id == 'b',
        usedBytes: 100,
        budgetBytes: 400,
        estimate: (_) => 100,
      );
      expect(plan.map((s) => s['ytid']), ['a', 'c', 'd']);

      final tight = planSmartDownloads(
        targets: [song('a'), song('b')],
        isOffline: (_) => false,
        usedBytes: 350,
        budgetBytes: 400,
        estimate: (_) => 100,
      );
      expect(tight, isEmpty);
    });

    test('cleanup removes songs no longer wanted, oldest first', () {
      final remove = planSmartCleanup(
        smartIds: ['old', 'kept', 'mid', 'new'],
        targetIds: {'kept', 'new'},
        sizes: {'old': 100, 'kept': 100, 'mid': 100, 'new': 100},
        budgetBytes: 250,
      );
      expect(remove, ['old', 'mid']);
      expect(
        planSmartCleanup(
          smartIds: ['a'],
          targetIds: {},
          sizes: {'a': 10},
          budgetBytes: 100,
        ),
        isEmpty,
      );
    });
  });

  group('download queue', () {
    test('a song is downloaded once at a time and leaves when done', () async {
      final store = MemoryDownloadQueueStore();
      final tracker = DownloadTracker(store);
      var calls = 0;
      Future<bool> download() async {
        calls++;
        expect(
          store.songs.single['ytid'],
          'abc',
          reason: 'kept while downloading',
        );
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return true;
      }

      final song = {'ytid': 'abc', 'title': 'Song', 'extra': Object()};
      final results = await Future.wait([
        tracker.track(song, download),
        tracker.track(Map.of(song), download),
      ]);
      expect(results, [true, true]);
      expect(calls, 1);
      expect(store.songs, isEmpty);
      expect(tracker.pending.value, 0);
    });

    test('failures stay for a few launches, then give up', () async {
      final store = MemoryDownloadQueueStore();
      final tracker = DownloadTracker(store);
      Future<bool> fail() async => false;
      await tracker.track({'ytid': 'x'}, fail);
      expect(store.songs.single['attempts'], 1);
      await tracker.track({'ytid': 'x'}, () async => throw StateError('net'));
      expect(store.songs.single['attempts'], 2);
      await tracker.track({'ytid': 'x'}, fail);
      expect(store.songs, isEmpty);
    });

    test('a download cut by a restart resumes, without duplicates', () async {
      // The app was killed during two downloads and a playlist.
      final store = MemoryDownloadQueueStore()
        ..songs = [
          {'ytid': 'a', 'title': 'A', 'attempts': 0},
          {'ytid': 'b', 'title': 'B', 'attempts': 0, 'smart': true},
        ]
        ..playlists = [
          {
            'ytid': 'PL1',
            'title': 'Playlist',
            'list': [
              {'ytid': 'a'},
              {'ytid': 'c'},
              {'ytid': 'done'},
            ],
          },
        ];
      final tracker = DownloadTracker(store);
      final downloaded = <String>[];
      final marked = <String>[];
      final done = {'done'};
      final started = await tracker.resume(
        // The app's download goes through the tracker itself.
        download: (song) => tracker.track(song, () async {
          downloaded.add(song['ytid']);
          done.add(song['ytid']);
          return true;
        }, smart: song['smart'] == true),
        isDone: done.contains,
        onPlaylistDone: (p) => marked.add(p['ytid']),
      );
      expect(downloaded, ['a', 'b', 'c']);
      expect(started, 3);
      expect(marked, ['PL1']);
      expect(store.songs, isEmpty);
      expect(store.playlists, isEmpty);
    });

    test('resume stops when told to', () async {
      final store = MemoryDownloadQueueStore()
        ..songs = [
          {'ytid': 'a'},
          {'ytid': 'b'},
        ];
      final tracker = DownloadTracker(store);
      var allowed = 1;
      final downloaded = <String>[];
      await tracker.resume(
        download: (song) => tracker.track(song, () async {
          downloaded.add(song['ytid']);
          return true;
        }),
        isDone: (_) => false,
        canContinue: () => allowed-- > 0,
      );
      expect(downloaded, ['a']);
      expect(store.songs.single['ytid'], 'b');
    });

    test('playlists are remembered with plain song data only', () async {
      final store = MemoryDownloadQueueStore();
      final tracker = DownloadTracker(store);
      await tracker.rememberPlaylist({
        'ytid': 'PL',
        'title': 'T',
        'list': [
          {'ytid': 'a', 'title': 'A', 'widget': Object()},
          {'title': 'no id'},
        ],
      });
      expect(store.playlists.single['list'], [
        {'ytid': 'a', 'title': 'A'},
      ]);
      await tracker.forgetPlaylist('PL');
      expect(store.playlists, isEmpty);
    });
  });
}
