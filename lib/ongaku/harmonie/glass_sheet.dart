/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass.dart';

/// Breeze 2.3 « harmonie »: the one glass surface of every sheet, menu and
/// popover outside the player. It is the glass of the dock and the mini
/// player ([GlassSurface], the same grouped blur: one blur pass for all of
/// them), a little denser so long texts stay readable, and it takes the
/// colours of an artwork when it is given one.

/// From this width on, a sheet is a popover of bounded width (open
/// foldable, tablets) rather than a sheet across the bottom.
const ondeaWideSheetWidth = 600.0;

/// Corner radius of the glass sheets, popovers and dialogs.
const ondeaGlassRadius = 28.0;

/// The colours of [artUri]'s artwork for [OndeaGlassPanel.tint]: null at
/// first, then the palette once it is read (from the cache at once when the
/// artwork was seen before). Never throws; stays null without an artwork.
ValueNotifier<ArtworkPalette?> ondeaArtworkTint(Uri? artUri) {
  final tint = ValueNotifier<ArtworkPalette?>(null);
  final text = artUri?.toString() ?? '';
  if (artUri == null || text.isEmpty || text == 'null') return tint;
  unawaited(
    paletteForArtwork(artUri).then((palette) {
      if (palette != null) tint.value = palette;
    }, onError: (_) {}),
  );
  return tint;
}

/// The glass panel: [GlassSurface] with a veil of the page's colour (so a
/// whole menu reads well over any page) and, when [tint] has a palette, a
/// wash of the artwork's colours. Its texts and icons take the theme's
/// colours: light glass and dark text by day, dark glass by night.
class OndeaGlassPanel extends StatelessWidget {
  const OndeaGlassPanel({
    super.key,
    required this.child,
    this.tint,
    this.radius = ondeaGlassRadius,
    this.blur = true,
  });

  final Widget child;
  final ValueListenable<ArtworkPalette?>? tint;
  final double radius;
  final bool blur;

  /// The veil over the glass, in the page's card colour.
  static Color veilOf(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    return dark
        ? colorScheme.surfaceContainerLow.withValues(alpha: 0.5)
        : Colors.white.withValues(alpha: 0.46);
  }

  /// The wash of [palette] over the veil: strong at the top left, where
  /// the artwork sits, fading out.
  static Gradient washOf(ArtworkPalette palette, {required bool dark}) {
    final colors = palette.colors;
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? [
              _vivid(colors[2], 0.5).withValues(alpha: 0.62),
              _vivid(colors[1], 0.4).withValues(alpha: 0.4),
              colors[0].withValues(alpha: 0.3),
            ]
          : [
              _vivid(colors[2], 0.55).withValues(alpha: 0.26),
              _vivid(colors[1], 0.5).withValues(alpha: 0.14),
              _vivid(colors[0], 0.5).withValues(alpha: 0.06),
            ],
      stops: const [0, 0.5, 1],
    );
  }

  /// The palette's colours are darkened for the player's white text; a
  /// wash wants them livelier.
  static Color _vivid(Color color, double lightness) {
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withLightness(math.max(hsl.lightness, lightness).clamp(0.0, 1.0))
        .withSaturation(math.min(1, hsl.saturation * 1.15))
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    final tint = this.tint;
    return GlassSurface(
      borderRadius: radius,
      blur: blur,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(child: ColoredBox(color: veilOf(context))),
          if (tint != null)
            Positioned.fill(
              // The colours may arrive after the sheet opened: they fade
              // in on this leaf alone.
              child: RepaintBoundary(
                child: ValueListenableBuilder<ArtworkPalette?>(
                  valueListenable: tint,
                  builder: (context, palette, _) => AnimatedOpacity(
                    opacity: palette == null ? 0 : 1,
                    duration: OngakuMotion.of(context, OngakuMotion.medium),
                    curve: OngakuMotion.curve,
                    child: palette == null
                        ? const SizedBox.expand()
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: washOf(palette, dark: dark),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            // The veil makes the panel dense enough: no halo behind its
            // texts and icons (the bars' glass adds one).
            child: DefaultTextStyle.merge(
              style: TextStyle(color: colorScheme.onSurface, shadows: const []),
              child: IconTheme.merge(
                data: const IconThemeData(shadows: []),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The small bar at the top of a sheet that can be pulled down.
class OndeaSheetHandle extends StatelessWidget {
  const OndeaSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: 8, bottom: 4),
        decoration: BoxDecoration(
          color: colorScheme.onSurface.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// Dim behind a glass sheet, popover or dialog: enough to set it apart,
/// little enough to keep the page in sight through the glass.
Color ondeaGlassBarrier(BuildContext context) => Colors.black.withValues(
  alpha: Theme.of(context).brightness == Brightness.dark ? 0.42 : 0.26,
);

/// Opens a glass sheet with [builder] as its content.
///
/// On a phone and on the cover screen it floats at the bottom, with a
/// handle, and can be pulled down. From [ondeaWideSheetWidth] on (open
/// foldable, tablets) it is a popover [width] wide: next to [anchor] (the
/// context of the button it opens from) when there is one, else in the
/// middle. [tint] gives it the colours of an artwork ([ondeaArtworkTint]).
///
/// The content scrolls when it is taller than the room ([scrollable]); a
/// content with its own scrolling list passes false and gets a bounded
/// height.
Future<T?> showOndeaGlassSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  BuildContext? anchor,
  ValueListenable<ArtworkPalette?>? tint,
  double width = 380,
  bool scrollable = true,
  bool handle = true,
  EdgeInsets padding = const EdgeInsets.fromLTRB(14, 2, 14, 14),
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final screen = MediaQuery.sizeOf(context);
  if (screen.width >= ondeaWideSheetWidth) {
    return navigator.push<T>(
      OndeaGlassPopoverRoute<T>(
        anchor: ondeaAnchorRect(anchor, navigator),
        builder: builder,
        width: width,
        tint: tint,
        scrollable: scrollable,
        padding: padding.copyWith(top: 14),
        theme: Theme.of(context),
      ),
    );
  }
  final reduced = OngakuMotion.reduced(context);
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: ondeaGlassBarrier(context),
    sheetAnimationStyle: reduced ? ondeaReducedAnimation : ondeaSheetAnimation,
    builder: (sheet) {
      final media = MediaQuery.of(sheet);
      final inset = math.max(media.viewPadding.bottom, media.padding.bottom);
      final top = math.max(media.viewPadding.top, media.padding.top);
      final room = media.size.height - top - media.viewInsets.bottom - 24;
      final body = Padding(
        padding: padding,
        child: Builder(builder: builder),
      );
      return Padding(
        padding: EdgeInsets.fromLTRB(
          10 + media.viewPadding.left,
          0,
          10 + media.viewPadding.right,
          10 + math.max(inset, media.viewInsets.bottom),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: math.max(160, room * 0.9)),
          child: OndeaGlassPanel(
            tint: tint,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (handle)
                  const OndeaSheetHandle()
                else
                  const SizedBox(height: 12),
                Flexible(
                  child: scrollable ? SingleChildScrollView(child: body) : body,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// `showModalBottomSheet` on the app's glass: the same call (the caller
/// builds the whole content, with its own title, list and `SafeArea`), on
/// a floating pane of glass with the app's handle, instead of Material's
/// flat sheet. On a wide screen the pane keeps a bounded width in the
/// middle. [isScrollControlled] false keeps Material's 9/16 of the screen
/// at most.
Future<T?> showOndeaModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useRootNavigator = true,
  bool showDragHandle = true,
  bool useSafeArea = false,
  bool isDismissible = true,
  AnimationStyle? sheetAnimationStyle,
  double maxWidth = 560,
}) {
  final reduced = OngakuMotion.reduced(context);
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    isDismissible: isDismissible,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    constraints: const BoxConstraints(),
    barrierColor: ondeaGlassBarrier(context),
    sheetAnimationStyle: reduced
        ? ondeaReducedAnimation
        : sheetAnimationStyle ?? ondeaSheetAnimation,
    builder: (sheet) => OndeaSheetFrame(
      handle: showDragHandle,
      maxWidth: maxWidth,
      heightFactor: isScrollControlled ? 0.9 : 9 / 16,
      child: Builder(builder: builder),
    ),
  );
}

/// The floating pane of glass of [showOndeaModalSheet]: margins that keep
/// it off the screen's edges, the system bar and the keyboard, the handle,
/// then the content, which no longer needs the system's bottom padding.
class OndeaSheetFrame extends StatelessWidget {
  const OndeaSheetFrame({
    super.key,
    required this.child,
    this.handle = true,
    this.maxWidth = 560,
    this.heightFactor = 0.9,
    this.tint,
  });

  final Widget child;
  final bool handle;
  final double maxWidth;
  final double heightFactor;
  final ValueListenable<ArtworkPalette?>? tint;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = math.max(media.viewPadding.bottom, media.padding.bottom);
    final top = math.max(media.viewPadding.top, media.padding.top);
    final room = media.size.height - top - media.viewInsets.bottom - 24;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        10 + media.viewPadding.left,
        0,
        10 + media.viewPadding.right,
        10 + math.max(inset, media.viewInsets.bottom),
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: math.max(160, room * heightFactor),
          ),
          child: OndeaGlassPanel(
            tint: tint,
            // The pane already stays clear of the system bars and of the
            // keyboard: its content must not make room for them again.
            child: MediaQuery(
              data: media
                  .removePadding(
                    removeTop: true,
                    removeBottom: true,
                    removeLeft: true,
                    removeRight: true,
                  )
                  .removeViewInsets(removeBottom: true),
              child: ListTileTheme.merge(
                tileColor: Colors.transparent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (handle)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: OndeaSheetHandle(),
                      )
                    else
                      const SizedBox(height: 12),
                    Flexible(child: child),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where [anchor]'s widget is on the screen of [navigator], or null.
Rect? ondeaAnchorRect(BuildContext? anchor, NavigatorState navigator) {
  if (anchor == null || !anchor.mounted) return null;
  final box = anchor.findRenderObject();
  final overlay = navigator.overlay?.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || overlay is! RenderBox) return null;
  return box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
}

/// Opens a small glass panel next to [anchor] (the context of the button),
/// on every screen size: menus and pickers of a few rows.
Future<T?> showOndeaGlassPopover<T>(
  BuildContext anchor, {
  required WidgetBuilder builder,
  double width = 280,
  ValueListenable<ArtworkPalette?>? tint,
  EdgeInsets padding = const EdgeInsets.all(8),
}) {
  final navigator = Navigator.of(anchor, rootNavigator: true);
  return navigator.push<T>(
    OndeaGlassPopoverRoute<T>(
      anchor: ondeaAnchorRect(anchor, navigator),
      builder: builder,
      width: width,
      tint: tint,
      padding: padding,
      radius: 22,
      theme: Theme.of(anchor),
    ),
  );
}

/// A glass panel over the app: next to [anchor], above or below it,
/// wherever it fits, or in the middle of the screen without one. It comes
/// into focus like the player's menus; a tap outside closes it.
class OndeaGlassPopoverRoute<T> extends PopupRoute<T> {
  OndeaGlassPopoverRoute({
    required this.builder,
    required this.theme,
    this.anchor,
    this.width = 380,
    this.tint,
    this.scrollable = true,
    this.padding = const EdgeInsets.all(14),
    this.radius = ondeaGlassRadius,
  });

  final WidgetBuilder builder;
  final ThemeData theme;
  final Rect? anchor;
  final double width;
  final ValueListenable<ArtworkPalette?>? tint;
  final bool scrollable;
  final EdgeInsets padding;
  final double radius;

  @override
  Color? get barrierColor => Colors.black.withValues(
    alpha: theme.brightness == Brightness.dark ? 0.42 : 0.26,
  );

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'close';

  @override
  Duration get transitionDuration => OngakuMotion.glassPanel;

  @override
  Duration get reverseTransitionDuration => OngakuMotion.quick;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final system = EdgeInsets.fromLTRB(
      math.max(media.viewPadding.left, media.padding.left),
      math.max(media.viewPadding.top, media.padding.top),
      math.max(media.viewPadding.right, media.padding.right),
      math.max(media.viewPadding.bottom, media.padding.bottom),
    );
    final safe = EdgeInsets.fromLTRB(
      12 + system.left,
      12 + system.top,
      12 + system.right,
      12 + math.max(system.bottom, media.viewInsets.bottom),
    );
    final body = Padding(
      padding: padding,
      child: Builder(builder: builder),
    );
    final panel = OndeaGlassPanel(
      tint: tint,
      radius: radius,
      child: scrollable ? SingleChildScrollView(child: body) : body,
    );
    final anchor = this.anchor;
    final reduced = OngakuMotion.reduced(context);
    // Grows out of its button; from the middle without one.
    final origin = anchor == null
        ? Alignment.center
        : Alignment(
            (anchor.center.dx / media.size.width * 2 - 1).clamp(-1.0, 1.0),
            (anchor.center.dy / media.size.height * 2 - 1).clamp(-1.0, 1.0),
          );
    return Theme(
      data: theme,
      child: CustomSingleChildLayout(
        delegate: _PopoverLayout(anchor: anchor, safe: safe, width: width),
        child: _PopoverReveal(
          animation: animation,
          alignment: origin,
          reduced: reduced,
          child: panel,
        ),
      ),
    );
  }
}

/// Fade and settle of a popover; the curve lives as long as the popover.
class _PopoverReveal extends StatefulWidget {
  const _PopoverReveal({
    required this.animation,
    required this.alignment,
    required this.reduced,
    required this.child,
  });

  final Animation<double> animation;
  final Alignment alignment;
  final bool reduced;
  final Widget child;

  @override
  State<_PopoverReveal> createState() => _PopoverRevealState();
}

class _PopoverRevealState extends State<_PopoverReveal> {
  late final _curved = CurvedAnimation(
    parent: widget.animation,
    curve: OngakuMotion.glass,
    reverseCurve: OngakuMotion.curveIn,
  );
  late final _fade = CurvedAnimation(
    parent: widget.animation,
    curve: const Interval(0, 0.6),
  );

  @override
  void dispose() {
    _curved.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final faded = FadeTransition(opacity: _fade, child: widget.child);
    if (widget.reduced) return faded;
    return FadeTransition(
      opacity: _fade,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.86, end: 1).animate(_curved),
        alignment: widget.alignment,
        child: widget.child,
      ),
    );
  }
}

/// Places a popover: under its anchor, its right edge on the anchor's;
/// above when there is more room there; over it when neither fits; in the
/// middle without an anchor. Always inside the safe area.
class _PopoverLayout extends SingleChildLayoutDelegate {
  const _PopoverLayout({
    required this.anchor,
    required this.safe,
    required this.width,
  });

  final Rect? anchor;
  final EdgeInsets safe;
  final double width;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final room = safe.deflateSize(constraints.biggest);
    final w = math.max(0, math.min(width, room.width)).toDouble();
    return BoxConstraints(
      minWidth: w,
      maxWidth: w,
      maxHeight: math.max(0, room.height),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = safe.left;
    final right = size.width - safe.right - childSize.width;
    final top = safe.top;
    final bottom = size.height - safe.bottom - childSize.height;
    final anchor = this.anchor;
    if (anchor == null) {
      return Offset(
        ((size.width - childSize.width) / 2).clamp(left, math.max(left, right)),
        ((size.height - childSize.height) / 2).clamp(
          top,
          math.max(top, bottom),
        ),
      );
    }
    final x = (anchor.right - childSize.width).clamp(
      left,
      math.max(left, right),
    );
    const gap = 8.0;
    final below = anchor.bottom + gap;
    final above = anchor.top - gap - childSize.height;
    final double y;
    if (below <= bottom) {
      y = below;
    } else if (above >= top) {
      y = above;
    } else {
      y = (anchor.center.dy - childSize.height / 2).clamp(
        top,
        math.max(top, bottom),
      );
    }
    return Offset(x.toDouble(), y);
  }

  @override
  bool shouldRelayout(_PopoverLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      safe != oldDelegate.safe ||
      width != oldDelegate.width;
}
