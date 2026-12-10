// Breeze 2.4: the lyrics card: which lines a tap picks, and the image.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/lyrics/lyrics_card.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';

LyricSelection _s(int a, int b) => LyricSelection(a, b);

void main() {
  group('tapLyricLine', () {
    test('first tap picks the line; the only picked line lets go', () {
      expect(tapLyricLine(null, 4), _s(4, 4));
      expect(tapLyricLine(_s(4, 4), 4), isNull);
      expect(tapLyricLine(null, -1), isNull);
    });

    test('a neighbour, or a line a little further, grows the selection', () {
      expect(tapLyricLine(_s(4, 4), 5), _s(4, 5));
      expect(tapLyricLine(_s(4, 5), 3), _s(3, 5));
      // Further: the lines between come with it.
      expect(tapLyricLine(_s(4, 4), 7), _s(4, 7));
      expect(tapLyricLine(_s(4, 5), 1), _s(1, 5));
    });

    test('never more than five, always in a row', () {
      expect(tapLyricLine(_s(1, 5), 6), _s(6, 6));
      expect(tapLyricLine(_s(1, 5), 0), _s(0, 0));
      expect(tapLyricLine(_s(2, 3), 9), _s(9, 9));
      expect(tapLyricLine(_s(1, 4), 5)!.count, lyricsCardMaxLines);
      // Whatever is tapped, in any order.
      LyricSelection? selection;
      for (final tap in [3, 9, 8, 5, 4, 12, 0, 2, 1, 6, 7, 7, 3]) {
        selection = tapLyricLine(selection, tap);
        if (selection != null) {
          expect(selection.count, inInclusiveRange(1, lyricsCardMaxLines));
          expect(selection.start, lessThanOrEqualTo(selection.end));
        }
      }
    });

    test('an end is let go; a tap in the middle stops the selection there', () {
      expect(tapLyricLine(_s(2, 5), 2), _s(3, 5));
      expect(tapLyricLine(_s(2, 5), 5), _s(2, 4));
      expect(tapLyricLine(_s(2, 6), 4), _s(2, 4));
    });

    test('a smaller limit is respected', () {
      expect(tapLyricLine(_s(0, 1), 2, max: 2), _s(2, 2));
    });
  });

  test('pickable lines leave pauses out and keep their place', () {
    final lyrics = TimedLyrics(const [
      LyricLine(Duration(seconds: 1), 'One'),
      LyricLine(Duration(seconds: 2), ''),
      LyricLine(Duration(seconds: 3), '  Two  '),
      LyricLine(Duration(seconds: 4), '   '),
    ], synced: true);
    final lines = lyricsCardLines(lyrics);
    expect(lines.map((l) => l.text), ['One', 'Two']);
    expect(lines.map((l) => l.index), [0, 2]);
    expect(lyricsCardRowOf(lines, 0), 0);
    // A pause: the next line with words; after the last: the last.
    expect(lyricsCardRowOf(lines, 1), 1);
    expect(lyricsCardRowOf(lines, 3), 1);
    expect(lyricsCardRowOf(const [], 0), isNull);
  });

  group('the image', () {
    Future<ui.Image> decode(List<int> png) async {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(png));
      return (await codec.getNextFrame()).image;
    }

    testWidgets('square is 1080×1080 and story 1080×1920, with or without '
        'artwork, logo and artist', (tester) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 64, 48),
          Paint()..color = Colors.teal,
        );
        final artwork = await recorder.endRecording().toImage(64, 48);
        for (final format in LyricsCardFormat.values) {
          for (final withArt in [true, false]) {
            final png = await renderLyricsCard(
              LyricsCardData(
                title: 'A song with a rather long title that wraps',
                artist: withArt ? 'Someone' : '',
                lines: const ['One line', 'And another, longer, line of it'],
                colors: ArtworkPalette.fallback.colors,
                footer: 'En écoute sur Breeze',
                format: format,
                artwork: withArt ? artwork : null,
                logo: withArt ? artwork : null,
              ),
            );
            final image = await decode(png);
            expect(image.width, 1080);
            expect(
              image.height,
              format == LyricsCardFormat.square ? 1080 : 1920,
            );
            image.dispose();
          }
        }
        artwork.dispose();
      });
    });

    testWidgets('odd input never throws: no line, too many, very long ones, '
        'a short palette', (tester) async {
      await tester.runAsync(() async {
        for (final lines in [
          const <String>[],
          const ['', '   '],
          [for (var i = 0; i < 9; i++) 'Line $i'],
          [for (var i = 0; i < 5; i++) 'word ' * 60],
        ]) {
          final png = await renderLyricsCard(
            LyricsCardData(
              title: '',
              artist: '',
              lines: lines,
              colors: const [Colors.red],
              footer: '',
            ),
          );
          expect(png.length, greaterThan(1000));
        }
      });
    });

    test('lines take the largest size that fits, and shrink when long', () {
      final short = fitLyricsCardLines(const ['Short'], 900, 500);
      final long = fitLyricsCardLines(
        [for (var i = 0; i < 5; i++) 'Longer line $i'],
        900,
        500,
      );
      expect(short.fontSize, greaterThan(long.fontSize));
      expect(long.height, lessThanOrEqualTo(500));
      // Far too much text stops at the smallest size, each line cut.
      final huge = fitLyricsCardLines(
        [for (var i = 0; i < 5; i++) 'word ' * 80],
        900,
        300,
      );
      expect(huge.fontSize, lessThan(long.fontSize + 1));
      for (final fitted in [short, long, huge]) {
        for (final painter in fitted.painters) {
          painter.dispose();
        }
      }
    });
  });
}
