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

/// Translucent blurred material ("glass"), used by the tab bar, the sidebar
/// and the mini player.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.height,
    this.borderRadius = 0,
    this.showBorder = true,
    this.showShadow = true,
    this.opacity,
  });

  final Widget child;
  final double? height;
  final double borderRadius;
  final bool showBorder;
  final bool showShadow;
  final double? opacity;

  static Color tintOf(BuildContext context, {double? opacity}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark
        ? const Color(0xFF1C1C1E).withValues(alpha: opacity ?? 0.82)
        : const Color(0xFFF9F9F9).withValues(alpha: opacity ?? 0.86);
  }

  @override
  Widget build(BuildContext context) {
    if (ondeaLiquidGlass) {
      return LiquidGlass(
        height: height,
        borderRadius: borderRadius,
        showShadow: showShadow,
        child: child,
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(borderRadius);

    final content = BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: tintOf(context, opacity: opacity),
          borderRadius: radius,
          border: showBorder && borderRadius > 0
              ? Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  width: 0.5,
                )
              : null,
        ),
        child: child,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: showShadow && borderRadius > 0
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: borderRadius > 0
          ? ClipRSuperellipse(borderRadius: radius, child: content)
          : ClipRect(child: content),
    );
  }
}

/// Saturation ×1.8, so the colours seen through the glass stay vivid.
const List<double> liquidGlassSaturation = [
  1.6299, -0.5722, -0.0578, 0, 0, //
  -0.1701, 1.2278, -0.0578, 0, 0, //
  -0.1701, -0.5722, 1.7422, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// The Liquid Glass theme's material: a thin, clear tint over a blurred and
/// livelier copy of what is behind, a bright rim where the light hits the
/// top edge, a soft sheen inside and a light shadow under it.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.height,
    this.borderRadius = 0,
    this.showShadow = true,
    this.tint,
  });

  final Widget child;
  final double? height;
  final double borderRadius;
  final bool showShadow;

  /// Colour of the glass (the page's own by default).
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(borderRadius);
    final base =
        tint ??
        (dark
            ? const Color(0xFF15171F).withValues(alpha: 0.42)
            : Colors.white.withValues(alpha: 0.5));
    final rim = Colors.white.withValues(alpha: dark ? 0.32 : 0.85);
    final rimLow = Colors.white.withValues(alpha: dark ? 0.06 : 0.25);

    final glass = BackdropFilter(
      filter: ImageFilter.compose(
        outer: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        inner: const ColorFilter.matrix(liquidGlassSaturation),
      ),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: base,
          borderRadius: radius,
          // The sheen: light on the upper part, as on a drop of water.
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(
                Colors.white.withValues(alpha: dark ? 0.08 : 0.22),
                base,
              ),
              base,
              base,
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
        foregroundDecoration: borderRadius > 0
            ? _RimDecoration(radius: radius, light: rim, low: rimLow)
            : null,
        child: child,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: showShadow && borderRadius > 0
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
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

/// The bright edge of the glass: strong at the top left, faint below.
class _RimDecoration extends Decoration {
  const _RimDecoration({
    required this.radius,
    required this.light,
    required this.low,
  });

  final BorderRadius radius;
  final Color light;
  final Color low;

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
    final rect = (offset & size).deflate(0.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [decoration.light, decoration.low, decoration.light],
        stops: const [0, 0.55, 1],
      ).createShader(rect);
    canvas.drawRRect(decoration.radius.toRRect(rect), paint);
  }
}
