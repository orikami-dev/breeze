/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';

/// Ondéa Glass, the material of the tab bar, the mini player and the
/// floating cards in every theme: a blurred, livelier copy of what is
/// behind under a tint of the page's own colour, a bright rim where the
/// light hits the edge, a soft sheen inside and a shadow under it.
///
/// It stays readable over anything (a white page, a red cover, a photo):
/// the tint is strong enough that text keeps its contrast, a hairline and
/// the shadow outline it on a page of its own colour, and its texts and
/// icons get a faint halo ([halo]). The variants tint the glass with their
/// accent; Ondéa Glass itself is clear.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.height,
    this.borderRadius = 0,
    this.showShadow = true,
    this.blur = true,
  });

  final Widget child;
  final double? height;
  final double borderRadius;
  final bool showShadow;

  /// False: the tint, the sheen and the rim only, without the blurred copy
  /// of what is behind (Breeze 2.2: a glass nobody can see through at that
  /// moment, such as the bars under the open player, costs nothing).
  final bool blur;

  /// How much of the tint covers what is behind: enough for labels to stay
  /// readable over a saturated cover, little enough to see it through.
  static const double _dayTint = 0.74;
  static const double _nightTint = 0.66;

  /// Blur of what is behind the glass.
  static const double blurSigma = 20;

  /// The blurred, livelier copy of what is behind the glass. The same
  /// filter everywhere (bars, sheets, dialogs), so the engine can do the
  /// blur once for all of them (BackdropGroup).
  static ImageFilter get backdropFilter => ImageFilter.compose(
    outer: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
    inner: ColorFilter.matrix(glassSaturation(1.5)),
  );

  /// Colour of the glass: the page's card colour (white by day, the night's
  /// card by night), tinted by the variant's accent.
  static Color tintOf(BuildContext context, {OndeaArtworkColors? artwork}) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    final base = dark ? colorScheme.surfaceContainerLow : Colors.white;
    // Breeze 2.4 « Couleurs de la pochette »: the glass takes the cover's
    // tint while a cover gives the accent.
    final accent = (artwork ?? ondeaArtworkColors).active
        ? colorScheme.primary
        : ongakuPalette.value.accent(dark);
    final tinted = accent == null
        ? base
        : Color.alphaBlend(accent.withValues(alpha: dark ? 0.1 : 0.06), base);
    // Breeze 3.1.1: on a TV nothing shows through (no blur): opaque.
    if (BreezeTvMotion.lite) return tinted.withValues(alpha: 1);
    return tinted.withValues(alpha: dark ? _nightTint : _dayTint);
  }

  /// A soft halo behind texts and icons on glass, in the glass's own
  /// colour, so they stand out from whatever shows through.
  static List<Shadow> halo(BuildContext context) {
    // Breeze 3.1.1: on a TV the glass is opaque, no halo needed.
    if (BreezeTvMotion.lite) return const [];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return [
      Shadow(
        color: dark
            ? Colors.black.withValues(alpha: 0.55)
            : Colors.white.withValues(alpha: 0.9),
        blurRadius: 8,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(borderRadius);
    final tint = tintOf(context);
    final halo = GlassSurface.halo(context);

    // Breeze 3.1.1: no blur and no shadow on a TV (BreezeTvMotion).
    final showShadow = this.showShadow && BreezeTvMotion.shadows;
    final glass = BackdropFilter.grouped(
      enabled: blur && BreezeTvMotion.blur,
      filter: backdropFilter,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: radius,
          // The sheen: light on the upper part, as on a drop of water.
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(
                Colors.white.withValues(alpha: dark ? 0.07 : 0.2),
                tint,
              ),
              tint,
              tint,
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
        foregroundDecoration: borderRadius > 0
            ? _RimDecoration(radius: radius, dark: dark)
            : null,
        child: DefaultTextStyle.merge(
          style: TextStyle(shadows: halo),
          child: IconTheme.merge(
            data: IconThemeData(shadows: halo),
            child: child,
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: showShadow && borderRadius > 0
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.4 : 0.14),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
                // A close, light shadow: the edge of a white glass on a
                // white page.
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.2 : 0.06),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: borderRadius > 0
          ? ClipRSuperellipse(borderRadius: radius, child: glass)
          : ClipRect(child: glass),
    );
  }
}

/// Colour matrix that multiplies the saturation by [s] (Rec. 709 luma), so
/// the colours seen through the glass stay vivid under its tint.
List<double> glassSaturation(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  final k = 1 - s;
  return [
    k * r + s, k * g, k * b, 0, 0, //
    k * r, k * g + s, k * b, 0, 0, //
    k * r, k * g, k * b + s, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

/// The edge of the glass: a dark hairline outside, which outlines it on a
/// page of its own colour, and a bright rim inside, strong at the top left
/// where the light hits, faint below.
class _RimDecoration extends Decoration {
  const _RimDecoration({required this.radius, required this.dark});

  final BorderRadius radius;
  final bool dark;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _RimPainter(this);
}

class _RimPainter extends BoxPainter {
  _RimPainter(this.decoration);

  final _RimDecoration decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    final dark = decoration.dark;
    final outer = (offset & size).deflate(0.5);
    canvas.drawRRect(
      decoration.radius.toRRect(outer),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: dark ? 0.35 : 0.08),
    );
    final inner = outer.deflate(1);
    final light = Colors.white.withValues(alpha: dark ? 0.3 : 0.95);
    final low = Colors.white.withValues(alpha: dark ? 0.06 : 0.35);
    canvas.drawRRect(
      decoration.radius.toRRect(inner),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, low, light],
          stops: const [0, 0.55, 1],
        ).createShader(inner),
    );
  }
}
