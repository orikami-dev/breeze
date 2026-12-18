import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/lecteur/player_controls.dart';
import 'package:musify/ongaku/lecteur/share_card.dart';
import 'package:musify/ongaku/lecteur/sleep_clock.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';

/// Width and height written in a PNG's header.
(int, int) _pngSize(Uint8List png) {
  final data = ByteData.sublistView(png);
  return (data.getUint32(16), data.getUint32(20));
}

void main() {
  group('speed and pitch', () {
    test('speeds keep a 0.05 step between 0.5× and 2×', () {
      expect(roundSpeed(1.234), 1.25);
      expect(roundSpeed(0.2), 0.5);
      expect(roundSpeed(3), 2.0);
      expect(roundSpeed(1), 1.0);
    });

    test('semitones and pitch factors go both ways', () {
      for (var n = -6; n <= 6; n++) {
        expect(semitonesOf(pitchOf(n)), n);
      }
      expect(pitchOf(12 ~/ 2), closeTo(1.4142, 0.001));
      expect(semitonesOf(1), 0);
      expect(semitonesOf(0), 0);
      expect(semitonesOf(10), 6);
    });

    test('speeds read the way each language writes them', () {
      final en = LecteurStrings.forLanguage('en');
      final fr = LecteurStrings.forLanguage('fr');
      expect(en.speedValue(1), '1×');
      expect(en.speedValue(1.5), '1.5×');
      expect(en.speedValue(1.25), '1.25×');
      expect(fr.speedValue(0.75), '0,75×');
      expect(fr.speedValue(2), '2×');
      expect(fr.semitones(2), '+2 demi-tons');
      expect(en.semitones(-1), '-1 semitone');
    });
  });

  group('sleep clock', () {
    final now = DateTime(2026, 5, 1, 22);

    test('reads Musify timer values', () {
      expect(OndeaSleepClock.fromTimer(null, now: now), isA<SleepOff>());
      expect(
        OndeaSleepClock.fromTimer(Duration.zero, now: now),
        isA<SleepOff>(),
      );
      expect(
        OndeaSleepClock.fromTimer(const Duration(milliseconds: -1), now: now),
        isA<SleepAtEndOfSong>(),
      );
      final at = OndeaSleepClock.fromTimer(
        const Duration(minutes: 30),
        now: now,
      );
      expect((at as SleepAt).endsAt, now.add(const Duration(minutes: 30)));
    });

    test('minutes left are rounded up until the end', () {
      final at = SleepAt(now.add(const Duration(minutes: 10)));
      expect(at.minutesLeft(now), 10);
      expect(at.minutesLeft(now.add(const Duration(seconds: 30))), 10);
      expect(at.minutesLeft(now.add(const Duration(minutes: 9))), 1);
      expect(at.minutesLeft(now.add(const Duration(minutes: 11))), 0);
    });
  });

  group('share card', () {
    testWidgets('is a 1080×1920 PNG, with or without artwork', (tester) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 64, 36),
          Paint()..color = Colors.orange,
        );
        final picture = recorder.endRecording();
        final artwork = await picture.toImage(64, 36);
        picture.dispose();

        for (final art in [artwork, null]) {
          final png = await renderShareCard(
            ShareCardData(
              title: 'A song title long enough to need a second line',
              artist: 'An artist',
              colors: ArtworkPalette.fallback.colors,
              footer: 'Listening on Breeze',
              artwork: art,
            ),
          );
          expect(png.sublist(1, 4), 'PNG'.codeUnits);
          expect(_pngSize(png), (1080, 1920));
        }
        artwork.dispose();
      });
    });

    testWidgets('a short palette falls back to the default colours', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final png = await renderShareCard(
          const ShareCardData(
            title: 'T',
            artist: '',
            colors: [Colors.black],
            footer: 'Breeze',
          ),
        );
        expect(_pngSize(png), (1080, 1920));
      });
    });
  });

  group('bottom row key', () {
    testWidgets('shows its label in place of the icon', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                OndeaSquareButton(
                  icon: Icons.speed_rounded,
                  on: true,
                  label: '1.5×',
                  tooltip: 'Speed',
                  onTap: () {},
                ),
                const OndeaSquareButton(
                  icon: Icons.bedtime_rounded,
                  on: false,
                  tooltip: 'Sleep timer',
                  onTap: null,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('1.5×'), findsOneWidget);
      expect(find.byIcon(Icons.speed_rounded), findsNothing);
      expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
      expect(find.bySemanticsLabel('Speed, 1.5×'), findsOneWidget);
    });
  });
}
