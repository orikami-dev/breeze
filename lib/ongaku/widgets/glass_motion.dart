/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// The Ondéa Glass way of appearing: out of a light blur into focus,
/// fading in and settling from a hair smaller, as if seen through glass.
/// The blur is only drawn while [animation] runs.
class OndeaGlassReveal extends StatelessWidget {
  const OndeaGlassReveal({
    super.key,
    required this.animation,
    required this.child,
    this.blur = 6,
    this.scaleFrom = 0.985,
    this.alignment = Alignment.center,
  });

  final Animation<double> animation;
  final Widget child;
  final double blur;
  final double scaleFrom;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        final settled = t >= 1 || animation.isCompleted;
        Widget out = Transform.scale(
          scale: scaleFrom + (1 - scaleFrom) * t,
          alignment: alignment,
          child: child,
        );
        final sigma = (1 - t.clamp(0.0, 1.0)) * blur;
        if (!settled && sigma > 0.2) {
          out = ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: out,
          );
        }
        return Opacity(opacity: t.clamp(0.0, 1.0), child: out);
      },
    );
  }
}
