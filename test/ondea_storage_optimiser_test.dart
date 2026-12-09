import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/storage/optimiser/download_selection.dart';
import 'package:musify/ongaku/storage/optimiser/download_usage.dart';
import 'package:musify/ongaku/storage/optimiser/lighten_downloads.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:ondea_storage/ondea_storage.dart';

final _now = DateTime(2026, 12, 9, 12);
const _mb = 1000 * 1000;

DownloadEntry _e(
  String id, {
  int mb = 5,
  int plays = 0,
  int? lastPlayedDaysAgo,
  int downloadedDaysAgo = 400,
  bool liked = false,
  bool kept = false,
  bool isLocal = false,
  String title = '',
  String artist = '',
  int duration = 0,
  int? kbps,
}) => DownloadEntry(
  id: id,
  bytes: mb * _mb,
  plays: plays,
  lastPlayed: lastPlayedDaysAgo == null
      ? null
      : _now.subtract(Duration(days: lastPlayedDaysAgo)),
  downloadedAt: _now.subtract(Duration(days: downloadedDaysAgo)),
  liked: liked,
  kept: kept,
  isLocal: isLocal,
  title: title,
  artist: artist,
  durationSeconds: duration,
  bitrateKbps: kbps,
);

List<String> _ids(Iterable<DownloadEntry> entries) => [
  for (final e in entries) e.id,
];

void main() {
  group('planCapRemoval', () {
    test('no cap, under the cap, empty library: nothing', () {
      final all = [_e('a'), _e('b')];
      expect(planCapRemoval(entries: all, capBytes: 0), isEmpty);
      expect(planCapRemoval(entries: all, capBytes: 100 * _mb), isEmpty);
      expect(planCapRemoval(entries: const [], capBytes: _mb), isEmpty);
    });

    test('cap reached exactly removes nothing', () {
      final all = [_e('a'), _e('b')];
      expect(planCapRemoval(entries: all, capBytes: 10 * _mb), isEmpty);
    });

    test('one byte over removes the least useful song only', () {
      final all = [
        _e('loved', plays: 30, lastPlayedDaysAgo: 1),
        _e('rare', plays: 1, lastPlayedDaysAgo: 200),
        _e('never'),
      ];
      final plan = planCapRemoval(entries: all, capBytes: 15 * _mb - 1);
      expect(_ids(plan), ['never']);
    });

    test('order: fewest plays, then unused for the longest', () {
      final all = [
        _e('p2-recent', plays: 2, lastPlayedDaysAgo: 3),
        _e('p2-old', plays: 2, lastPlayedDaysAgo: 90),
        _e('p0-recent-dl', downloadedDaysAgo: 10),
        _e('p0-old-dl', downloadedDaysAgo: 300),
        _e('p9', plays: 9, lastPlayedDaysAgo: 400),
      ];
      final plan = planCapRemoval(entries: all, capBytes: 1);
      expect(_ids(plan), [
        'p0-old-dl',
        'p0-recent-dl',
        'p2-old',
        'p2-recent',
        'p9',
      ]);
    });

    test('liked, kept, phone files and the song playing are spared', () {
      final all = [
        _e('liked', liked: true),
        _e('kept', kept: true),
        _e('local', isLocal: true),
        _e('playing'),
        _e('other'),
      ];
      final plan = planCapRemoval(
        entries: all,
        capBytes: 1,
        protectedIds: {'playing'},
      );
      // Still over the cap: everything else goes, the spared stay.
      expect(_ids(plan), ['other']);
    });

    test('a song just downloaded is not taken at once', () {
      final all = [
        _e('fresh', downloadedDaysAgo: 0),
        _e('old', plays: 5, lastPlayedDaysAgo: 2),
      ];
      final plan = planCapRemoval(entries: all, capBytes: 6 * _mb, now: _now);
      expect(_ids(plan), ['old']);
    });

    test('stops as soon as the total fits', () {
      final all = [
        _e('a', mb: 1),
        _e('b', mb: 4, plays: 1),
        _e('c', mb: 5, plays: 2),
      ];
      expect(_ids(planCapRemoval(entries: all, capBytes: 5 * _mb)), ['a', 'b']);
    });
  });

  group('staleDownloads', () {
    test('off, or nothing old: none', () {
      final all = [_e('a', lastPlayedDaysAgo: 400)];
      expect(staleDownloads(entries: all, now: _now, months: 0), isEmpty);
      expect(
        staleDownloads(
          entries: [_e('b', lastPlayedDaysAgo: 5)],
          now: _now,
          months: 1,
        ),
        isEmpty,
      );
    });

    test('unknown last play counts from the download date', () {
      final all = [
        _e('old-dl', downloadedDaysAgo: 200),
        _e('new-dl', downloadedDaysAgo: 20),
        _e('played-long-ago', plays: 4, lastPlayedDaysAgo: 120),
        _e('played-lately', plays: 1, lastPlayedDaysAgo: 10),
        _e('liked', liked: true, lastPlayedDaysAgo: 999),
        _e('playing', lastPlayedDaysAgo: 999),
      ];
      final stale = staleDownloads(
        entries: all,
        now: _now,
        months: 3,
        protectedIds: {'playing'},
      );
      expect(_ids(stale), ['old-dl', 'played-long-ago']);
    });
  });

  group('neverPlayedDownloads', () {
    test('never heard, not too fresh, not liked', () {
      final all = [
        _e('never'),
        _e('fresh', downloadedDaysAgo: 2),
        _e('heard', plays: 1, lastPlayedDaysAgo: 30),
        _e('liked', liked: true),
      ];
      expect(_ids(neverPlayedDownloads(entries: all, now: _now)), ['never']);
    });
  });

  group('duplicates', () {
    test('same cleaned title and artist, close length: keeps the best', () {
      final all = [
        _e(
          'video',
          title: 'Song Name (Official Video)',
          artist: 'Artist VEVO',
          duration: 200,
          kbps: 128,
          plays: 9,
        ),
        _e(
          'topic',
          title: 'Song Name',
          artist: 'Artist - Topic',
          duration: 201,
          kbps: 160,
        ),
        _e(
          'live',
          title: 'Song Name',
          artist: 'Artist',
          duration: 320,
          kbps: 160,
        ),
      ];
      final groups = duplicateGroups(all);
      expect(groups, hasLength(1));
      expect(_ids(groups.single), ['topic', 'video']);
      expect(_ids(duplicateExtras(all)), ['video']);
    });

    test('the liked copy is kept even when lighter', () {
      final all = [
        _e('a', title: 'Été', artist: 'Zaz', duration: 180, kbps: 160),
        _e(
          'b',
          title: 'ete',
          artist: 'ZAZ',
          duration: 181,
          kbps: 64,
          liked: true,
        ),
      ];
      expect(_ids(duplicateGroups(all).single), ['b', 'a']);
      expect(_ids(duplicateExtras(all)), ['a']);
    });

    test('two liked copies: none is offered', () {
      final all = [
        _e('a', title: 'X', artist: 'Y', duration: 100, liked: true),
        _e('b', title: 'X', artist: 'Y', duration: 100, liked: true),
      ];
      expect(duplicateExtras(all), isEmpty);
    });

    test('unknown length or phone file: not a duplicate', () {
      final all = [
        _e('a', title: 'X', artist: 'Y'),
        _e('b', title: 'X', artist: 'Y'),
        _e('c', title: 'Z', artist: 'Y', duration: 100),
        _e('d', title: 'Z', artist: 'Y', duration: 100, isLocal: true),
      ];
      expect(duplicateGroups(all), isEmpty);
      expect(duplicateGroups(const []), isEmpty);
    });
  });

  test('planFreeSpace groups do not overlap', () {
    final all = [
      _e(
        'dup1',
        title: 'A',
        artist: 'B',
        duration: 90,
        kbps: 160,
        plays: 3,
        lastPlayedDaysAgo: 2,
      ),
      _e('dup2', title: 'A', artist: 'B', duration: 90, kbps: 64),
      _e('never'),
      _e('stale', plays: 2, lastPlayedDaysAgo: 150),
      _e('fine', plays: 2, lastPlayedDaysAgo: 3),
    ];
    final plan = planFreeSpace(entries: all, now: _now);
    expect(_ids(plan.duplicates), ['dup2']);
    expect(_ids(plan.neverPlayed), ['never']);
    expect(_ids(plan.stale), ['stale']);
    expect(planFreeSpace(entries: const [], now: _now).isEmpty, isTrue);
  });

  group('lighten', () {
    test('candidates skip light, phone and other-source songs', () {
      final all = [
        _e('heavyAAAAAA', mb: 6, kbps: 160),
        _e('lightAAAAAA', kbps: 60),
        _e('local', kbps: 256, isLocal: true),
        _e('src:radio:1', kbps: 128),
        _e('sizedAAAAAA', mb: 4, duration: 200), // 160 kbit/s from its size
        _e('unknownAAAA'),
      ];
      expect(_ids(lightenCandidates(all)), ['heavyAAAAAA', 'sizedAAAAAA']);
    });

    test('saving estimate and file check', () {
      final song = _e('x', mb: 4, duration: 200);
      expect(estimateLightenSaving([song]), 4 * _mb - 200 * 64 * 1000 ~/ 8);
      expect(
        isValidLighterFile(
          newBytes: 1600000,
          oldBytes: 4000000,
          durationSeconds: 200,
        ),
        isTrue,
      );
      // Cut short, or not lighter.
      expect(
        isValidLighterFile(
          newBytes: 100000,
          oldBytes: 4000000,
          durationSeconds: 200,
        ),
        isFalse,
      );
      expect(
        isValidLighterFile(
          newBytes: 4000000,
          oldBytes: 4000000,
          durationSeconds: 200,
        ),
        isFalse,
      );
    });
  });

  group('Économe stream', () {
    test('lightest Opus of at least 40 kbit/s', () {
      expect(
        selectEconomyStream([
          (bitrateKbps: 160, codec: 'opus'),
          (bitrateKbps: 128, codec: 'mp4a.40.2'),
          (bitrateKbps: 70, codec: 'opus'),
          (bitrateKbps: 50, codec: 'opus'),
          (bitrateKbps: 48, codec: 'mp4a.40.5'),
          (bitrateKbps: 30, codec: 'opus'),
        ]),
        3,
      );
    });

    test('no Opus: lightest decent; nothing decent: lightest', () {
      expect(
        selectEconomyStream([
          (bitrateKbps: 128, codec: 'mp4a'),
          (bitrateKbps: 48, codec: 'mp4a'),
        ]),
        1,
      );
      expect(
        selectEconomyStream([
          (bitrateKbps: 32, codec: 'mp4a'),
          (bitrateKbps: 24, codec: 'mp4a'),
        ]),
        1,
      );
      expect(selectEconomyStream(const []), isNull);
    });

    test('about half a megabyte a minute', () {
      expect(bytesPerMinute(economyQuality), closeTo(500000, 30000));
      expect(
        estimateSongBytes({'duration': 60}, quality: economyQuality),
        closeTo(500000, 30000),
      );
    });

    test('only downloads use it', () {
      expect(
        effectiveStreamQuality(
          wifiQuality: 'high',
          mobileQuality: null,
          metered: false,
          dataSaver: false,
          override: economyQuality,
        ),
        economyQuality,
      );
    });
  });

  group('settings values', () {
    test('custom cap', () {
      expect(parseCapGigabytes('3'), 3000 * _mb);
      expect(parseCapGigabytes('2,5'), 2500 * _mb);
      expect(parseCapGigabytes(' 1.5 '), 1500 * _mb);
      expect(parseCapGigabytes('0'), isNull);
      expect(parseCapGigabytes('0.01'), isNull);
      expect(parseCapGigabytes('abc'), isNull);
      expect(downloadCapChoices.every(isValidDownloadCap), isTrue);
    });

    test('daily cleanup at most once a day', () {
      expect(shouldRunDailyCleanup(lastRun: null, now: _now), isTrue);
      expect(
        shouldRunDailyCleanup(
          lastRun: _now.subtract(const Duration(hours: 3)),
          now: _now,
        ),
        isFalse,
      );
      expect(
        shouldRunDailyCleanup(
          lastRun: _now.subtract(const Duration(hours: 25)),
          now: _now,
        ),
        isTrue,
      );
      expect(
        shouldRunDailyCleanup(
          lastRun: _now.add(const Duration(days: 2)),
          now: _now,
        ),
        isTrue,
      );
    });
  });

  group('usage', () {
    test('plays: highest count and latest date across sources', () {
      final history = playInfoFromSongs([
        {'ytid': 'a', 'listeningCount': 3, 'lastPlayed': DateTime(2026, 5)},
        {'ytid': 'b', 'listeningCount': 1, 'lastPlayed': DateTime(2026, 1)},
        'not a map',
        {'title': 'no id'},
      ]);
      final stats = playInfoFromSongs([
        {'ytid': 'a', 'playCount': 7, 'lastPlayed': '2026-02-01T00:00:00'},
      ]);
      final entries = buildDownloadEntries(
        offlineSongs: [
          {
            'ytid': 'a',
            'title': 'A',
            'duration': 200,
            'audioBitrateKbps': 128,
            'dateAdded': DateTime(2025).millisecondsSinceEpoch,
          },
          {'ytid': 'b', 'duration': 'bad'},
          {'ytid': 'c'},
          {'ytid': 'a'},
          {'ytid': 'local-1', 'isLocal': true},
        ],
        sizes: {'a': 10, 'b': 20},
        playSources: [history, stats],
        likedIds: {'b'},
        keptIds: const {},
        now: _now,
      );
      expect(_ids(entries), ['a', 'b', 'c', 'local-1']);
      final a = entries[0];
      expect(a.plays, 7);
      expect(a.lastPlayed, DateTime(2026, 5));
      expect(a.bitrateKbps, 128);
      expect(a.downloadedAt, DateTime(2025));
      expect(entries[1].liked, isTrue);
      expect(entries[1].durationSeconds, 0);
      // Unknown download date and no plays: counted from now.
      expect(entries[2].lastUse, _now);
      expect(entries[3].spared, isTrue);
    });

    test('songs of pinned downloaded playlists are kept', () {
      expect(
        keptSongIds(
          offlinePlaylists: [
            {
              'ytid': 'p1',
              'list': [
                {'ytid': 'x'},
                {'ytid': 'y'},
              ],
            },
            {
              'ytid': 'p2',
              'list': [
                {'ytid': 'z'},
              ],
            },
          ],
          pinnedPlaylistIds: ['p1'],
        ),
        {'x', 'y'},
      );
    });

    test('stored dates', () {
      expect(readStoredDate(0), isNull);
      expect(readStoredDate('nope'), isNull);
      expect(readStoredDate(DateTime(2026)), DateTime(2026));
      expect(
        readStoredDate(DateTime(2026).millisecondsSinceEpoch),
        DateTime(2026),
      );
    });
  });

  group('DataMode', () {
    NetworkState state(NetworkKind kind, {bool metered = false}) =>
        NetworkState(kind, metered: metered);

    test('saves only on a metered network with the switch on', () {
      var network = state(NetworkKind.cellular, metered: true);
      var on = true;
      final mode = DataMode(network: () => network, saverOn: () => on);
      expect(mode.metered, isTrue);
      expect(mode.saving, isTrue);
      expect(mode.mayLoadClipVideos, isFalse);
      expect(mode.mayLoadHdArtwork, isFalse);
      expect(mode.artworkPixels(1200), DataMode.savingArtworkPixels);

      network = state(NetworkKind.wifi);
      expect(mode.saving, isFalse);
      expect(mode.mayLoadClipVideos, isTrue);
      expect(mode.artworkPixels(1200), 1200);

      network = state(NetworkKind.wifi, metered: true); // a phone's hotspot
      expect(mode.saving, isTrue);

      on = false;
      expect(mode.saving, isFalse);
      expect(mode.mayLoadClipVideos, isTrue);
    });

    test('unknown network: not metered', () {
      final mode = DataMode(network: () => null, saverOn: () => true);
      expect(mode.metered, isFalse);
      expect(mode.saving, isFalse);
    });
  });

  group('LightenDownloads', () {
    late Directory dir;
    late Map<String, Map<String, dynamic>> songs;
    late bool wifi;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('ondea_lighten');
      wifi = true;
      songs = {};
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Map<String, dynamic> addSong(String id, int bytes, {int kbps = 160}) {
      final file = File('${dir.path}/$id.m4a')
        ..writeAsBytesSync(List.filled(bytes, 1));
      return songs[id] = {
        'ytid': id,
        'audioPath': file.path,
        'duration': bytes * 8 ~/ (kbps * 1000),
        'audioBitrateKbps': kbps,
      };
    }

    LightenDownloads make(
      Future<LightStream?> Function(String id) fetch, {
      String? playing,
    }) => LightenDownloads(
      fetch: fetch,
      store: MemoryLightenStore(),
      mayRun: () => wifi,
      readSong: (id) => songs[id],
      updateSong: (id, fields) async => songs[id]!.addAll(fields),
      playingId: () => playing,
      retryDelay: const Duration(milliseconds: 10),
    );

    LightStream lightOf(int bytes, {int kbps = 64}) => LightStream(
      bitrateKbps: kbps,
      codec: 'opus',
      totalBytes: bytes,
      open: () => Stream.value(List.filled(bytes, 2)),
    );

    test('replaces the file once complete and smaller', () async {
      final song = addSong('aaaaaaaaaaa', 200000);
      final job = make((_) async => lightOf(80000));
      final saved = await job.lightenOne('aaaaaaaaaaa');
      expect(saved, 120000);
      expect(File(song['audioPath']).lengthSync(), 80000);
      expect(song['audioBitrateKbps'], 64);
      expect(dir.listSync().where((f) => f.path.endsWith('.part')), isEmpty);
    });

    test('a cut-short download leaves the old file', () async {
      final song = addSong('bbbbbbbbbbb', 200000);
      final job = make(
        (_) async => LightStream(
          bitrateKbps: 64,
          codec: 'opus',
          totalBytes: 80000,
          open: () => Stream.value(List.filled(40000, 2)),
        ),
      );
      expect(await job.lightenOne('bbbbbbbbbbb'), isNull);
      expect(File(song['audioPath']).lengthSync(), 200000);
      expect(song['audioBitrateKbps'], 160);
      expect(dir.listSync(), hasLength(1));
    });

    test('a failing stream leaves the old file', () async {
      final song = addSong('ccccccccccc', 200000);
      final job = make(
        (_) async => LightStream(
          bitrateKbps: 64,
          codec: 'opus',
          open: () => Stream.error(const SocketException('gone')),
        ),
      );
      expect(await job.lightenOne('ccccccccccc'), isNull);
      expect(File(song['audioPath']).lengthSync(), 200000);
    });

    test('skips light, other-source and playing songs', () async {
      addSong('ddddddddddd', 200000, kbps: 64);
      var fetched = 0;
      final job = make((_) async {
        fetched++;
        return lightOf(80000);
      }, playing: 'eeeeeeeeeee');
      expect(await job.lightenOne('ddddddddddd'), isNull);
      expect(await job.lightenOne('src:radio:1'), isNull);
      expect(fetched, 0);
      final playing = addSong('eeeeeeeeeee', 200000);
      expect(await job.lightenOne('eeeeeeeeeee'), isNull);
      expect(File(playing['audioPath']).lengthSync(), 200000);
    });

    test('a pass waits for Wi-Fi, then reports the space saved', () async {
      addSong('fffffffffff', 200000);
      addSong('ggggggggggg', 100000);
      wifi = false;
      final job = make((id) async => lightOf(50000));
      await job.start(['fffffffffff', 'ggggggggggg']);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(job.progress.value.active, isTrue);
      expect(job.progress.value.waiting, isTrue);
      expect(job.progress.value.total, 2);
      wifi = true;
      job.nudge();
      for (var i = 0; i < 50 && job.isRunning; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(job.progress.value.active, isFalse);
      expect(job.progress.value.savedBytes, 150000 + 50000);
    });

    test('cancel forgets the songs left', () async {
      addSong('hhhhhhhhhhh', 200000);
      wifi = false;
      final job = make((id) async => lightOf(50000));
      await job.start(['hhhhhhhhhhh']);
      await job.cancel();
      expect(job.progress.value.active, isFalse);
      expect(job.store.read(), isNull);
    });
  });
}
