/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/animation.dart';
import 'package:flutter/widgets.dart' show BuildContext, MediaQuery;

/// Shared timings, so every part of the app moves at the same pace.
abstract final class OngakuMotion {
  /// Press feedback and highlights.
  static const fast = Duration(milliseconds: 120);

  /// Small things: a toast, a chip, a switch.
  static const quick = Duration(milliseconds: 180);

  /// Panels and sheets.
  static const medium = Duration(milliseconds: 300);

  /// The players: artwork, lyrics and queue moving in and out.
  static const slow = Duration(milliseconds: 420);

  static const curve = Curves.easeOutCubic;
  static const curveIn = Curves.easeInCubic;

  /// Ondéa Glass: things settle like a drop, a touch past their place and
  /// back, softer than easeOutBack.
  static const glass = Cubic(0.2, 0.9, 0.3, 1.08);

  /// Glass panels: long enough to see them come into focus.
  static const glassPanel = Duration(milliseconds: 320);

  /// Big surfaces (the player growing out of the mini player, a page of
  /// the dock): they decelerate into place without going past it, so the
  /// edge of the screen never wobbles.
  static const settle = Cubic(0.2, 0.9, 0.3, 1);

  /// The same, back: quick to leave, slowing down as it lands.
  static final settleBack = settle.flipped;

  /// The player growing out of the mini player, and back into it.
  static const morph = Duration(milliseconds: 460);
  static const morphBack = Duration(milliseconds: 380);

  /// The spring of the dock's lens, which the pages of the tabs follow:
  /// quick, with a small overshoot (settles in about a third of a second).
  static const lensSpring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 26,
  );

  /// The system's "remove animations": motion is cut down to a short fade.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [duration], or a short fade when animations are removed.
  static Duration of(BuildContext context, Duration duration) =>
      reduced(context) ? fast : duration;
}

/// Sheets rise like a pane of glass and settle (Ondéa Glass).
const ondeaSheetAnimation = AnimationStyle(
  duration: OngakuMotion.glassPanel,
  reverseDuration: Duration(milliseconds: 220),
  curve: OngakuMotion.glass,
  reverseCurve: OngakuMotion.curveIn,
);

/// Toasts slide in and out quickly (Musify's took about a quarter second
/// each way and queued up).
const ongakuToastAnimation = AnimationStyle(
  duration: OngakuMotion.quick,
  reverseDuration: Duration(milliseconds: 140),
  curve: OngakuMotion.glass,
  reverseCurve: OngakuMotion.curveIn,
);

/// Dialogs come into focus like the glass sheets: a fade, while the panel
/// settles from a touch smaller (showOndeaDialog).
const ondeaDialogAnimation = AnimationStyle(
  duration: OngakuMotion.glassPanel,
  reverseDuration: OngakuMotion.quick,
  curve: OngakuMotion.curve,
  reverseCurve: OngakuMotion.curveIn,
);

/// Menus grow out of their button and settle, like the popovers. No
/// overshoot here: Material's menu feeds the curve into its item fades,
/// which must stay within 0..1.
const ondeaMenuAnimation = AnimationStyle(
  duration: OngakuMotion.medium,
  reverseDuration: OngakuMotion.quick,
  curve: OngakuMotion.settle,
  reverseCurve: OngakuMotion.curveIn,
);

/// Animations removed: everything is a short fade.
const ondeaReducedAnimation = AnimationStyle(
  duration: OngakuMotion.fast,
  reverseDuration: OngakuMotion.fast,
);
