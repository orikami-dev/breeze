/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1: the light interface of a TV, one switch for the whole app.
///
/// A TV's graphics chip is far weaker than a phone's (Orikami's: a Mali-G52
/// at 1080p, about 550 MB of free memory) and it draws the whole screen
/// again for every frame of an animation. So while [BreezeTvMotion.lite]
/// (a TV):
///
/// * every page comes in the same cheap way ([BreezeTvMotion.transition]):
///   the page left disappears at once, the new one is drawn whole from the
///   first frame under a veil of the background colour that clears in
///   [BreezeTvMotion.pageIn]; Back is a cut. No slide, no cross-fade (the
///   « images fantômes »), no parallax, no shadow.
/// * the glass has no blur ([BreezeTvMotion.blur]) and no shadow
///   ([BreezeTvMotion.shadows]): an opaque tinted surface.
/// * `BreezeTvLayer` turns the system's « remove animations » on, which the
///   app's helpers already follow (sheets and dialogs as a short fade,
///   still artwork and backgrounds, the cover's colour at once).
/// * pictures are decoded at the size they are shown
///   (`OngakuCoverImage`, [breezeTvDecodeSize]) and the image cache is kept
///   small ([BreezeTvMotion.applyImageBudget]).
///
/// Phones, foldables, tablets and cars never see any of it.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageRoute, CupertinoPageTransitionsBuilder;
import 'package:go_router/go_router.dart' show CustomTransitionPage;
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';

abstract final class BreezeTvMotion {
  /// True on a TV: effects off, cheap transitions.
  static bool get lite => BreezeTv.active.value;

  /// The new page's veil clears in this time.
  static const pageIn = Duration(milliseconds: 120);

  /// The card or button the remote moves to grows in this time.
  static const focus = Duration(milliseconds: 90);

  /// A row or a page scrolls to the remote in this time.
  static const scroll = Duration(milliseconds: 160);

  /// Glass with its blurred copy of what is behind (false on a TV).
  static bool get blur => !lite;

  /// Soft shadows under glass, cards and buttons (false on a TV).
  static bool get shadows => !lite;

  /// The image cache on a TV: 48 MB and 160 pictures (Flutter's default
  /// is 100 MB and 1000), about two pages of covers at the size shown.
  static const imageCacheBytes = 48 << 20;
  static const imageCacheCount = 160;

  /// Keeps the decoded pictures within the TV's budget.
  static void applyImageBudget() {
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = imageCacheBytes
      ..maximumSize = imageCacheCount;
  }

  /// The transition of every page on a TV (`transitionsBuilder`).
  static Widget transition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _BreezeTvPageIn(
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    child: child,
  );

  /// Hides the page under a page coming in (`delegatedTransition`): a
  /// route that would not follow the new page's transition otherwise (a
  /// `MaterialPageRoute` under a `CupertinoPageRoute`) still stops being
  /// drawn from the first frame.
  static Widget? covered(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) => _BreezeTvCovered(
    secondaryAnimation: secondaryAnimation,
    child: child ?? const SizedBox.shrink(),
  );

  /// A page of the router with the TV's transition.
  static Page<T> page<T>({
    required LocalKey key,
    required Widget child,
    String? name,
    Object? arguments,
  }) => CustomTransitionPage<T>(
    key: key,
    name: name,
    arguments: arguments,
    child: child,
    transitionDuration: pageIn,
    reverseTransitionDuration: Duration.zero,
    transitionsBuilder: transition,
  );
}

/// The app's page route (the iOS slide), with the TV's transition while
/// [BreezeTvMotion.lite]. Use it instead of `CupertinoPageRoute`.
class BreezePageRoute<T> extends CupertinoPageRoute<T> {
  BreezePageRoute({
    required super.builder,
    super.settings,
    super.fullscreenDialog,
    super.maintainState,
  });

  @override
  Duration get transitionDuration =>
      BreezeTvMotion.lite ? BreezeTvMotion.pageIn : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      BreezeTvMotion.lite ? Duration.zero : super.reverseTransitionDuration;

  @override
  Color? get barrierColor => BreezeTvMotion.lite ? null : super.barrierColor;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      BreezeTvMotion.lite ? BreezeTvMotion.covered : super.delegatedTransition;

  /// On a TV, any page coming over this one hides it (the iOS route only
  /// follows iOS routes).
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      BreezeTvMotion.lite
      ? nextRoute is PageRoute && !nextRoute.fullscreenDialog
      : super.canTransitionTo(nextRoute);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => BreezeTvMotion.lite
      ? BreezeTvMotion.transition(context, animation, secondaryAnimation, child)
      : super.buildTransitions(context, animation, secondaryAnimation, child);
}

/// The theme's page transitions (`MaterialPageRoute`): the iOS slide, or
/// the TV's transition while [BreezeTvMotion.lite].
class BreezePageTransitionsBuilder extends PageTransitionsBuilder {
  const BreezePageTransitionsBuilder();

  static const _phone = CupertinoPageTransitionsBuilder();

  @override
  Duration get transitionDuration =>
      BreezeTvMotion.lite ? BreezeTvMotion.pageIn : _phone.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      BreezeTvMotion.lite ? Duration.zero : _phone.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      BreezeTvMotion.lite ? BreezeTvMotion.covered : _phone.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => BreezeTvMotion.lite
      ? BreezeTvMotion.transition(context, animation, secondaryAnimation, child)
      : _phone.buildTransitions<T>(
          route,
          context,
          animation,
          secondaryAnimation,
          child,
        );
}

/// The size in pixels to decode a picture shown in a box of [width] x
/// [height] logical pixels so that it still covers the box (BoxFit.cover),
/// or null when the box is unbounded. Only one side is given, the picture
/// keeps its shape: the height for a square or tall box (a 16:9 cover is
/// then wide enough too), the width for a wide one. Rounded up to 64 px so
/// the cards of a page share their decoded copies.
({int? width, int? height})? breezeTvDecodeSize(
  double width,
  double height,
  double devicePixelRatio,
) {
  int bucket(double logical) =>
      math.max(64, ((logical * devicePixelRatio) / 64).ceil() * 64);
  final w = width.isFinite && width > 0 ? width : null;
  final h = height.isFinite && height > 0 ? height : null;
  if (h != null && (w == null || h >= w)) {
    return (width: null, height: bucket(h));
  }
  if (w != null) return (width: bucket(w), height: null);
  return null;
}

/// The TV page transition: see [BreezeTvMotion].
class _BreezeTvPageIn extends StatelessWidget {
  const _BreezeTvPageIn({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    // The same widgets on every frame: the page keeps its state.
    return _BreezeTvCovered(
      secondaryAnimation: secondaryAnimation,
      child: ColoredBox(
        color: background,
        child: CustomPaint(
          foregroundPainter: _Veil(animation, background),
          child: child,
        ),
      ),
    );
  }
}

/// A page with another page over it is no longer drawn, from the very
/// first frame (the push starts the animation before that frame; the page
/// coming in is opaque anyway). Back over it (a cut on a TV): drawn again
/// at once.
class _BreezeTvCovered extends StatefulWidget {
  const _BreezeTvCovered({
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_BreezeTvCovered> createState() => _BreezeTvCoveredState();
}

class _BreezeTvCoveredState extends State<_BreezeTvCovered> {
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _listen(widget.secondaryAnimation);
    _covered = _isCovered;
  }

  void _listen(Animation<double> animation) => animation
    ..addListener(_update)
    ..addStatusListener(_onStatus);

  void _forget(Animation<double> animation) => animation
    ..removeListener(_update)
    ..removeStatusListener(_onStatus);

  @override
  void didUpdateWidget(_BreezeTvCovered oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.secondaryAnimation != widget.secondaryAnimation) {
      _forget(oldWidget.secondaryAnimation);
      _listen(widget.secondaryAnimation);
      _covered = _isCovered;
    }
  }

  @override
  void dispose() {
    _forget(widget.secondaryAnimation);
    super.dispose();
  }

  bool get _isCovered =>
      widget.secondaryAnimation.status != AnimationStatus.dismissed ||
      widget.secondaryAnimation.value > 0;

  void _onStatus(AnimationStatus status) => _update();

  void _update() {
    final covered = _isCovered;
    if (covered != _covered && mounted) setState(() => _covered = covered);
  }

  @override
  Widget build(BuildContext context) =>
      Offstage(offstage: _covered, child: widget.child);
}

/// The background colour over the new page, clearing as it comes in: a
/// fade without an offscreen copy of the page (an Opacity would draw the
/// whole page twice on every frame).
class _Veil extends CustomPainter {
  _Veil(this.animation, this.color) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t >= 1 || animation.status == AnimationStatus.reverse) return;
    final alpha = 1 - Curves.easeOut.transform(t.clamp(0.0, 1.0));
    if (alpha <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = color.withValues(alpha: color.a * alpha),
    );
  }

  @override
  bool shouldRepaint(_Veil old) =>
      old.animation != animation || old.color != color;
}
