import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/lecteur/playback_recovery.dart';

/// A queue of songs; each song plays, fails or cannot get a fresh stream
/// as the test says.
class FakePlayer implements RecoveryPlayer {
  FakePlayer(this.songs, {this.autoplay = false});

  final List<String> songs;
  bool autoplay;
  int index = 0;
  bool stopped = false;
  bool refreshable = true;
  bool reloadWorks = true;
  Duration at = const Duration(seconds: 42);
  final reloads = <(String, Duration)>[];
  int skips = 0;

  /// Songs that fail as soon as they are loaded (reported to [recovery]).
  final failing = <String>{};

  /// Breeze 3.1.1: why each song fails (unplayable when not said).
  final kinds = <String, LoadFailureKind>{};

  /// Breeze 3.1.1: songs that play when loaded again.
  final playOnRetry = <String>{};
  int retries = 0;
  PlaybackRecovery? recovery;

  @override
  String? get currentKey => stopped || songs.isEmpty ? null : songs[index];

  @override
  String get currentTitle => 'Title of ${songs[index]}';

  @override
  Duration get position => at;

  @override
  bool get canRefreshStream => refreshable;

  @override
  bool get canSkip => index < songs.length - 1 || autoplay;

  @override
  Future<bool> reloadWithFreshStream(Duration position) async {
    reloads.add((songs[index], position));
    return reloadWorks;
  }

  @override
  Future<void> skipToNext() async {
    skips++;
    if (index < songs.length - 1) {
      index++;
    } else if (autoplay) {
      songs.add('auto${songs.length}');
      index++;
    }
    // Like Musify: a song that cannot load reports while being skipped to.
    if (failing.contains(songs[index])) {
      await recovery!.onLoadFailed('load error');
    }
  }

  @override
  Future<void> stop() async => stopped = true;

  @override
  Future<void> retryCurrent() async {
    retries++;
    final song = songs[index];
    if (failing.contains(song) && !playOnRetry.contains(song)) {
      await recovery!.onLoadFailed('retry failed');
    }
  }

  @override
  LoadFailureKind failureKind(Object? error) =>
      kinds[currentKey] ?? LoadFailureKind.unplayable;
}

void main() {
  late DateTime now;
  late List<RecoveryMessage> toasts;
  late List<String> logs;
  late List<Duration> waits;

  PlaybackRecovery build(FakePlayer player, {int max = 4}) {
    final recovery = PlaybackRecovery(
      player,
      notify: toasts.add,
      log: (message, [error]) => logs.add(message),
      clock: () => now,
      // Breeze 3.1.1: pauses pass at once and move the clock.
      wait: (duration) async {
        waits.add(duration);
        now = now.add(duration);
      },
      maxFailuresInARow: max,
    );
    player.recovery = recovery;
    return recovery;
  }

  setUp(() {
    now = DateTime(2026, 12, 7, 20);
    toasts = [];
    logs = [];
    waits = [];
  });

  test('a stream that fails while playing is reloaded once, where it '
      'stopped', () async {
    final player = FakePlayer(['a', 'b']);
    final recovery = build(player);

    expect(await recovery.onPlaybackError('403'), RecoveryOutcome.retried);
    expect(player.reloads, [('a', const Duration(seconds: 42))]);
    expect(player.skips, 0);
    expect(toasts, isEmpty);
    expect(logs.join('\n'), contains('fresh stream'));
  });

  test(
    'the same song failing again goes to the next song with a toast',
    () async {
      final player = FakePlayer(['a', 'b']);
      final recovery = build(player);

      await recovery.onPlaybackError('403');
      now = now.add(const Duration(seconds: 30));
      expect(await recovery.onPlaybackError('403'), RecoveryOutcome.skipped);
      expect(player.reloads, hasLength(1));
      expect(player.currentKey, 'b');
      expect(toasts.single.kind, RecoveryMessageKind.skipped);
      expect(toasts.single.title, 'Title of a');
    },
  );

  test('a failed reload skips to the next song', () async {
    final player = FakePlayer(['a', 'b'])..reloadWorks = false;
    final recovery = build(player);

    expect(await recovery.onPlaybackError('expired'), RecoveryOutcome.skipped);
    expect(player.reloads, hasLength(1));
    expect(player.currentKey, 'b');
  });

  test('downloaded files and offline mode are not reloaded', () async {
    final player = FakePlayer(['a', 'b'])..refreshable = false;
    final recovery = build(player);

    expect(await recovery.onPlaybackError('io'), RecoveryOutcome.skipped);
    expect(player.reloads, isEmpty);
  });

  test('a song that cannot start goes straight to the next one', () async {
    final player = FakePlayer(['a', 'b', 'c']);
    final recovery = build(player);

    expect(await recovery.onLoadFailed('no stream'), RecoveryOutcome.skipped);
    expect(player.reloads, isEmpty);
    expect(player.currentKey, 'b');
    expect(toasts.single.kind, RecoveryMessageKind.skipped);
  });

  test('the same failure reported twice is handled once', () async {
    final player = FakePlayer(['a', 'b', 'c']);
    final recovery = build(player);

    await recovery.onLoadFailed('first report');
    player.index = 0; // as if the second report came for the same song
    expect(await recovery.onLoadFailed('again'), RecoveryOutcome.ignored);
    expect(player.skips, 1);
  });

  test('a broken queue stops after a few songs, never loops', () async {
    final player = FakePlayer(['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'])
      ..failing.addAll(['b', 'c', 'd', 'e', 'f', 'g', 'h']);
    final recovery = build(player, max: 3);

    await recovery.onLoadFailed('a fails');

    expect(player.stopped, isTrue);
    expect(player.skips, 3);
    expect(toasts.last.kind, RecoveryMessageKind.stopped);
    expect(
      toasts.where((t) => t.kind == RecoveryMessageKind.skipped),
      hasLength(3),
    );
  });

  test('autoplay keeps adding songs but the failures still stop it', () async {
    final player = FakePlayer(['a'], autoplay: true);
    // Every song autoplay finds fails too (no network, for instance).
    for (var i = 1; i < 20; i++) {
      player.failing.add('auto$i');
    }
    final recovery = build(player);

    await recovery.onLoadFailed('a fails');

    expect(player.stopped, isTrue);
    expect(player.skips, 4);
  });

  test('a song that played long enough starts the count again', () async {
    final player = FakePlayer(['a', 'b', 'c', 'd', 'e']);
    final recovery = build(player, max: 2);

    await recovery.onLoadFailed('a');
    await recovery.onLoadFailed('b');
    expect(recovery.failuresInARow, 2);

    recovery.onProgress(const Duration(seconds: 5));
    expect(recovery.failuresInARow, 2);
    recovery.onProgress(const Duration(seconds: 20));
    expect(recovery.failuresInARow, 0);

    expect(await recovery.onLoadFailed('c'), RecoveryOutcome.skipped);
    expect(player.stopped, isFalse);
  });

  test('nothing to play next: stops with the song name', () async {
    final player = FakePlayer(['a']);
    final recovery = build(player);

    expect(await recovery.onLoadFailed('x'), RecoveryOutcome.stopped);
    expect(player.stopped, isTrue);
    expect(toasts.single.kind, RecoveryMessageKind.notPlayable);
    expect(toasts.single.title, 'Title of a');
  });

  test('repeat all on one song: stops instead of failing forever', () async {
    final player = _RepeatOne();
    final recovery = PlaybackRecovery(
      player,
      notify: toasts.add,
      clock: () => now,
    );

    expect(await recovery.onLoadFailed('x'), RecoveryOutcome.stopped);
    expect(player.stopped, isTrue);
  });

  test('a new song may be reloaded again', () async {
    final player = FakePlayer(['a', 'b']);
    final recovery = build(player);

    await recovery.onPlaybackError('403');
    player.index = 1;
    recovery.onSongChanged('b');
    now = now.add(const Duration(minutes: 3));
    expect(await recovery.onPlaybackError('403'), RecoveryOutcome.retried);
    expect(player.reloads.map((r) => r.$1), ['a', 'b']);
  });

  test('errors raised while reloading belong to the reload', () async {
    final player = _SlowReload();
    final recovery = PlaybackRecovery(
      player,
      notify: toasts.add,
      clock: () => now,
    );

    final first = recovery.onPlaybackError('403');
    expect(recovery.busy, isTrue);
    expect(await recovery.onPlaybackError('again'), RecoveryOutcome.ignored);
    player.finish(true);
    expect(await first, RecoveryOutcome.retried);
    expect(recovery.busy, isFalse);
  });

  group('Breeze 3.3: YouTube limits the requests', () {
    test('one more try after 15 s, then it stops and says why: the queue is '
        'not burnt through', () async {
      final songs = ['a', 'b', 'c'];
      final player = FakePlayer(songs)..failing.addAll(songs);
      for (final song in songs) {
        player.kinds[song] = LoadFailureKind.refused;
      }
      final recovery = build(player);

      await recovery.onLoadFailed('limited');
      expect(player.retries, 1);
      expect(waits, [const Duration(seconds: 15)]);
      expect(player.skips, 0);
      expect(player.stopped, isTrue);
      expect(toasts.map((t) => t.kind), [
        RecoveryMessageKind.retryingRefused,
        RecoveryMessageKind.stoppedRefused,
      ]);
    });

    test('the second try works: the music goes on', () async {
      final player = FakePlayer(['a', 'b'])
        ..failing.add('a')
        ..playOnRetry.add('a')
        ..kinds['a'] = LoadFailureKind.refused;
      final recovery = build(player);

      expect(await recovery.onLoadFailed('limited'), RecoveryOutcome.reloading);
      expect(player.stopped, isFalse);
      expect(player.currentKey, 'a');
    });
  });

  group('Breeze 3.1.1: slow devices', () {
    test('a song too slow to start is loaded again after a pause, with '
        '« Nouvel essai… »', () async {
      final player = FakePlayer(['a', 'b'])
        ..failing.add('a')
        ..playOnRetry.add('a')
        ..kinds['a'] = LoadFailureKind.slow;
      final recovery = build(player);

      expect(await recovery.onLoadFailed('timeout'), RecoveryOutcome.reloading);
      expect(player.retries, 1);
      expect(player.skips, 0);
      expect(player.currentKey, 'a');
      expect(waits, [const Duration(seconds: 3)]);
      expect(toasts.single.kind, RecoveryMessageKind.retrying);
    });

    test('still too slow after the second try: the next song', () async {
      final player = FakePlayer(['a', 'b'])
        ..failing.add('a')
        ..kinds['a'] = LoadFailureKind.slow;
      final recovery = build(player);

      await recovery.onLoadFailed('timeout');
      expect(player.retries, 1);
      expect(player.currentKey, 'b');
      expect(recovery.slowFailuresInARow, 1);
      expect(recovery.failuresInARow, 0);
      expect(toasts.map((t) => t.kind), [
        RecoveryMessageKind.retrying,
        RecoveryMessageKind.skipped,
      ]);
    });

    test('the owner\'s TV: songs timing out one after the other no longer '
        'stop the queue in 22 seconds', () async {
      final songs = [for (var i = 0; i < 40; i++) 's$i'];
      final player = FakePlayer(songs)..failing.addAll(songs);
      for (final song in songs) {
        player.kinds[song] = LoadFailureKind.slow;
      }
      final recovery = build(player);
      final start = now;

      await recovery.onLoadFailed('timeout');

      expect(player.stopped, isTrue);
      expect(toasts.last.kind, RecoveryMessageKind.stoppedSlow);
      // Each song had a second try, and the queue went on well past the
      // old 5 songs.
      expect(player.skips, greaterThanOrEqualTo(8));
      expect(player.retries, player.skips + 1);
      expect(
        now.difference(start),
        greaterThanOrEqualTo(const Duration(seconds: 60)),
      );
      // Only one « Nouvel essai… » for the whole streak.
      expect(
        toasts.where((t) => t.kind == RecoveryMessageKind.retrying),
        hasLength(1),
      );
    });

    test('unplayable songs still stop after 5, with short pauses between '
        'them', () async {
      final songs = [for (var i = 0; i < 10; i++) 's$i'];
      final player = FakePlayer(songs)..failing.addAll(songs);
      final recovery = build(player);

      await recovery.onLoadFailed('unavailable');

      expect(player.stopped, isTrue);
      expect(player.skips, 4);
      expect(player.retries, 0);
      expect(toasts.last.kind, RecoveryMessageKind.stopped);
      expect(waits, const [
        Duration(seconds: 1),
        Duration(seconds: 2),
        Duration(seconds: 3),
      ]);
    });

    test('pauses grow between songs given up in a row', () {
      Duration pause(int n, bool transient) =>
          PlaybackRecovery.pauseBeforeNext(n, transient: transient);
      expect(pause(1, true), Duration.zero);
      expect(pause(2, true), const Duration(seconds: 2));
      expect(pause(5, true), const Duration(seconds: 15));
      expect(pause(9, true), const Duration(seconds: 15));
      expect(pause(1, false), Duration.zero);
      expect(pause(2, false), const Duration(seconds: 1));
      expect(pause(8, false), const Duration(seconds: 3));
    });

    test('a song played long enough clears the slow streak too', () async {
      final player = FakePlayer(['a', 'b', 'c'])
        ..failing.add('a')
        ..kinds['a'] = LoadFailureKind.network;
      final recovery = build(player);

      await recovery.onLoadFailed('socket');
      expect(recovery.slowFailuresInARow, 1);
      recovery.onProgress(const Duration(seconds: 20));
      expect(recovery.slowFailuresInARow, 0);
    });

    test(
      'the user moving on during the pause cancels the second try',
      () async {
        final player = FakePlayer(['a', 'b'])
          ..failing.add('a')
          ..kinds['a'] = LoadFailureKind.slow;
        final recovery = PlaybackRecovery(
          player,
          notify: toasts.add,
          clock: () => now,
          wait: (_) async => player.index = 1,
        );
        player.recovery = recovery;

        expect(await recovery.onLoadFailed('timeout'), RecoveryOutcome.ignored);
        expect(player.retries, 0);
        expect(player.currentKey, 'b');
      },
    );

    test('logs carry no song key', () async {
      final player = FakePlayer(['secret-id', 'other'])
        ..failing.add('secret-id')
        ..kinds['secret-id'] = LoadFailureKind.slow;
      final recovery = build(player);

      await recovery.onLoadFailed('timeout');
      await recovery.onPlaybackError('403');
      expect(logs, isNotEmpty);
      expect(logs.join('\n'), isNot(contains('secret-id')));
      expect(logs.join('\n'), contains('kind=slow'));
    });
  });
}

/// One song, repeat all: skipping lands on the same song.
class _RepeatOne extends FakePlayer {
  _RepeatOne() : super(['only']);

  @override
  bool get canSkip => true;

  @override
  Future<void> skipToNext() async => skips++;
}

/// A reload that waits until the test lets it finish.
class _SlowReload extends FakePlayer {
  _SlowReload() : super(['a', 'b']);

  final _done = <void Function(bool)>[];

  void finish(bool ok) => _done.removeAt(0)(ok);

  @override
  Future<bool> reloadWithFreshStream(Duration position) {
    final completer = Completer<bool>();
    _done.add(completer.complete);
    return completer.future;
  }
}
