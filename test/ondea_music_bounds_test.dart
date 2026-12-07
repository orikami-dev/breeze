import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/sound/music_bounds.dart';

const _window = Duration(milliseconds: 50);

/// An envelope from [start], built from pieces of (seconds, level from,
/// level to) in dBFS.
AudioEnvelope envelope(Duration start, List<(double, double, double)> parts) {
  final levels = <double>[];
  for (final (seconds, from, to) in parts) {
    final n = (seconds * 1000 / _window.inMilliseconds).round();
    for (var i = 0; i < n; i++) {
      levels.add(from + (to - from) * (n == 1 ? 0 : i / (n - 1)));
    }
  }
  return AudioEnvelope(start: start, window: _window, levels: levels);
}

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  group('end of the music', () {
    test('a song that plays to the very end has no silent ending', () {
      final tail = envelope(s(200), [(30, -14, -12)]);
      expect(musicEndIn(tail, s(230)), isNull);
    });

    test('ten seconds of silence after the music are found', () {
      // Music until 3:40, then silence (digital, then a little hiss).
      final tail = envelope(s(210), [
        (20, -13, -13),
        (5, -120, -120),
        (5, -75, -75),
      ]);
      final end = musicEndIn(tail, s(240))!;
      expect(end, s(230));
    });

    test('a click in the silence does not count as music', () {
      final tail = envelope(s(210), [
        (20, -13, -13),
        (4, -120, -120),
        (0.1, -10, -10), // two windows
        (5.9, -120, -120),
      ]);
      expect(musicEndIn(tail, s(240)), s(230));
    });

    test('a fade-out ends where it becomes inaudible', () {
      // Full level, a 10 s fade from -12 to -60, then silence.
      final tail = envelope(s(200), [
        (10, -12, -12),
        (10, -12, -60),
        (10, -120, -120),
      ]);
      final end = musicEndIn(tail, s(230))!;
      // -42 dBFS (30 dB under the music) is reached 6.2 s into the fade.
      expect(end.inMilliseconds, closeTo(216300, 300));
      final fade = fadeOutStartIn(tail, end)!;
      // 10 dB under the music: about 2 s into the fade, plus the 1 s
      // average.
      expect(fade.inMilliseconds, closeTo(213000, 1200));
    });

    test('a quiet song is not mistaken for silence', () {
      // A soft piano piece around -38 dBFS that ends on a long note.
      final tail = envelope(s(100), [(30, -38, -36)]);
      expect(musicEndIn(tail, s(130)), isNull);
    });

    test('an all-silent tail means the music ended before it', () {
      final tail = envelope(s(300), [(30, -120, -120)]);
      expect(musicEndIn(tail, s(330)), s(300));
    });

    test('a song ending at full level has no fade-out', () {
      final tail = envelope(s(200), [(25, -12, -12), (5, -120, -120)]);
      final end = musicEndIn(tail, s(230))!;
      expect(fadeOutStartIn(tail, end), isNull);
    });
  });

  group('start of the music', () {
    test('a song that starts at once', () {
      final head = envelope(Duration.zero, [(12, -14, -12)]);
      expect(musicStartIn(head), isNull);
    });

    test('two seconds of silence before the first sound', () {
      final head = envelope(Duration.zero, [(2, -120, -120), (10, -14, -12)]);
      expect(musicStartIn(head), s(2));
    });

    test('a soft intro is music, not silence', () {
      final head = envelope(Duration.zero, [
        (0.5, -120, -120),
        (5, -36, -36),
        (6.5, -12, -12),
      ]);
      expect(musicStartIn(head), s(0.5));
    });
  });

  group('crossfade plan', () {
    test('without measures: the fade ends with the file', () {
      final plan = planCrossfade(
        length: s(200),
        fadeSeconds: 6,
        auto: false,
      );
      expect(plan.fadeAt, s(194));
      expect(plan.fadeEnd, s(200));
      expect(plan.nextStart, Duration.zero);
      expect(plan.seconds, 6);
    });

    test('a silent ending: the fade ends with the music', () {
      final plan = planCrossfade(
        length: s(240),
        fadeSeconds: 6,
        auto: false,
        current: MusicBounds(end: s(230)),
      );
      expect(plan.fadeAt, s(224));
      expect(plan.fadeEnd, s(230));
    });

    test('the next song starts on its first sound', () {
      final plan = planCrossfade(
        length: s(200),
        fadeSeconds: 6,
        auto: false,
        next: MusicBounds(start: s(2.5)),
      );
      expect(plan.nextStart, s(2.42));
    });

    test('a long silent intro is not skipped', () {
      final plan = planCrossfade(
        length: s(200),
        fadeSeconds: 6,
        auto: false,
        next: MusicBounds(start: s(11)),
      );
      expect(plan.nextStart, Duration.zero);
    });

    test('Auto starts on a natural fade-out', () {
      final bounds = MusicBounds(end: s(216), fadeOutFrom: s(206));
      final auto = planCrossfade(
        length: s(230),
        fadeSeconds: 6,
        auto: true,
        current: bounds,
      );
      expect(auto.fadeAt, s(206));
      expect(auto.fadeEnd, s(216));
      final fixed = planCrossfade(
        length: s(230),
        fadeSeconds: 6,
        auto: false,
        current: bounds,
      );
      expect(fixed.fadeAt, s(210));
    });

    test('a very long fade-out is not followed all the way', () {
      final plan = planCrossfade(
        length: s(300),
        fadeSeconds: 8,
        auto: true,
        current: MusicBounds(end: s(290), fadeOutFrom: s(260)),
      );
      expect(plan.fadeAt, s(282));
    });

    test('a measure that makes no sense keeps half the song', () {
      final plan = planCrossfade(
        length: s(200),
        fadeSeconds: 6,
        auto: false,
        current: MusicBounds(end: s(20)),
      );
      expect(plan.fadeEnd, s(100));
      expect(plan.fadeAt, s(100));
    });
  });

  test('envelopes from the native side are checked', () {
    expect(AudioEnvelope.fromMap(null), isNull);
    expect(AudioEnvelope.fromMap({'startMs': 0}), isNull);
    expect(
      AudioEnvelope.fromMap({
        'startMs': 1000,
        'windowMs': 0,
        'levels': [-10.0],
      }),
      isNull,
    );
    expect(
      AudioEnvelope.fromMap({
        'startMs': 1000,
        'windowMs': 50,
        'levels': ['x'],
      }),
      isNull,
    );
    final ok = AudioEnvelope.fromMap({
      'startMs': 1000,
      'windowMs': 50,
      'levels': [-10.0, -500.0, double.nan],
    });
    expect(ok, isNull); // NaN refused
    final good = AudioEnvelope.fromMap({
      'startMs': 1000,
      'windowMs': 50,
      'levels': [-10, -500.0],
    })!;
    expect(good.levels, [-10.0, -120.0]);
    expect(good.end, const Duration(milliseconds: 1100));
  });
}
