import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/lecteur/gain_ramp.dart';
import 'package:musify/ongaku/lecteur/smart_sleep.dart';

/// A player gain and a clock the test moves by hand.
class _Rig {
  _Rig([this.gain = 0.8]);

  double gain;
  final writes = <double>[];
  final saved = <double?>[];
  DateTime now = DateTime(2026, 12, 9, 22);

  late final control = OndeaGainControl(
    read: () => gain,
    write: (v) {
      gain = v;
      writes.add(v);
    },
    now: () => now,
    persist: saved.add,
  );

  void advance(int ms) {
    now = now.add(Duration(milliseconds: ms));
    control.tick();
  }
}

void main() {
  group('OndeaGainRamp', () {
    test('steps go down smoothly, without jumps, and end on the target', () {
      final steps = OndeaGainRamp.steps(
        from: 1,
        to: 0,
        over: const Duration(milliseconds: 250),
        step: const Duration(milliseconds: 25),
      );
      expect(steps.first, 1);
      expect(steps.last, 0);
      expect(steps.length, 11);
      for (var i = 1; i < steps.length; i++) {
        expect(steps[i], lessThanOrEqualTo(steps[i - 1]));
        expect(steps[i - 1] - steps[i], lessThan(0.2));
      }
      // Soft start: the first step is smaller than the middle one.
      expect(steps[0] - steps[1], lessThan(steps[5] - steps[6]));
    });

    test('finish goes straight to the target; set stops the ramp', () {
      final t0 = DateTime(2026);
      final ramp = OndeaGainRamp()
        ..start(to: 0, over: const Duration(seconds: 1), now: t0);
      expect(ramp.running, isTrue);
      ramp.tick(t0.add(const Duration(milliseconds: 500)));
      expect(ramp.level, closeTo(0.5, 0.001));
      ramp.finish();
      expect(ramp.running, isFalse);
      expect(ramp.level, 0);
      ramp.set(0.3);
      expect(ramp.level, 0.3);
      expect(ramp.target, 0.3);
    });

    test('a zero length or no change ends at once; bad values clamp', () {
      final ramp = OndeaGainRamp(2)
        ..start(to: -1, over: Duration.zero, now: DateTime(2026));
      expect(ramp.running, isFalse);
      expect(ramp.level, 0);
      expect(OndeaGainRamp(double.nan).level, 1);
    });
  });

  group('OndeaGainControl', () {
    test('fade out then restore gives back the exact gain', () {
      final rig = _Rig(0.73);
      rig.control.fadeOut(const Duration(milliseconds: 250));
      expect(rig.saved, [0.73]);
      rig.advance(125);
      expect(rig.gain, closeTo(0.73 * 0.5, 0.001));
      rig.advance(150);
      expect(rig.gain, 0);
      expect(rig.control.rampRunning, isFalse);
      // The pause happens here, then the gain comes back.
      rig.control.cancelRamp();
      expect(rig.gain, 0.73);
      expect(rig.control.resting, isNull);
      expect(rig.saved.last, isNull);
    });

    test('fade in from silence ends on the gain the user had', () {
      final rig = _Rig(0.6);
      rig.control.fadeIn(const Duration(milliseconds: 250), fromSilence: true);
      expect(rig.gain, 0);
      rig.advance(100);
      expect(rig.gain, greaterThan(0));
      expect(rig.gain, lessThan(0.6));
      rig.advance(200);
      expect(rig.gain, 0.6);
      expect(rig.control.resting, isNull);
    });

    test('quick play/pause taps never leave the gain low', () {
      final rig = _Rig(0.9);
      for (var i = 0; i < 5; i++) {
        final token = rig.control.fadeOut(const Duration(milliseconds: 250));
        rig.advance(60);
        // Play pressed during the fade: cancelled, the pause is dropped.
        rig.control.cancelRamp();
        expect(rig.control.generation, isNot(token));
        expect(rig.gain, 0.9);
        rig.control.fadeIn(
          const Duration(milliseconds: 250),
          fromSilence: true,
        );
        rig.advance(40);
      }
      rig.control.cancelRamp();
      expect(rig.gain, 0.9);
      expect(rig.control.resting, isNull);
    });

    test('a fade in cut by a pause goes back to the full gain', () {
      final rig = _Rig(0.5);
      rig.control.fadeIn(const Duration(milliseconds: 250), fromSilence: true);
      rig.advance(50);
      rig.control.cancelRamp();
      expect(rig.gain, 0.5);
    });

    test('sleep level multiplies the gain and restore gives it back', () {
      final rig = _Rig();
      rig.control.setSleepLevel(0.5);
      expect(rig.gain, closeTo(0.4, 0.0001));
      rig.control.setSleepLevel(0.25);
      expect(rig.gain, closeTo(0.2, 0.0001));
      rig.control.restore();
      expect(rig.gain, 0.8);
      expect(rig.control.resting, isNull);
    });

    test('restore during a pause fade lets the fade finish', () {
      final rig = _Rig(1);
      rig.control.setSleepLevel(0.5);
      final token = rig.control.fadeOut(const Duration(milliseconds: 250));
      rig.control.restore();
      expect(rig.control.generation, token);
      expect(rig.control.rampRunning, isTrue);
      rig.advance(300);
      expect(rig.gain, 0);
      rig.control.cancelRamp();
      expect(rig.gain, 1);
    });

    test('reset puts everything back at once', () {
      final rig = _Rig(0.7);
      rig.control.setSleepLevel(0.3);
      rig.control.fadeOut(const Duration(seconds: 1));
      rig.advance(500);
      rig.control.reset();
      expect(rig.gain, 0.7);
      expect(rig.control.rampRunning, isFalse);
      expect(rig.control.sleepLevel, 1);
    });

    test('a full sleep level without any fade writes nothing', () {
      final rig = _Rig(0.7);
      rig.control.setSleepLevel(1);
      expect(rig.writes, isEmpty);
      expect(rig.saved, isEmpty);
    });
  });

  group('OndeaSleepPlan', () {
    test('a timer fades over its last 20 seconds', () {
      final end = DateTime(2026, 12, 9, 23);
      expect(
        OndeaSleepPlan.timerLevel(
          end,
          end.subtract(const Duration(minutes: 1)),
        ),
        1,
      );
      expect(
        OndeaSleepPlan.timerLevel(
          end,
          end.subtract(const Duration(seconds: 20)),
        ),
        1,
      );
      expect(
        OndeaSleepPlan.timerLevel(
          end,
          end.subtract(const Duration(seconds: 10)),
        ),
        closeTo(0.5, 0.001),
      );
      expect(OndeaSleepPlan.timerLevel(end, end), 0);
      expect(
        OndeaSleepPlan.timerLevel(end, end.add(const Duration(seconds: 1))),
        0,
      );
    });

    test('the end of a song fades over its last seconds', () {
      const length = Duration(minutes: 3);
      expect(
        OndeaSleepPlan.songLevel(
          position: const Duration(minutes: 2),
          length: length,
        ),
        1,
      );
      expect(
        OndeaSleepPlan.songLevel(
          position: length - const Duration(seconds: 5),
          length: length,
        ),
        closeTo(0.5, 0.001),
      );
      // At double speed, 10 s of song are 5 s of real time.
      expect(
        OndeaSleepPlan.songLevel(
          position: length - const Duration(seconds: 10),
          length: length,
          speed: 2,
        ),
        closeTo(0.5, 0.001),
      );
      expect(
        OndeaSleepPlan.songFade(const Duration(seconds: 20)),
        const Duration(seconds: 5),
      );
      expect(
        OndeaSleepPlan.songLevel(
          position: Duration.zero,
          length: Duration.zero,
        ),
        1,
      );
    });

    test('the last song of a list ignores songs added by autoplay', () {
      final queue = <Map>[
        {'ytid': 'a'},
        {'ytid': 'b'},
        {'ytid': 'c', 'isAutoPicked': true},
      ];
      expect(OndeaSleepPlan.isLastOfList(queue, 0), isFalse);
      expect(OndeaSleepPlan.isLastOfList(queue, 1), isTrue);
      expect(OndeaSleepPlan.isLastOfList(queue, 2), isTrue);
      expect(OndeaSleepPlan.isLastOfList(const [], 0), isTrue);
    });

    test('time left reads short', () {
      expect(OndeaSleepPlan.shortLeft(const Duration(seconds: 45)), '45 s');
      expect(OndeaSleepPlan.shortLeft(const Duration(seconds: 61)), '2 min');
      expect(OndeaSleepPlan.shortLeft(const Duration(minutes: 30)), '30 min');
      expect(OndeaSleepPlan.shortLeft(Duration.zero), '0 s');
    });
  });
}
