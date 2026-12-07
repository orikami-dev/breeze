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
}

void main() {
  late DateTime now;
  late List<RecoveryMessage> toasts;
  late List<String> logs;

  PlaybackRecovery build(FakePlayer player, {int max = 4}) {
    final recovery = PlaybackRecovery(
      player,
      notify: toasts.add,
      log: (message, [error]) => logs.add(message),
      clock: () => now,
      maxFailuresInARow: max,
    );
    player.recovery = recovery;
    return recovery;
  }

  setUp(() {
    now = DateTime(2026, 12, 7, 20);
    toasts = [];
    logs = [];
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
