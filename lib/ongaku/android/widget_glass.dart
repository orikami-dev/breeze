/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:ongaku_android/ongaku_android.dart';

/// Breeze 2.3: colours of the home screen widgets' glass.
///
/// A widget has no blur: its glass is a translucent colour over a wallpaper
/// nobody knows. So the colours are picked here with a rule that holds over
/// ANY wallpaper: texts and icons keep a contrast of [widgetMinContrast]
/// against the glass laid over a white wallpaper and over a black one (the
/// two extremes; every other wallpaper falls between). When the transparency
/// asked for would break it, the glass gets as opaque as needed (the scrim
/// rule, [widgetScrimAlpha]).

/// WCAG AA for text; kept for icons too.
const widgetMinContrast = 4.5;

/// The glyph inside the play button against the button (WCAG 1.4.11).
const widgetMinGlyphContrast = 3.0;

/// Opacity asked for by the three steps of « Transparence » (0: the most
/// see-through). The scrim rule may raise it.
const widgetTransparencyAlphas = [0.55, 0.75, 0.92];

/// The default step of « Transparence ».
const widgetDefaultTransparency = 1;

double _linear(double channel) => channel <= 0.04045
    ? channel / 12.92
    : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

/// WCAG relative luminance of an opaque colour.
double widgetLuminance(Color color) =>
    0.2126 * _linear(color.r) +
    0.7152 * _linear(color.g) +
    0.0722 * _linear(color.b);

/// WCAG contrast ratio of two opaque colours (1 to 21).
double widgetContrast(Color a, Color b) {
  final la = widgetLuminance(a);
  final lb = widgetLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

int _channel(double value) => (value * 255).round().clamp(0, 255);

/// [color] at [alpha] (0 to 255) over [backdrop], blended like Android
/// does (in sRGB, on 8-bit channels).
Color widgetOver(Color color, int alpha, Color backdrop) {
  int mix(double top, double under) =>
      ((_channel(top) * alpha + _channel(under) * (255 - alpha)) / 255).round();
  return Color.fromARGB(
    255,
    mix(color.r, backdrop.r),
    mix(color.g, backdrop.g),
    mix(color.b, backdrop.b),
  );
}

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

/// The lowest contrast of [content] against the glass ([surface] at
/// [alpha], 0 to 255) over any wallpaper.
double widgetWorstContrast(Color content, Color surface, int alpha) => math.min(
  widgetContrast(content, widgetOver(surface, alpha, _white)),
  widgetContrast(content, widgetOver(surface, alpha, _black)),
);

/// The scrim rule: the opacity (0 to 255) the glass needs, at least
/// [asked], for [content] to keep [widgetMinContrast] over any wallpaper.
int widgetScrimAlpha(Color content, Color surface, int asked) {
  var alpha = asked.clamp(0, 255);
  while (alpha < 255 &&
      widgetWorstContrast(content, surface, alpha) < widgetMinContrast) {
    alpha++;
  }
  return alpha;
}

/// [color], opaque, as its four bytes say it.
Color _eightBit(Color color) => Color(color.toARGB32() | 0xFF000000);

/// [surface] moved away from [content] (darker under light content,
/// lighter under dark content) until an opaque glass would give them a
/// contrast of [target].
Color _separate(Color surface, Color content, double target) {
  final lightContent = widgetLuminance(content) > 0.5;
  var hsl = HSLColor.fromColor(surface);
  var color = surface;
  while (widgetContrast(content, color) < target) {
    final lightness = hsl.lightness + (lightContent ? -0.02 : 0.02);
    if (lightness <= 0 || lightness >= 1) {
      return lightContent ? _black : _white;
    }
    hsl = hsl.withLightness(lightness);
    color = hsl.toColor();
  }
  return color;
}

/// The glass of one mode: [surface] seen through at [asked] (0 to 1) or
/// less see-through when the contrast needs it, with its texts.
///
/// [accent]: the play button's colour (the theme's accent). Null on a glass
/// tinted by the artwork: the button takes the text colour and its glyph
/// the glass colour.
WidgetGlassColors widgetGlass({
  required Color surface,
  required Color text,
  required double asked,
  Color? accent,
}) {
  // On the 8-bit colours Android gets: what is checked is what is drawn.
  final ink = _eightBit(text);
  final opaque = _eightBit(_separate(surface.withValues(alpha: 1), ink, 7));
  final alpha = widgetScrimAlpha(ink, opaque, (asked * 255).round());

  // The artist line: the text colour softened towards the glass, as far as
  // the contrast allows.
  var secondary = ink;
  for (var t = 0.4; t > 0; t -= 0.05) {
    final softened = _eightBit(Color.lerp(ink, opaque, t)!);
    if (widgetWorstContrast(softened, opaque, alpha) >= widgetMinContrast) {
      secondary = softened;
      break;
    }
  }

  final button = _eightBit(accent ?? ink);
  final Color glyph;
  if (accent == null) {
    glyph = opaque;
  } else {
    final onWhite = widgetContrast(_white, button);
    glyph =
        onWhite >= widgetMinGlyphContrast ||
            onWhite >= widgetContrast(_black, button)
        ? _white
        : _black;
  }

  return WidgetGlassColors(
    surface: opaque.toARGB32(),
    surfaceAlpha: alpha,
    text: ink.toARGB32(),
    textSecondary: secondary.toARGB32(),
    accent: button.toARGB32(),
    onAccent: glyph.toARGB32(),
  );
}

/// The colour of the artwork that tints the glass: the most vivid of its
/// palette, deep by night ([dark]) and pale by day. [oled] (« Noir pur »):
/// nearly black, with a hint of the colour.
Color widgetArtworkSurface(
  ArtworkPalette palette, {
  required bool dark,
  bool oled = false,
}) {
  var best = HSLColor.fromColor(palette.colors.first);
  for (final color in palette.colors) {
    final hsl = HSLColor.fromColor(color);
    if (hsl.saturation * (0.4 + hsl.lightness) >
        best.saturation * (0.4 + best.lightness)) {
      best = hsl;
    }
  }
  if (dark) {
    return best
        .withLightness(oled ? 0.05 : 0.14)
        .withSaturation(math.min(best.saturation, 0.6))
        .toColor();
  }
  return best
      .withLightness(0.93)
      .withSaturation(math.min(best.saturation, 0.55))
      .toColor();
}

/// The glass of the app's theme ([palette]), as the in-app bars: the card
/// colour of the night (white by day), tinted by the theme's accent.
/// [oled] (« Noir pur »): black by night.
Color widgetThemeSurface(
  OngakuPalette palette, {
  required bool dark,
  bool oled = false,
}) {
  if (dark && oled) return _black;
  final base = dark ? palette.night.grouped : _white;
  final accent = palette.accent(dark);
  return accent == null
      ? base
      : Color.alphaBlend(accent.withValues(alpha: dark ? 0.1 : 0.06), base);
}

/// The widgets' look for the app's settings.
///
/// - [artwork]: palette of the song playing; null when nothing plays, or
///   with « Teinte de la pochette » off: the glass takes the theme's
///   colours.
/// - [accentSetting]: the colour picked in « Couleur » (the Breeze theme;
///   the other themes bring their own accent).
/// - [transparency]: the step of « Transparence », 0 to 2.
WidgetStyle widgetStyle({
  required OngakuPalette palette,
  required ThemeMode mode,
  required Color accentSetting,
  bool oled = false,
  ArtworkPalette? artwork,
  int transparency = widgetDefaultTransparency,
}) {
  final asked =
      widgetTransparencyAlphas[transparency.clamp(
        0,
        widgetTransparencyAlphas.length - 1,
      )];

  WidgetGlassColors glass({required bool dark}) {
    final text = palette.neutrals(dark, oled: oled).label;
    if (artwork != null) {
      return widgetGlass(
        surface: widgetArtworkSurface(artwork, dark: dark, oled: oled),
        text: text,
        asked: asked,
      );
    }
    return widgetGlass(
      surface: widgetThemeSurface(palette, dark: dark, oled: oled),
      text: text,
      asked: asked,
      accent: palette.accent(dark) ?? accentSetting,
    );
  }

  return WidgetStyle(
    mode: switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    },
    day: glass(dark: false),
    night: glass(dark: true),
  );
}
