import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/dj/beat_analysis.dart';
import 'package:musify/ongaku/dj/dj_engine.dart';
import 'package:musify/ongaku/dj/dj_plan.dart';

BeatGrid grid(
  double bpm, {
  double down = 0,
  double conf = 0.9,
  int from = 0,
  int to = 30000,
}) => BeatGrid(
  bpm: bpm,
  beatMs: down,
  downbeatMs: down,
  confidence: conf,
  fromMs: from,
  toMs: to,
);

const ms = Duration(milliseconds: 1);

/// The end of a 200 s song at 120 BPM, measured from 170 s, its music
/// ending at 198 s.
DjSong outgoing({
  double bpm = 120,
  double conf = 0.9,
  Duration? fadeOutFrom,
  Duration length = const Duration(seconds: 200),
}) => DjSong(
  length: length,
  grid: grid(
    bpm,
    down: length.inMilliseconds - 29750,
    conf: conf,
    from: length.inMilliseconds - 30000,
    to: length.inMilliseconds,
  ),
  musicEnd: length - const Duration(seconds: 2),
  fadeOutFrom: fadeOutFrom,
);

DjSong incoming({
  double bpm = 120,
  double conf = 0.9,
  double down = 9200,
  Duration? start = const Duration(milliseconds: 1200),
}) => DjSong(
  length: const Duration(minutes: 3),
  grid: grid(bpm, down: down, conf: conf),
  musicStart: start,
);

void main() {
  group('compatibility', () {
    test('close tempos are stretched', () {
      final (_, rate) = djMatchTempo(grid(128), grid(124))!;
      expect(rate, closeTo(128 / 124, 1e-9));
    });

    test('half and double tempo match', () {
      final (seen, rate) = djMatchTempo(grid(128), grid(64))!;
      expect(seen.bpm, 128);
      expect(rate, 1.0);
      expect(djMatchTempo(grid(87), grid(170))!.$2, closeTo(87 / 85, 1e-9));
    });

    test('tempos 8 % apart or more are not', () {
      expect(djMatchTempo(grid(128), grid(150)), isNull);
      expect(djMatchTempo(grid(120), grid(111)), isNull);
      expect(djMatchTempo(grid(120), grid(112)), isNotNull);
    });

    test('a tiny difference is not stretched', () {
      expect(djMatchTempo(grid(120), grid(120.05))!.$2, 1.0);
    });

    test('refusals', () {
      expect(
        planDjTransition(
          const DjSong(length: Duration(minutes: 3)),
          incoming(),
        ).refusal,
        DjRefusal.unknown,
      );
      expect(
        planDjTransition(outgoing(conf: 0.3), incoming()).refusal,
        DjRefusal.noBeat,
      );
      expect(
        planDjTransition(outgoing(), incoming(bpm: 100)).refusal,
        DjRefusal.tempo,
      );
      // Its music ends long before the part measured (a hidden track
      // after a long silence): the mix would be off the beats measured.
      expect(
        planDjTransition(
          DjSong(
            length: const Duration(seconds: 200),
            grid: grid(120, down: 170250, from: 170000, to: 200000),
            musicEnd: const Duration(seconds: 120),
          ),
          incoming(),
        ).refusal,
        DjRefusal.room,
      );
    });
  });

  group('timeline', () {
    test('16 beats on the last bars before the music ends', () {
      final t = planDjTransition(outgoing(), incoming()).transition!;
      expect(t.beats, 16);
      expect(t.rate, 1.0);
      expect(t.outBeat, const Duration(milliseconds: 500));
      // On a downbeat of the outgoing song.
      expect((t.outAlign.inMilliseconds - 170250) % 2000, 0);
      // Over before its music ends, less than a bar before.
      expect(t.mixEnd, lessThanOrEqualTo(const Duration(seconds: 198)));
      expect(
        t.mixEnd,
        greaterThan(const Duration(seconds: 198) - const Duration(seconds: 2)),
      );
      // The incoming song: its first downbeat right at its first sound.
      expect(t.inAlign, const Duration(milliseconds: 1200));
      expect(t.preroll, 0);
      expect(t.fadeAt, t.outAlign);
      expect(t.inStart, t.inAlign);
      expect(t.swapAt, t.outAlign + const Duration(seconds: 4));
    });

    test('a pickup before the first downbeat plays in time', () {
      final t = planDjTransition(
        outgoing(),
        incoming(start: const Duration(milliseconds: 300)),
      ).transition!;
      expect(t.inAlign, const Duration(milliseconds: 1200));
      expect(t.preroll, 1);
      expect(t.inStart, const Duration(milliseconds: 700));
      expect(t.fadeAt, t.outAlign - const Duration(milliseconds: 500));
    });

    test('the incoming song is stretched to the outgoing tempo', () {
      final t = planDjTransition(
        outgoing(bpm: 126),
        incoming(bpm: 122, down: 500, start: Duration.zero),
      ).transition!;
      expect(t.rate, closeTo(126 / 122, 1e-9));
      expect(t.inBeat.inMicroseconds, closeTo(60000000 / 122, 2));
      // Where the incoming song should be follows the rate.
      expect(
        t.expectedIn(t.outAlign + const Duration(seconds: 2)),
        t.inAlign + const Duration(seconds: 2) * t.rate,
      );
    });

    test('slow songs mix over 8 beats', () {
      final t = planDjTransition(
        outgoing(bpm: 62),
        incoming(bpm: 61, down: 0, start: Duration.zero),
      ).transition!;
      expect(t.beats, 8);
    });

    test('a song that fades out: the mix is over early in its fade', () {
      final t = planDjTransition(
        outgoing(fadeOutFrom: const Duration(seconds: 186)),
        incoming(),
      ).transition!;
      // 186 s + 8 beats (4 s) = 190 s at most.
      expect(t.mixEnd, lessThanOrEqualTo(const Duration(seconds: 190)));
    });

    test('volume, bass and speed curves', () {
      const t = DjTransition(
        rate: 1.04,
        beats: 16,
        preroll: 2,
        outAlign: Duration(seconds: 100),
        inAlign: Duration(seconds: 1),
        outBeat: Duration(milliseconds: 500),
      );
      expect(t.incomingVolume(-2, bassSwap: true), 0);
      expect(t.incomingVolume(8, bassSwap: true), 1);
      expect(t.incomingVolume(7.9, bassSwap: false), lessThanOrEqualTo(0.7));
      expect(t.incomingVolume(9, bassSwap: false), 1);
      expect(t.outgoingVolume(0), 1);
      expect(t.outgoingVolume(8), 1);
      expect(t.outgoingVolume(16), closeTo(0, 1e-9));
      for (var b = -2.0; b <= 16; b += 0.25) {
        final v = t.incomingVolume(b, bassSwap: false);
        expect(v, inInclusiveRange(0, 1));
        expect(t.outgoingVolume(b), inInclusiveRange(0, 1));
        // The two together never leave a hole.
        expect(v + t.outgoingVolume(b), greaterThanOrEqualTo(0.99));
      }
      expect(t.incomingBassCut(7), djBassCut);
      expect(t.incomingBassCut(8), 0);
      expect(t.outgoingBassCut(7), 0);
      expect(t.outgoingBassCut(8), djBassCut);
      expect(t.speedAt(0), 1.04);
      expect(t.speedAt(16), 1.04);
      expect(t.speedAt(24), closeTo(1, 1e-9));
      var last = 1.04;
      for (var b = 16.0; b <= 26; b += 0.5) {
        final s = t.speedAt(b);
        expect(s, lessThanOrEqualTo(last + 1e-12));
        last = s;
      }
    });
  });

  group('off for', () {
    bool off(String title, {String? id, Duration? length, bool live = false}) =>
        djExcluded(
          id: id ?? 'abc',
          title: title,
          length: length ?? const Duration(minutes: 3),
          isLive: live,
        );

    test('live recordings, classical, speech, radios, podcasts', () {
      expect(off('Song (Live at Wembley)'), isTrue);
      expect(off('Song - Live'), isTrue);
      expect(off('Song [En concert]'), isTrue);
      expect(off('Symphony No. 5 in C minor, Op. 67'), isTrue);
      expect(off('Prélude in E minor'), isTrue);
      expect(off('Episode 12: interview'), isTrue);
      expect(off('Épisode 3 : la suite'), isTrue);
      expect(off('Talk'), isFalse);
      expect(off('Any', live: true), isTrue);
      expect(off('Any', id: 'src:podcast:123'), isTrue);
      expect(off('Long mix', length: const Duration(minutes: 40)), isTrue);
      expect(off('Jingle', length: const Duration(seconds: 30)), isTrue);
    });

    test('ordinary songs stay in', () {
      expect(off('Live Forever'), isFalse);
      expect(off('Alive'), isFalse);
      expect(off('One More Time'), isFalse);
      expect(off('Song', id: 'src:jellyfin:1'), isFalse);
    });
  });

  group('the mix on a fake pair of players', () {
    const t = DjTransition(
      rate: 1.03,
      beats: 16,
      preroll: 1,
      outAlign: Duration(seconds: 180),
      inAlign: Duration(milliseconds: 1000),
      outBeat: Duration(milliseconds: 500),
    );

    test('lines the beats up, mixes, and returns to speed', () async {
      final clock = FakeClock();
      final out = FakeDeck(clock, at: const Duration(seconds: 175));
      final into = FakeDeck(clock, at: const Duration(seconds: 8));
      final progress = <double>[];
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 0.9,
        speed: 1,
        clock: clock,
        onProgress: progress.add,
      );
      final outcome = await run.run();
      expect(outcome, DjOutcome.mixed);
      expect(run.seeks, 1);
      expect(run.worstLockedError, lessThan(30));
      // Muted until it starts, full at the end; the other one silent.
      expect(into.volumes.first, 0);
      expect(into.volume, 0.9);
      expect(out.volume, 0);
      // Stretched during the mix, back to the user's speed after.
      expect(into.speeds.any((s) => (s - 1.03).abs() < 0.003), isTrue);
      expect(into.speed, 1);
      expect(progress.last, 1);
      // The whole mix happened on the beats.
      expect(out.position, greaterThanOrEqualTo(t.mixEnd));
      expect(into.bass, isEmpty);
    });

    test('a slow seek is measured and corrected', () async {
      final clock = FakeClock();
      final out = FakeDeck(clock, at: const Duration(seconds: 175));
      final into = FakeDeck(
        clock,
        at: const Duration(seconds: 8),
        seekDelay: const Duration(milliseconds: 700),
      );
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 1,
        speed: 1,
        clock: clock,
      );
      expect(await run.run(), DjOutcome.mixed);
      expect(run.seeks, 2);
      expect(run.worstLockedError, lessThan(30));
    });

    test('a residual offset is closed by nudging the speed', () async {
      final clock = FakeClock();
      final out = FakeDeck(clock, at: const Duration(seconds: 175));
      // Seeks land 70 ms off, one way then the other: within the seek
      // tolerance, closed by the phase lock before the downbeat.
      final into = FakeDeck(
        clock,
        at: const Duration(seconds: 8),
        seekError: const Duration(milliseconds: 70),
        randomSeek: true,
      );
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 1,
        speed: 1,
        clock: clock,
      );
      expect(await run.run(), DjOutcome.mixed);
      expect(run.worstLockedError, lessThan(30));
      expect(into.speeds.any((s) => (s - 1.03).abs() > 0.005), isTrue);
    });

    test('the user speed is kept around the stretch', () async {
      final clock = FakeClock();
      final out = FakeDeck(
        clock,
        at: const Duration(seconds: 175),
        speed: 1.25,
      );
      final into = FakeDeck(clock, at: const Duration(seconds: 8), speed: 1.25);
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 1,
        speed: 1.25,
        clock: clock,
      );
      expect(await run.run(), DjOutcome.mixed);
      expect(into.speeds.any((s) => (s - 1.25 * 1.03).abs() < 0.004), isTrue);
      expect(into.speed, 1.25);
    });

    test('bass swap in the middle when both players can', () async {
      final clock = FakeClock();
      final out = FakeDeck(clock, at: const Duration(seconds: 175), eq: true);
      final into = FakeDeck(clock, at: const Duration(seconds: 8), eq: true);
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 1,
        speed: 1,
        clock: clock,
      );
      expect(await run.run(), DjOutcome.mixed);
      expect(into.bass, [djBassCut, 0]);
      expect(out.bass, [djBassCut]);
      // The swap happened at the middle of the mix.
      expect(out.bassAt.single, greaterThanOrEqualTo(t.swapAt));
      expect(
        out.bassAt.single,
        lessThan(t.swapAt + const Duration(milliseconds: 100)),
      );
    });

    test('seeks that never land: a plain crossfade at normal speed', () async {
      final clock = FakeClock();
      final out = FakeDeck(clock, at: const Duration(seconds: 175));
      final into = FakeDeck(
        clock,
        at: const Duration(seconds: 8),
        seekError: const Duration(milliseconds: 600),
        randomSeek: true,
      );
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 1,
        speed: 1,
        clock: clock,
      );
      expect(await run.run(), DjOutcome.unsynced);
      expect(run.seeks, 3);
      expect(into.speed, 1);
      expect(into.volume, 1);
      expect(out.volume, 0);
    });

    test('the next song not ready: nothing touched', () async {
      final clock = FakeClock();
      final out = FakeDeck(clock, at: const Duration(seconds: 175));
      final into = FakeDeck(clock, at: Duration.zero)..ready = false;
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 1,
        speed: 1,
        clock: clock,
      );
      expect(await run.run(), DjOutcome.notReady);
      expect(into.volumes, isEmpty);
      expect(into.speeds, isEmpty);
    });

    test('paused during the mix: speed and bass back at once', () async {
      final clock = FakeClock();
      final out = FakeDeck(clock, at: const Duration(seconds: 175), eq: true);
      final into = FakeDeck(clock, at: const Duration(seconds: 8), eq: true);
      final run = DjMixRun(
        out: out,
        into: into,
        plan: t,
        volume: 0.8,
        speed: 1,
        clock: clock,
        cancelled: () => out.position > t.outAlign + const Duration(seconds: 1),
      );
      expect(await run.run(), DjOutcome.cancelled);
      expect(into.speed, 1);
      expect(into.bass.last, 0);
      expect(into.volume, 0.8);
    });
  });
}

class FakeClock implements DjClock {
  Duration now = Duration.zero;

  @override
  Future<void> sleep(Duration duration) async {
    now += duration;
  }
}

/// A player whose position follows the fake clock and its speed; a seek
/// takes [seekDelay] (during which it does not move) and lands [seekError]
/// away from where it was asked.
class FakeDeck implements DjDeck {
  FakeDeck(
    this.clock, {
    required Duration at,
    this.speed = 1,
    this.seekDelay = const Duration(milliseconds: 250),
    this.seekError = Duration.zero,
    this.randomSeek = false,
    this.eq = false,
  }) : _anchor = at,
       _since = clock.now;

  final FakeClock clock;
  final Duration seekDelay;
  final Duration seekError;
  final bool randomSeek;
  final bool eq;
  bool _flip = false;

  Duration _anchor;
  Duration _since;
  bool ready = true;

  @override
  double speed;

  double volume = 1;
  final volumes = <double>[];
  final speeds = <double>[];
  final bass = <double>[];
  final bassAt = <Duration>[];

  @override
  Duration get position {
    final elapsed = clock.now - _since;
    if (elapsed < Duration.zero) return _anchor;
    return _anchor + elapsed * speed;
  }

  @override
  bool get running => ready && clock.now >= _since;

  @override
  bool get completed => false;

  @override
  Future<void> setVolume(double v) async {
    volume = v;
    volumes.add(v);
  }

  @override
  Future<void> setSpeed(double s) async {
    _anchor = position;
    _since = clock.now > _since ? clock.now : _since;
    speed = s;
    speeds.add(s);
  }

  @override
  Future<void> seek(Duration to) async {
    var error = seekError;
    if (randomSeek) {
      error = seekError * (_flip ? -1 : 1);
      _flip = !_flip;
    }
    _anchor = to + error;
    _since = clock.now + seekDelay;
  }

  @override
  bool get canCutBass => eq;

  @override
  Future<void> setBassCut(double db) async {
    bass.add(db);
    bassAt.add(position);
  }
}
