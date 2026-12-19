/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';

/// Opens a small panel that grows out of the button at [anchor] (the
/// context of the button), above or below it, like iOS menus. A tap outside
/// closes it.
Future<T?> showOngakuPopover<T>(
  BuildContext anchor, {
  required WidgetBuilder builder,
  double width = 320,
  bool dark = true,
}) {
  final box = anchor.findRenderObject() as RenderBox?;
  final navigator = Navigator.of(anchor, rootNavigator: true);
  final overlay = navigator.overlay!.context.findRenderObject() as RenderBox;
  final rect = box == null
      ? Rect.fromCenter(
          center: overlay.size.center(Offset.zero),
          width: 0,
          height: 0,
        )
      : box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  return navigator.push<T>(
    _PopoverRoute<T>(
      anchor: rect,
      builder: builder,
      width: width,
      dark: dark,
      theme: Theme.of(anchor),
    ),
  );
}

class _PopoverRoute<T> extends PopupRoute<T> {
  _PopoverRoute({
    required this.anchor,
    required this.builder,
    required this.width,
    required this.dark,
    required this.theme,
  });

  final Rect anchor;
  final WidgetBuilder builder;
  final double width;
  final bool dark;
  final ThemeData theme;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.18);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'close';

  @override
  Duration get transitionDuration => OngakuMotion.medium;

  @override
  Duration get reverseTransitionDuration => OngakuMotion.quick;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final safe = media.padding;
    final w = math.min(width, screen.width - 24);
    final spaceBelow = screen.height - anchor.bottom - safe.bottom;
    final spaceAbove = anchor.top - safe.top;
    final below = spaceBelow >= spaceAbove;
    final left = (anchor.center.dx - w / 2).clamp(12.0, screen.width - w - 12);
    // The panel grows from the button: its origin is the button's centre.
    final originX = ((anchor.center.dx - left) / w * 2 - 1).clamp(-1.0, 1.0);
    final data = dark
        ? theme.copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: theme.colorScheme.primary,
              brightness: Brightness.dark,
            ),
          )
        : theme;
    final scheme = data.colorScheme;

    // Dark panels are frosted glass over the player: the artwork colours
    // show through, brighter, instead of a flat grey card.
    final glass = dark
        ? ImageFilter.compose(
            outer: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
            inner: const ColorFilter.matrix(_saturate),
          )
        : ImageFilter.blur(sigmaX: 30, sigmaY: 30);
    final panel = ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: math.max(160, (below ? spaceBelow : spaceAbove) - 20),
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          // Breeze 3.1.1: on a TV, an opaque panel without blur.
          enabled: BreezeTvMotion.blur,
          filter: glass,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: BreezeTvMotion.lite
                  ? (dark ? const Color(0xFF1C1C21) : scheme.surface)
                  : dark
                  ? Colors.black.withValues(alpha: 0.34)
                  : scheme.surface.withValues(alpha: 0.88),
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: Colors.white.withValues(alpha: dark ? 0.14 : 0),
                  width: 0.6,
                ),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: dark ? Colors.white : scheme.onSurface,
                  ),
                  child: Builder(builder: builder),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final curved = CurvedAnimation(
      parent: animation,
      // Ondéa Glass: grows out of its button like a drop and settles.
      curve: OngakuMotion.glass,
      reverseCurve: OngakuMotion.curveIn,
    );
    return Theme(
      data: data,
      child: Stack(
        children: [
          Positioned(
            left: left,
            width: w,
            top: below ? anchor.bottom + 8 : null,
            bottom: below ? null : screen.height - anchor.top + 8,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: const Interval(0, 0.6),
              ),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.55, end: 1).animate(curved),
                alignment: Alignment(originX, below ? -1 : 1),
                child: panel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Saturation ×1.6, so the colours behind the glass stay lively.
const List<double> _saturate = [
  1.47244, -0.42912, -0.04332, 0, 0, //
  -0.12756, 1.17088, -0.04332, 0, 0, //
  -0.12756, -0.42912, 1.55668, 0, 0, //
  0, 0, 0, 1, 0, //
];
