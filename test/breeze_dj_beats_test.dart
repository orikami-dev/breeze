import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/dj/beat_analysis.dart';

/// Generated sound, 8 kHz mono: kicks, snares, hi-hats or plain clicks.
class Synth {
  Synth(this.seconds, {this.rate = 8000, int seed = 1})
    : samples = Float32List((seconds * 8000).round()),
      random = math.Random(seed);

  final double seconds;
  final int rate;
  final Float32List samples;
  final math.Random random;

  void kick(double at, {double gain = 0.8}) {
    final start = (at * rate).round();
    for (var i = 0; i < rate * 0.12; i++) {
      final j = start + i;
      if (j < 0 || j >= samples.length) continue;
      final t = i / rate;
      samples[j] += gain * math.exp(-t * 30) * math.sin(2 * math.pi * 60 * t);
    }
  }

  void noiseBurst(double at, {double gain = 0.4, double decay = 40}) {
    final start = (at * rate).round();
    for (var i = 0; i < rate * 0.1; i++) {
      final j = start + i;
      if (j < 0 || j >= samples.length) continue;
      final t = i / rate;
      samples[j] += gain * math.exp(-t * decay) * (random.nextDouble() * 2 - 1);
    }
  }

  void hat(double at) => noiseBurst(at, gain: 0.12, decay: 120);

  void click(double at) => noiseBurst(at, gain: 0.6, decay: 200);

  void noise(double gain) {
    for (var i = 0; i < samples.length; i++) {
      samples[i] += gain * (random.nextDouble() * 2 - 1);
    }
  }

  void pad(double gain) {
    for (var i = 0; i < samples.length; i++) {
      final t = i / rate;
      samples[i] +=
          gain *
          (math.sin(2 * math.pi * 220 * t) +
              0.5 * math.sin(2 * math.pi * 330 * t));
    }
  }

  BeatEnvelope envelope({int startMs = 0}) =>
      envelopeFromPcm(samples, rate, startMs: startMs);
}

/// A drum loop at [bpm]: kick on 1 and 3, snare on 2 and 4, hi-hats on
/// eighths; the first downbeat at [offset] seconds.
Synth drums(
  double bpm, {
  double offset = 0.3,
  double seconds = 30,
  double swing = 0.5,
  bool hats = true,
  double? until,
}) {
  final s = Synth(seconds);
  final beat = 60 / bpm;
  var k = 0;
  for (var t = offset; t < (until ?? seconds); t += beat, k++) {
    if (k % 4 == 0 || k % 4 == 2) s.kick(t, gain: k % 4 == 0 ? 0.9 : 0.6);
    if (k % 4 == 1 || k % 4 == 3) s.noiseBurst(t, gain: 0.7);
    if (hats) {
      s
        ..hat(t)
        ..hat(t + beat * swing);
    }
  }
  return s;
}

/// Distance (ms) of [ms] to the nearest beat of a grid of [period] ms
/// through [beat].
double phaseError(double ms, double beat, double period) {
  final d = (ms - beat) % period;
  return math.min(d, period - d);
}

void main() {
  group('tempo of click tracks', () {
    for (final bpm in [
      60.0,
      75.0,
      90.0,
      100.0,
      120.0,
      128.0,
      140.0,
      150.0,
      174.0,
      180.0,
    ]) {
      test('$bpm BPM', () {
        final s = Synth(30);
        for (var t = 0.25; t < 30; t += 60 / bpm) {
          s.click(t);
        }
        final grid = analyseBeats(s.envelope());
        expect(grid, isNotNull);
        expect(grid!.bpm, closeTo(bpm, bpm * 0.005), reason: '$grid');
        expect(
          phaseError(grid.beatMs, 250, 60000 / bpm),
          lessThan(15),
          reason: '$grid',
        );
        expect(grid.confidence, greaterThan(0.7));
      });
    }
  });

  group('drum loops', () {
    for (final bpm in [64.0, 96.0, 118.0, 124.0, 136.0, 160.0, 176.0]) {
      test('$bpm BPM: tempo, beats and downbeat', () {
        final grid = analyseBeats(drums(bpm).envelope());
        expect(grid, isNotNull);
        expect(grid!.bpm, closeTo(bpm, bpm * 0.005), reason: '$grid');
        final period = 60000 / bpm;
        expect(phaseError(grid.beatMs, 300, period), lessThan(15));
        // Downbeat: a multiple of four beats from the first kick.
        expect(
          phaseError(grid.downbeatMs, 300, period * 4),
          lessThan(15),
          reason: '$grid',
        );
        expect(grid.confidence, greaterThan(0.6));
      });
    }

    test('swing eighths keep the beat', () {
      final grid = analyseBeats(drums(100, swing: 2 / 3).envelope());
      expect(grid!.bpm, closeTo(100, 0.5), reason: '$grid');
    });

    test('a loud steady pad under the drums', () {
      final s = drums(122)..pad(0.15);
      final grid = analyseBeats(s.envelope());
      expect(grid!.bpm, closeTo(122, 0.6), reason: '$grid');
    });

    test('drums with noise still found, lower confidence', () {
      final clean = analyseBeats(drums(128).envelope())!;
      final s = drums(128)..noise(0.05);
      final grid = analyseBeats(s.envelope());
      expect(grid!.bpm, closeTo(128, 0.7), reason: '$grid');
      expect(grid.confidence, lessThanOrEqualTo(clean.confidence));
    });

    test('the end of a song: song time and downbeat on the last kick', () {
      // The last 30 s of a 3 min song: times count from 150 s. The song
      // ends on a downbeat (a last kick at 28.5 s), then rings out.
      final s = drums(120, offset: 0.5, until: 28.4)..kick(28.5);
      final grid = analyseBeats(
        s.envelope(startMs: 150000),
        edge: BeatEdge.tail,
      )!;
      expect(grid.bpm, closeTo(120, 0.6));
      expect(grid.fromMs, 150000);
      expect(phaseError(grid.downbeatMs, 150500, 2000), lessThan(15));
    });
  });

  group('no beat', () {
    test('silence', () {
      expect(analyseBeats(Synth(30).envelope()), isNull);
    });

    test('white noise', () {
      final s = Synth(30)..noise(0.3);
      final grid = analyseBeats(s.envelope());
      expect(grid == null || grid.confidence < 0.3, isTrue, reason: '$grid');
    });

    test('random hits (speech-like)', () {
      final s = Synth(30, seed: 7);
      final random = math.Random(3);
      for (var t = 0.2; t < 30; t += 0.12 + random.nextDouble() * 0.5) {
        s.noiseBurst(t, gain: 0.2 + random.nextDouble() * 0.3);
      }
      final grid = analyseBeats(s.envelope());
      expect(grid == null || grid.confidence < 0.3, isTrue, reason: '$grid');
    });

    test('a steady pad', () {
      final s = Synth(30)..pad(0.3);
      final grid = analyseBeats(s.envelope());
      expect(grid == null || grid.confidence < 0.3, isTrue, reason: '$grid');
    });

    test('too short', () {
      expect(analyseBeats(drums(120, seconds: 4).envelope()), isNull);
    });
  });

  test('envelope and grid survive a map round trip', () {
    final env = drums(120, seconds: 8).envelope(startMs: 1000);
    final back = BeatEnvelope.fromMap(env.toMap())!;
    expect(back.levels.length, env.levels.length);
    expect(back.low!.length, env.low!.length);
    expect(BeatEnvelope.fromMap({'startMs': 0, 'windowMs': 10}), isNull);
    expect(
      BeatEnvelope.fromMap({
        'startMs': 0,
        'windowMs': 10,
        'levels': [1, 'x'],
      }),
      isNull,
    );
    final grid = analyseBeats(drums(120).envelope())!;
    final again = BeatGrid.fromMap(grid.toMap())!;
    expect(again.bpm, grid.bpm);
    expect(again.downbeatMs, grid.downbeatMs);
    expect(BeatGrid.fromMap({'bpm': double.nan}), isNull);
    final message = analyseBeatsMessage({
      'envelope': drums(120).envelope().toMap(),
    });
    expect(message!['bpm'], closeTo(120, 0.6));
  });
}
