import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/ensemble/clock_sync.dart';
import 'package:musify/ongaku/ensemble/ensemble_player.dart';
import 'package:musify/ongaku/ensemble/guest_sync.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

/// A player on a simulated clock: loads in [loadMs], lands [seekLagMs]
/// late after a seek (the stream buffers), drifts by [skewPpm].
class FakePlayer implements EnsemblePlayer {
  FakePlayer(this.now, {this.loadMs = 900, this.seekLagMs = 220});

  final int Function() now; // ms
  final int loadMs;
  final int seekLagMs;
  double skewPpm = 0;

  Map? song;
  bool _playing = false;
  int _readyAt = 0;
  double _posMs = 0;
  int _lastMs = 0;
  double _speed = 1;
  int seeks = 0;
  int loads = 0;
  final List<double> speeds = [];

  void advance() {
    final t = now();
    if (_playing && t > _readyAt) {
      final from = _lastMs > _readyAt ? _lastMs : _readyAt;
      _posMs += (t - from) * _speed * (1 + skewPpm / 1e6);
    }
    _lastMs = t;
  }

  @override
  Map? get currentSong => song;
  @override
  List<Map> get upcoming => const [];
  @override
  bool get playing => _playing;
  @override
  bool get ready => now() >= _readyAt;
  @override
  Duration get position {
    advance();
    return Duration(microseconds: (_posMs * 1000).round());
  }

  @override
  double get speed => _speed;
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> play() async {
    advance();
    _playing = true;
  }

  @override
  Future<void> pause() async {
    advance();
    _playing = false;
  }

  @override
  Future<void> seek(Duration position) async {
    advance();
    seeks++;
    _posMs = position.inMicroseconds / 1000;
    _readyAt = now() + seekLagMs;
  }

  @override
  Future<void> setSpeed(double speed) async {
    advance();
    _speed = speed;
    speeds.add(speed);
  }

  @override
  Future<void> next() async {}
  @override
  Future<void> previous() async {}
  @override
  Future<void> playQueue(List<Map> songs) async {
    advance();
    loads++;
    song = songs.first;
    _posMs = 0;
    _playing = true;
    _readyAt = now() + loadMs;
  }

  @override
  Future<void> insertAfter(Map song, Set<String> after) async {}
  @override
  Future<void> removeUpcoming(String songId) async {}
  @override
  EnsembleQueueSnapshot? snapshot() => null;
  @override
  Future<void> restore(EnsembleQueueSnapshot snapshot) async {}
}

const song = EnsembleSong(id: 'dQw4w9WgXcQ', title: 'Song');
const other = EnsembleSong(id: 'aaaaaaaaaaa', title: 'Other');

void main() {
  // Guest clock in µs; the host's clock is 7.3 s ahead.
  var guestUs = 5000000;
  const offsetUs = 7300000;
  int hostUs() => guestUs + offsetUs;

  late FakePlayer player;
  late ClockSync clock;
  late GuestSync sync;

  setUp(() {
    guestUs = 5000000;
    player = FakePlayer(() => guestUs ~/ 1000);
    clock = ClockSync();
    for (var i = 0; i < 6; i++) {
      final t0 = guestUs + i * 1000;
      clock.add(
        ClockSample(
          t0,
          t0 + offsetUs + 1500,
          t0 + offsetUs + 1600,
          t0 + 3000 + (i.isEven ? 400 : 0),
        ),
      );
    }
    sync = GuestSync(player: player, clock: clock, nowUs: () => guestUs);
  });

  double hostPositionMs(int startHostUs, int startPos) =>
      startPos + (hostUs() - startHostUs) / 1000;

  Future<List<double>> run(
    int ms, {
    int startHostUs = 0,
    int startPos = 0,
  }) async {
    final gaps = <double>[];
    for (var t = 0; t < ms; t += 250) {
      guestUs += 250000;
      await sync.tick();
      if (player.playing && player.ready && player.song?['ytid'] == song.id) {
        gaps.add(
          player.position.inMicroseconds / 1000 -
              hostPositionMs(startHostUs, startPos),
        );
      }
    }
    return gaps;
  }

  test('joins mid-song and settles under 80 ms', () async {
    final start = hostUs();
    await sync.onState(
      StateMessage(
        seq: 1,
        song: song,
        playing: true,
        positionMs: 42000,
        atUs: start,
      ),
    );
    expect(player.loads, 1);
    final gaps = await run(20000, startHostUs: start, startPos: 42000);
    final settled = gaps.sublist(gaps.length - 20);
    for (final gap in settled) {
      expect(gap.abs(), lessThan(80), reason: '$settled');
    }
    // One seek to catch up, perhaps a second one once the lag is learnt.
    expect(player.seeks, inInclusiveRange(1, 3));
    expect(player.speed, closeTo(1, 0.04));
  });

  test('a slow quartz is followed by nudges, no seek', () async {
    final start = hostUs();
    await sync.onState(
      StateMessage(
        seq: 1,
        song: song,
        playing: true,
        positionMs: 0,
        atUs: start,
      ),
    );
    await run(15000, startHostUs: start);
    final seeks = player.seeks;
    player.skewPpm = -2000; // 0.2 % slow: 120 ms a minute
    final gaps = await run(60000, startHostUs: start);
    expect(player.seeks, seeks);
    expect(gaps.last.abs(), lessThan(80));
    expect(player.speeds.any((s) => s > 1), isTrue);
  });

  test('host pause, seek and next song are followed', () async {
    final start = hostUs();
    await sync.onState(
      StateMessage(
        seq: 1,
        song: song,
        playing: true,
        positionMs: 0,
        atUs: start,
      ),
    );
    await run(5000, startHostUs: start);
    await sync.onState(
      StateMessage(
        seq: 2,
        song: song,
        playing: false,
        positionMs: 90000,
        atUs: hostUs(),
      ),
    );
    expect(player.playing, isFalse);
    expect(player.position.inMilliseconds, 90000);
    final resume = hostUs();
    await sync.onState(
      StateMessage(
        seq: 3,
        song: song,
        playing: true,
        positionMs: 90000,
        atUs: resume,
      ),
    );
    expect(player.playing, isTrue);
    final gaps = await run(8000, startHostUs: resume, startPos: 90000);
    expect(gaps.last.abs(), lessThan(80));
    await sync.onState(
      StateMessage(
        seq: 4,
        song: other,
        playing: true,
        positionMs: 0,
        atUs: hostUs(),
      ),
    );
    expect(player.song!['ytid'], other.id);
    expect(player.loads, 2);
  });

  test('songs a guest cannot play are shown and paused', () async {
    await sync.onState(
      StateMessage(
        seq: 1,
        song: const EnsembleSong(id: 'local:/music/a.mp3', title: 'File'),
        playing: true,
        positionMs: 0,
        atUs: hostUs(),
      ),
    );
    expect(sync.unplayable.value!.title, 'File');
    expect(player.loads, 0);
    await sync.onState(
      StateMessage(
        seq: 2,
        song: song,
        playing: true,
        positionMs: 0,
        atUs: hostUs(),
      ),
    );
    expect(sync.unplayable.value, isNull);
    expect(player.loads, 1);
  });

  test('a local pause holds until the host changes song', () async {
    final start = hostUs();
    await sync.onState(
      StateMessage(
        seq: 1,
        song: song,
        playing: true,
        positionMs: 0,
        atUs: start,
      ),
    );
    await run(4000, startHostUs: start);
    await player.pause(); // the listener's own pause
    await run(2000, startHostUs: start);
    expect(sync.heldLocally.value, isTrue);
    expect(player.playing, isFalse);
    // The host goes on; this phone stays paused.
    await sync.onState(
      StateMessage(
        seq: 2,
        song: song,
        playing: true,
        positionMs: 6000,
        atUs: hostUs(),
      ),
    );
    expect(player.playing, isFalse);
    await sync.onState(
      StateMessage(
        seq: 3,
        song: other,
        playing: true,
        positionMs: 0,
        atUs: hostUs(),
      ),
    );
    expect(sync.heldLocally.value, isFalse);
    expect(player.song!['ytid'], other.id);
  });

  test('with control, a local pause goes to the host', () async {
    final sent = <EnsembleCommand>[];
    sync
      ..control = true
      ..forward = sent.add;
    final start = hostUs();
    await sync.onState(
      StateMessage(
        seq: 1,
        song: song,
        playing: true,
        positionMs: 0,
        atUs: start,
      ),
    );
    await run(4000, startHostUs: start);
    await player.pause();
    await run(500, startHostUs: start);
    expect(sent, [EnsembleCommand.pause]);
    expect(sync.heldLocally.value, isFalse);
  });

  test('insert index for party songs', () {
    expect(ensembleInsertIndex(['a', 'b', 'c'], 0, {}), 1);
    expect(
      ensembleInsertIndex(['a', 'p1', 'b', 'p2', 'c'], 0, {'p1', 'p2'}),
      4,
    );
    // A party song already played does not count.
    expect(ensembleInsertIndex(['p1', 'a', 'b'], 1, {'p1'}), 2);
    expect(ensembleInsertIndex([], -1, {}), 0);
  });
}
