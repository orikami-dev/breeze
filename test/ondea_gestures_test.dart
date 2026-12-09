// Breeze 2.2: player gestures (double tap to like, shake to skip).

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/gestes/double_tap_like.dart';
import 'package:musify/ongaku/gestes/shake_detector.dart';
import 'package:musify/ongaku/gestes/shake_to_skip.dart';

Duration ms(int v) => Duration(milliseconds: v);

/// Feeds [d] with samples every 20 ms (50 Hz) from [values] (strength
/// along x), starting at [from]; counts the shakes.
int feed(ShakeDetector d, List<double> values, {int from = 0}) {
  var shakes = 0;
  for (var i = 0; i < values.length; i++) {
    if (d.add(values[i], 0, 0, ms(from + i * 20))) shakes++;
  }
  return shakes;
}

/// One stroke: 5 samples high then 5 low.
List<double> stroke(double peak) => [
  for (var i = 0; i < 5; i++) peak,
  for (var i = 0; i < 5; i++) 0,
];

void main() {
  group('shake detector', () {
    test('three strong strokes skip once', () {
      final d = ShakeDetector();
      expect(feed(d, [...stroke(30), ...stroke(-30), ...stroke(30)]), 1);
    });

    test('walking and running never skip', () {
      final d = ShakeDetector();
      // Two minutes of steps: about 2 Hz, peaks up to 12 m/s².
      final walk = [
        for (var i = 0; i < 6000; i++)
          12 * math.sin(i * 20 / 1000 * 2 * math.pi * 2),
      ];
      expect(feed(d, walk), 0);
      final run = [
        for (var i = 0; i < 6000; i++)
          18 * math.sin(i * 20 / 1000 * 2 * math.pi * 3),
      ];
      expect(feed(d, run), 0);
    });

    test('a single bump or two strokes are not a shake', () {
      final d = ShakeDetector();
      expect(feed(d, [...stroke(40), ...List<double>.filled(50, 0)]), 0);
      expect(feed(d, [...stroke(30), ...stroke(30)], from: 5000), 0);
    });

    test('strokes too far apart are not a shake', () {
      final d = ShakeDetector();
      final slow = [
        ...stroke(30),
        ...List<double>.filled(30, 0),
        ...stroke(30),
        ...List<double>.filled(30, 0),
        ...stroke(30),
      ];
      expect(feed(d, slow), 0);
    });

    test('1.5 s cooldown: a long shake skips once', () {
      final d = ShakeDetector();
      // 1.2 s of shaking = 6 strokes.
      final long = [for (var i = 0; i < 6; i++) ...stroke(i.isEven ? 30 : -30)];
      expect(feed(d, long), 1);
      // A new shake after the cooldown counts again.
      expect(
        feed(d, [...stroke(30), ...stroke(30), ...stroke(30)], from: 3000),
        1,
      );
    });

    test('one long jolt above the line is one stroke', () {
      final d = ShakeDetector();
      expect(feed(d, List.filled(100, 35)), 0);
    });

    test('bad samples are ignored', () {
      final d = ShakeDetector();
      expect(d.add(double.nan, 0, 0, Duration.zero), isFalse);
      expect(d.add(double.infinity, 0, 0, ms(20)), isFalse);
    });
  });

  group('shake to skip binding', () {
    testWidgets('listens only when on, playing and on screen', (tester) async {
      final enabled = ValueNotifier(false);
      final playing = StreamController<bool>.broadcast();
      final sensor = StreamController<ShakeSample>.broadcast();
      var skips = 0;
      var now = Duration.zero;
      final binding = OndeaShakeToSkip(
        enabled: enabled,
        playing: playing.stream,
        samples: () => sensor.stream,
        onShake: () => skips++,
        clock: () => now,
      )..start();

      expect(binding.listening, isFalse);
      playing.add(true);
      await tester.pump();
      expect(binding.listening, isFalse, reason: 'setting off');
      enabled.value = true;
      expect(binding.listening, isTrue);

      Future<void> shake() async {
        for (final v in [...stroke(30), ...stroke(-30), ...stroke(30)]) {
          now += ms(20);
          sensor.add((x: v, y: 0, z: 0));
        }
        await tester.pump();
      }

      await shake();
      expect(skips, 1);

      playing.add(false);
      await tester.pump();
      expect(binding.listening, isFalse, reason: 'paused');

      playing.add(true);
      await tester.pump();
      binding.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(binding.listening, isFalse, reason: 'background');
      binding.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(binding.listening, isTrue);

      binding.dispose();
      expect(binding.listening, isFalse);
      await playing.close();
      await sensor.close();
    });
  });

  group('double tap tracker', () {
    test('two quick taps at the same place', () {
      final t = DoubleTapTracker()..down(const Offset(10, 10), ms(0));
      expect(t.up(const Offset(10, 10), ms(80)), isFalse);
      t.down(const Offset(14, 12), ms(200));
      expect(t.up(const Offset(14, 12), ms(260)), isTrue);
      // A third tap does not make another double tap.
      t.down(const Offset(14, 12), ms(350));
      expect(t.up(const Offset(14, 12), ms(400)), isFalse);
    });

    test('too slow, too far, a drag or a long press: no double tap', () {
      final t = DoubleTapTracker()
        ..down(Offset.zero, ms(0))
        ..up(Offset.zero, ms(50))
        ..down(Offset.zero, ms(500));
      expect(t.up(Offset.zero, ms(550)), isFalse, reason: 'slow');

      final far = DoubleTapTracker()
        ..down(Offset.zero, ms(0))
        ..up(Offset.zero, ms(50))
        ..down(const Offset(200, 0), ms(150));
      expect(far.up(const Offset(200, 0), ms(200)), isFalse, reason: 'far');

      final drag = DoubleTapTracker()
        ..down(Offset.zero, ms(0))
        ..up(Offset.zero, ms(50))
        ..down(Offset.zero, ms(150))
        ..move(const Offset(60, 0));
      expect(drag.up(const Offset(60, 0), ms(200)), isFalse, reason: 'drag');

      final long = DoubleTapTracker()
        ..down(Offset.zero, ms(0))
        ..up(Offset.zero, ms(50))
        ..down(Offset.zero, ms(150));
      expect(long.up(Offset.zero, ms(700)), isFalse, reason: 'long press');
    });
  });

  group('double tap widget', () {
    Future<(ValueNotifier<bool>, List<String>)> pumpArt(
      WidgetTester tester, {
      bool enabled = true,
    }) async {
      final on = ValueNotifier(enabled);
      final events = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: OndeaDoubleTapLike(
              enabled: on,
              onDoubleTap: () async {
                events.add('like');
                return true;
              },
              child: GestureDetector(
                onTap: () => events.add('tap'),
                child: const SizedBox.square(
                  dimension: 300,
                  child: ColoredBox(key: Key('art'), color: Colors.red),
                ),
              ),
            ),
          ),
        ),
      );
      return (on, events);
    }

    testWidgets('single tap fires at once, double tap likes with a heart', (
      tester,
    ) async {
      final (_, events) = await pumpArt(tester);
      await tester.tap(find.byKey(const Key('art')));
      // No double-tap wait: the tap is already there.
      expect(events, ['tap']);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byKey(const Key('art')));
      await tester.pump();
      // The like is seen first: the page can drop the second tap.
      expect(events, ['tap', 'like', 'tap']);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    });

    testWidgets('off: no like', (tester) async {
      final (_, events) = await pumpArt(tester, enabled: false);
      await tester.tap(find.byKey(const Key('art')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const Key('art')));
      await tester.pump();
      expect(events, ['tap', 'tap']);
    });
  });
}
