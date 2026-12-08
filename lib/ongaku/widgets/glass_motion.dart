/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';

/// The Ondéa Glass way of appearing: fading in and settling from a hair
/// smaller, as if seen through glass. Only cheap layers (opacity and
/// transform, no rebuild per frame, no blur of the whole page), so the
/// motion stays at full frame rate.
class OndeaGlassReveal extends StatelessWidget {
  const OndeaGlassReveal({
    super.key,
    required this.animation,
    required this.child,
    this.scaleFrom = 0.985,
    this.alignment = Alignment.center,
  });

  final Animation<double> animation;
  final Widget child;
  final double scaleFrom;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: animation.drive(
        Tween<double>(
          begin: 0,
          end: 1,
        ).chain(CurveTween(curve: const Interval(0, 0.6))),
      ),
      child: ScaleTransition(
        scale: animation.drive(Tween<double>(begin: scaleFrom, end: 1)),
        alignment: alignment,
        child: child,
      ),
    );
  }
}
