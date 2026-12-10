// Breeze 2.4 « Couleurs de la pochette »: the colour a cover gives, and
// the accent the theme makes of it, readable for any cover.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/android/widget_glass.dart' show widgetContrast;
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/visuel/artwork_accent.dart';
import 'package:musify/ongaku/visuel/artwork_seed.dart';

/// A 32 x 32 cover: [paint] gives the colour of each pixel.
List<int> _cover(Color Function(int x, int y) paint) => [
  for (var y = 0; y < 32; y++)
    for (var x = 0; x < 32; x++) ...[
      (paint(x, y).r * 255).round(),
      (paint(x, y).g * 255).round(),
      (paint(x, y).b * 255).round(),
      255,
    ],
];

List<int> _plain(Color color) => _cover((_, _) => color);

/// A photo-like cover: [color] with noise of [spread] on each channel.
List<int> _noisy(Color color, int spread, int seed) {
  final random = math.Random(seed);
  int channel(double value) =>
      ((value * 255).round() + random.nextInt(2 * spread + 1) - spread).clamp(
        0,
        255,
      );
  return _cover(
    (_, _) => Color.fromARGB(
      255,
      channel(color.r),
      channel(color.g),
      channel(color.b),
    ),
  );
}

double _hue(Color color) => HSLColor.fromColor(color).hue;

double _hueGap(double a, double b) {
  final gap = (a - b).abs() % 360;
  return math.min(gap, 360 - gap);
}

void main() {
  group('seed colour of a cover', () {
    test('a plain colour gives its own hue, all around the wheel', () {
      for (var hue = 0; hue < 360; hue += 15) {
        final color = HSLColor.fromAHSL(1, hue.toDouble(), 0.7, 0.5).toColor();
        final seed = artworkSeedFromPixels(_plain(color));
        expect(seed, isNotNull, reason: 'hue $hue');
        expect(_hueGap(_hue(seed!), hue.toDouble()), lessThan(8));
      }
    });

    test('grey, near-white and near-black covers give none', () {
      final none = <String, List<int>>{
        'white': _plain(Colors.white),
        'black': _plain(Colors.black),
        'mid grey': _plain(const Color(0xFF808080)),
        'light grey': _plain(const Color(0xFFD9D9D9)),
        'dark grey': _plain(const Color(0xFF1B1B1B)),
        'warm white': _plain(const Color(0xFFF7F3EC)),
        'cool black': _plain(const Color(0xFF0A0C10)),
        'grey photo': _noisy(const Color(0xFF8A8A8A), 14, 1),
        'white photo': _noisy(const Color(0xFFF2F2F2), 10, 2),
        'black photo': _noisy(const Color(0xFF101010), 10, 3),
        'black and white': _cover(
          (x, y) => (x + y).isEven ? Colors.white : Colors.black,
        ),
        'grey gradient': _cover(
          (x, _) => Color.fromARGB(255, x * 8, x * 8, x * 8),
        ),
        'see-through': [
          for (var i = 0; i < 32 * 32; i++) ...[255, 0, 0, 0],
        ],
        'empty': const <int>[],
      };
      for (final entry in none.entries) {
        expect(artworkSeedFromPixels(entry.value), isNull, reason: entry.key);
      }
    });

    test('a coloured part on a white, black or grey sleeve gives it', () {
      for (final back in [
        Colors.white,
        Colors.black,
        const Color(0xFF777777),
      ]) {
        // A red square over a sixth of the sleeve.
        final cover = _cover(
          (x, y) => x >= 10 && x < 23 && y >= 10 && y < 23
              ? const Color(0xFFD81E2C)
              : back,
        );
        final seed = artworkSeedFromPixels(cover);
        expect(seed, isNotNull);
        expect(_hueGap(_hue(seed!), 356), lessThan(12));
      }
      // A few stray coloured pixels (a barcode sticker) are not a colour.
      final stray = _cover(
        (x, y) => x < 3 && y < 3 ? const Color(0xFFD81E2C) : Colors.white,
      );
      expect(artworkSeedFromPixels(stray), isNull);
    });

    test('the larger colour wins; a vivid one wins over a dull one', () {
      // Two thirds blue, one third orange.
      final split = _cover(
        (x, _) => x < 21 ? const Color(0xFF2456C8) : const Color(0xFFE8862A),
      );
      expect(_hueGap(_hue(artworkSeedFromPixels(split)!), 222), lessThan(12));
      // Half dull olive, half vivid magenta.
      final vivid = _cover(
        (x, _) => x < 16 ? const Color(0xFF6B6A52) : const Color(0xFFE01E9A),
      );
      expect(_hueGap(_hue(artworkSeedFromPixels(vivid)!), 322), lessThan(12));
    });

    test('noise does not move the colour', () {
      const teal = Color(0xFF1E9E94);
      final plain = artworkSeedFromPixels(_plain(teal))!;
      final noisy = artworkSeedFromPixels(_noisy(teal, 18, 7))!;
      expect(_hueGap(_hue(plain), _hue(noisy)), lessThan(10));
    });

    test('two seeds the eye cannot tell apart are the same', () {
      expect(
        sameArtworkSeed(const Color(0xFF2456C8), const Color(0xFF2658C4)),
        isTrue,
      );
      expect(
        sameArtworkSeed(const Color(0xFF2456C8), const Color(0xFFE8862A)),
        isFalse,
      );
      expect(sameArtworkSeed(null, null), isTrue);
      expect(sameArtworkSeed(null, const Color(0xFF2456C8)), isFalse);
    });
  });

  group('accent of a cover', () {
    // About sixty covers' colours: the wheel at three strengths, pastels,
    // deep tones, near-greys with a tint.
    final seeds = <Color>[
      for (var hue = 0; hue < 360; hue += 30) ...[
        HSLColor.fromAHSL(1, hue.toDouble(), 0.95, 0.5).toColor(),
        HSLColor.fromAHSL(1, hue.toDouble(), 0.6, 0.82).toColor(),
        HSLColor.fromAHSL(1, hue.toDouble(), 0.7, 0.14).toColor(),
        HSLColor.fromAHSL(1, hue.toDouble(), 0.18, 0.5).toColor(),
      ],
      const Color(0xFFFFFF00),
      const Color(0xFF00FF00),
      const Color(0xFF0000FF),
      const Color(0xFFFF0000),
      const Color(0xFFFFF4C2),
      const Color(0xFF14060A),
      const Color(0xFFE9E2F5),
      const Color(0xFF3A3F2E),
      const Color(0xFFFFFFFF),
      const Color(0xFF000000),
      const Color(0xFF7F7F7F),
      const Color(0xFFFDFDFD),
    ];

    test('about sixty covers', () => expect(seeds.length, 60));

    test('readable on every theme, by day, by night and in pure black', () {
      var checked = 0;
      for (final palette in OngakuPalette.values) {
        for (final (dark, oled) in [
          (false, false),
          (true, false),
          (true, true),
        ]) {
          final neutrals = palette.neutrals(dark, oled: oled);
          for (final seed in seeds) {
            final result = artworkAccent(seed, dark: dark, neutrals: neutrals);
            final accent = result.accent;
            final where = '$seed on ${palette.name} dark=$dark oled=$oled';
            // As a text or an icon on the page and its cards.
            expect(
              widgetContrast(accent, neutrals.background),
              greaterThanOrEqualTo(artworkAccentTextContrast),
              reason: where,
            );
            expect(
              widgetContrast(accent, neutrals.grouped),
              greaterThanOrEqualTo(artworkAccentTextContrast),
              reason: where,
            );
            // On the fills (chips, soft buttons) and its own soft surface.
            expect(
              widgetContrast(accent, neutrals.fill),
              greaterThanOrEqualTo(artworkAccentFillContrast),
              reason: where,
            );
            expect(
              widgetContrast(accent, artworkAccentSoft(accent, neutrals, dark)),
              greaterThanOrEqualTo(artworkAccentFillContrast),
              reason: where,
            );
            // What is written on an accent surface.
            expect(
              widgetContrast(result.onAccent, accent),
              greaterThanOrEqualTo(artworkAccentTextContrast),
              reason: where,
            );
            checked++;
          }
        }
      }
      expect(checked, OngakuPalette.values.length * 3 * 60);
    });

    test('keeps the cover\'s hue and stays a colour', () {
      final neutrals = OngakuPalette.base.neutrals(true);
      for (var hue = 0; hue < 360; hue += 30) {
        final seed = HSLColor.fromAHSL(1, hue.toDouble(), 0.8, 0.5).toColor();
        for (final dark in [true, false]) {
          final accent = artworkAccent(
            seed,
            dark: dark,
            neutrals: dark ? neutrals : OngakuPalette.base.neutrals(false),
          ).accent;
          final hsl = HSLColor.fromColor(accent);
          expect(_hueGap(hsl.hue, hue.toDouble()), lessThan(6));
          expect(hsl.saturation, greaterThan(0.45), reason: 'hue $hue $dark');
        }
      }
    });

    test('black or white, whichever reads best', () {
      expect(readableOn(const Color(0xFFFFE94A)), Colors.black);
      expect(readableOn(const Color(0xFF1B2A6B)), Colors.white);
      for (var v = 0; v < 256; v += 5) {
        final grey = Color.fromARGB(255, v, v, v);
        expect(
          widgetContrast(readableOn(grey), grey),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });
}
