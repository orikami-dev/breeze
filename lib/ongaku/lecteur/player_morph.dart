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
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass.dart';
import 'package:musify/ongaku/widgets/ongaku_mini_player.dart'
    show MiniPlayPauseButton;
import 'package:musify/widgets/song_artwork.dart';

/// Breeze 2.1: the player grows out of the mini player and shrinks back
/// into it (Orikami). The pill's frame, corners, artwork, title and artist
/// move to their places in the full player (full screen on phones, the
/// side panel on open foldables and tablets); a finger dragging the player
/// down drives the same motion backwards. Only transforms, opacities and
/// clips change per frame; no blur is animated.

/// The parts of the mini player that fly into the player.
enum OndeaMorphPart { frame, art, title, artist }

/// The pill's own corner radius, where the player starts from.
const double ondeaPillRadius = 18;

class _Entry {
  _Entry(this.context, this.text, this.style, this.radius);

  final BuildContext context;
  String? text;
  TextStyle? style;
  double radius;
}

/// The widgets registered for each part, newest last: during a switch
/// (a new song, the queue opening) the new one wins.
class _Registry {
  final _entries = <OndeaMorphPart, List<_Entry>>{};

  _Entry? operator [](OndeaMorphPart part) {
    final list = _entries[part];
    if (list == null) return null;
    for (var i = list.length - 1; i >= 0; i--) {
      if (list[i].context.mounted) return list[i];
    }
    return null;
  }

  void add(OndeaMorphPart part, _Entry entry) =>
      (_entries[part] ??= []).add(entry);

  void remove(OndeaMorphPart part, _Entry entry) =>
      _entries[part]?.remove(entry);
}

/// The mini player's parts, where the player grows from.
final _anchors = _Registry();

/// Marks a part of the mini player for the morph.
class OndeaMorphAnchor extends StatefulWidget {
  const OndeaMorphAnchor({
    super.key,
    required this.part,
    required this.child,
    this.text,
    this.style,
    this.radius = 0,
  });

  final OndeaMorphPart part;
  final Widget child;

  /// For a title or an artist: its text and style, drawn while flying.
  final String? text;
  final TextStyle? style;

  /// For the frame and the artwork: their corner radius.
  final double radius;

  @override
  State<OndeaMorphAnchor> createState() => _OndeaMorphAnchorState();
}

class _OndeaMorphAnchorState extends State<OndeaMorphAnchor> {
  late final _entry = _Entry(context, widget.text, widget.style, widget.radius);

  @override
  void initState() {
    super.initState();
    _anchors.add(widget.part, _entry);
  }

  @override
  void didUpdateWidget(OndeaMorphAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry
      ..text = widget.text
      ..style = widget.style
      ..radius = widget.radius;
  }

  @override
  void dispose() {
    _anchors.remove(widget.part, _entry);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Marks where a part lands in the player. Hidden while its copy flies.
class OndeaMorphTarget extends StatefulWidget {
  const OndeaMorphTarget({
    super.key,
    required this.part,
    required this.child,
    this.text,
    this.style,
    this.radius = 0,
  });

  final OndeaMorphPart part;
  final Widget child;
  final String? text;
  final TextStyle? style;
  final double radius;

  @override
  State<OndeaMorphTarget> createState() => _OndeaMorphTargetState();
}

class _OndeaMorphTargetState extends State<OndeaMorphTarget> {
  late final _entry = _Entry(context, widget.text, widget.style, widget.radius);
  _Registry? _registry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final registry = _MorphScope.maybeOf(context)?.targets;
    if (registry != _registry) {
      _registry?.remove(widget.part, _entry);
      _registry = registry?..add(widget.part, _entry);
    }
  }

  @override
  void didUpdateWidget(OndeaMorphTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry
      ..text = widget.text
      ..style = widget.style
      ..radius = widget.radius;
  }

  @override
  void dispose() {
    _registry?.remove(widget.part, _entry);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flying = _MorphScope.maybeOf(context)?.flying ?? false;
    return Opacity(opacity: flying ? 0 : 1, child: widget.child);
  }
}

class _MorphScope extends InheritedWidget {
  const _MorphScope({
    required this.targets,
    required this.flying,
    required super.child,
  });

  final _Registry targets;
  final bool flying;

  static _MorphScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MorphScope>();

  @override
  bool updateShouldNotify(_MorphScope oldWidget) =>
      flying != oldWidget.flying || targets != oldWidget.targets;
}

/// The player's route: transparent, its motion drawn by [OndeaPlayerMorph].
/// While it is there (opening, open or closing) the mini player hides
/// ([covering]): the player is the pill, grown.
class OndeaPlayerRoute extends PageRoute<void> {
  OndeaPlayerRoute({required this.builder, this.reduced = false});

  final WidgetBuilder builder;

  /// The system's "remove animations": a short fade, nothing flies.
  final bool reduced;

  /// True while a player route is on screen: the mini player hides.
  static final covering = ValueNotifier<bool>(false);
  static int _live = 0;
  bool _counted = false;

  /// True while a finger drives the morph, until it lands: the page then
  /// follows the raw progress, with no curve, so it stays under the finger.
  final linear = ValueNotifier<bool>(false);

  late final CurvedAnimation _curved = CurvedAnimation(
    parent: animation!,
    curve: OngakuMotion.settle,
    reverseCurve: OngakuMotion.settleBack,
  );

  /// Where the morph is: 0 the pill, 1 the player.
  late final Animation<double> progress = _Progress(this);

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get opaque => false;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      reduced ? OngakuMotion.quick : OngakuMotion.morph;

  @override
  Duration get reverseTransitionDuration =>
      reduced ? OngakuMotion.fast : OngakuMotion.morphBack;

  // The page under it stays still (no parallax of a page route).
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;

  @override
  void install() {
    super.install();
    _count(true);
    controller!.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status.isCompleted || status.isDismissed) linear.value = false;
    if (status.isDismissed && !isActive) _count(false);
  }

  @override
  void dispose() {
    _count(false);
    _curved.dispose();
    linear.dispose();
    super.dispose();
  }

  /// True while an open player covers the whole screen: the bars under it
  /// stop blurring a page nobody sees through them.
  static final hidesBars = ValueNotifier<bool>(false);
  bool _hides = false;
  static int _hiding = 0;

  void _setHidesBars(bool on) {
    if (on == _hides) return;
    _hides = on;
    _hiding += on ? 1 : -1;
    _later(() => hidesBars.value = _hiding > 0);
  }

  /// Never in the middle of a build: the bars listen.
  static void _later(VoidCallback apply) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  void _count(bool on) {
    if (on == _counted) return;
    _counted = on;
    _live += on ? 1 : -1;
    _later(() => covering.value = _live > 0);
  }

  /// A finger takes the player: it stops where it is seen.
  void dragStart() {
    final c = controller!;
    if (!isCurrent) return;
    final seen = progress.value;
    c.stop();
    linear.value = true;
    c.value = seen.clamp(0.02, 1.0);
  }

  /// [delta]: the share of the way to the pill the finger went (down: +).
  void dragUpdate(double delta) {
    if (!linear.value || !isCurrent) return;
    final c = controller!;
    c.value = (c.value - delta).clamp(0.02, 1.0);
  }

  /// [velocity]: shares of the way per second (down: +). Closes past the
  /// middle or when flung down, otherwise grows back.
  void dragEnd(double velocity) {
    // Closed meanwhile (the back key): it goes on closing.
    if (!linear.value || !isActive) return;
    final c = controller!;
    // Another route came over the player meanwhile: it only grows back.
    final close =
        isCurrent && (velocity > 1.6 || (velocity > -1.6 && c.value < 0.7));
    if (close) {
      final from = c.value;
      navigator?.pop();
      c.animateBack(
        0,
        duration: reverseTransitionDuration * from,
        curve: OngakuMotion.curve,
      );
    } else {
      _growBack();
    }
  }

  /// Breeze 2.3: the finger's player left the screen before the finger let
  /// go (the screen folded or unfolded under it): it grows back.
  void dragCancel() {
    if (isActive && linear.value) _growBack();
  }

  void _growBack() {
    final c = controller!;
    if (c.value >= 1) {
      // Breeze 2.3: the finger went up, or did not move: the player never
      // left its place, so no animation ends and tells that it landed.
      // [linear] stayed on, and the flying artwork, title and artist with
      // it, drawn over the queue once it opened (Orikami).
      linear.value = false;
      return;
    }
    c.animateTo(
      1,
      duration: transitionDuration * (1 - c.value),
      curve: OngakuMotion.curve,
    );
  }

  /// The progress of the player route around [context], or the route's
  /// own animation, eased, for another route.
  static Animation<double> progressOf(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route is OndeaPlayerRoute) return route.progress;
    return CurvedAnimation(
      parent: route?.animation ?? kAlwaysCompleteAnimation,
      curve: OngakuMotion.settle,
    );
  }
}

class _Progress extends Animation<double>
    with AnimationWithParentMixin<double> {
  _Progress(this.route);

  final OndeaPlayerRoute route;

  @override
  Animation<double> get parent => route.animation!;

  @override
  double get value =>
      route.linear.value ? route.animation!.value : route._curved.value;
}

/// The player as the mini player grown: a frame that goes from the pill's
/// place and corners to [target] and [radius], the pill's glass giving way
/// to the player's [background], the player's [child] (laid out once at
/// its full size, only scaled) fading in, and the artwork, title and artist
/// flying from the pill to their places ([OndeaMorphTarget]).
class OndeaPlayerMorph extends StatefulWidget {
  const OndeaPlayerMorph({
    super.key,
    required this.metadata,
    required this.target,
    required this.radius,
    required this.background,
    required this.child,
    this.movingRadius,
    this.panel = false,
    this.backdropBlur = 0,
  });

  final MediaItem metadata;

  /// Where the player rests, in this widget's box.
  final Rect target;

  /// Its corners at rest.
  final BorderRadius radius;

  /// Its corners while it moves, when not [radius] (full screen: rounded
  /// like the screen while it grows, square once there).
  final BorderRadius? movingRadius;

  /// The side panel: a soft shadow and a rim of light on its rounded edge.
  final bool panel;

  /// Blur of the page behind the frame, under [background] (0: none). One
  /// blur at a constant strength for the whole frame: its layers only fade
  /// over it, so no blur is ever animated or stacked.
  final double backdropBlur;

  final Widget background;
  final Widget child;

  /// The moving frame (for tests).
  static const frameKey = ValueKey('ondea-player-frame');

  @override
  State<OndeaPlayerMorph> createState() => _OndeaPlayerMorphState();
}

class _OndeaPlayerMorphState extends State<OndeaPlayerMorph> {
  final _targets = _Registry();
  final _content = GlobalKey();

  /// The pill's parts, as last seen (it may be gone when the player closes).
  final _origin = <OndeaMorphPart, (Rect, _Entry)>{};

  late Widget _art;

  /// The player while the frame moves: one picture of it, scaled, instead
  /// of every text and icon laid out again at each size.
  final _picture = SnapshotController();

  OndeaPlayerRoute? _watched;

  /// A finger drags this frame.
  bool _held = false;

  @override
  void initState() {
    super.initState();
    _art = _flyingArt(widget.metadata);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = _route;
    if (route != _watched) {
      _unwatch();
      _watched = route;
      route?.animation?.addStatusListener(_onRouteStatus);
      route?.linear.addListener(_updateCover);
      _updateCover();
    }
  }

  void _unwatch() {
    _watched?.animation?.removeStatusListener(_onRouteStatus);
    _watched?.linear.removeListener(_updateCover);
    _watched = null;
  }

  void _onRouteStatus(AnimationStatus status) => _updateCover();

  /// Tells the bars when the open player hides them whole.
  void _updateCover() {
    final route = _watched;
    route?._setHidesBars(
      mounted &&
          !widget.panel &&
          (route.animation?.isCompleted ?? false) &&
          !route.linear.value,
    );
  }

  @override
  void dispose() {
    final route = _watched;
    _unwatch();
    route?._setHidesBars(false);
    if (_held && route != null) {
      // Breeze 2.3: gone under the finger (the screen folded): no end of
      // the drag will come.
      SchedulerBinding.instance.addPostFrameCallback((_) => route.dragCancel());
    }
    _picture.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(OndeaPlayerMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.metadata.id != widget.metadata.id) {
      _art = _flyingArt(widget.metadata);
      _origin.clear();
    }
  }

  /// The artwork while it flies: the pill's small one, then the player's
  /// big one over it once loaded; only scaled while flying.
  Widget _flyingArt(MediaItem metadata) => Stack(
    fit: StackFit.expand,
    children: [
      SongArtworkWidget(metadata: metadata, size: 46, borderRadius: 0),
      SongArtworkWidget(metadata: metadata, size: 320, borderRadius: 0),
    ],
  );

  /// [box]'s rect in this widget's box.
  Rect? _rectOf(RenderObject? box, {RenderObject? ancestor}) {
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: ancestor);
    final bottomRight = box.localToGlobal(
      box.size.bottomRight(Offset.zero),
      ancestor: ancestor,
    );
    if (ancestor != null) return Rect.fromPoints(topLeft, bottomRight);
    final self = context.findRenderObject();
    if (self is! RenderBox || !self.hasSize) {
      return Rect.fromPoints(topLeft, bottomRight);
    }
    return Rect.fromPoints(
      self.globalToLocal(topLeft),
      self.globalToLocal(bottomRight),
    );
  }

  (Rect, _Entry)? _originOf(OndeaMorphPart part) {
    final entry = _anchors[part];
    final rect = entry == null
        ? null
        : _rectOf(entry.context.findRenderObject());
    if (entry != null && rect != null && !rect.isEmpty) {
      _origin[part] = (rect, entry);
    }
    return _origin[part];
  }

  (Rect, _Entry)? _targetOf(OndeaMorphPart part) {
    final entry = _targets[part];
    final content = _content.currentContext?.findRenderObject();
    if (entry == null || content == null) return null;
    final rect = _rectOf(entry.context.findRenderObject(), ancestor: content);
    if (rect == null || rect.isEmpty) return null;
    return (rect.shift(widget.target.topLeft), entry);
  }

  OndeaPlayerRoute? get _route {
    final route = ModalRoute.of(context);
    return route is OndeaPlayerRoute ? route : null;
  }

  @override
  Widget build(BuildContext context) {
    final route = _route;
    final progress = OndeaPlayerRoute.progressOf(context);
    final reduced = route?.reduced ?? OngakuMotion.reduced(context);
    final size = MediaQuery.sizeOf(context);

    // The player at its full size, only scaled while the frame moves.
    final content = RepaintBoundary(
      child: SnapshotWidget(
        controller: _picture,
        mode: SnapshotMode.permissive,
        child: SizedBox.fromSize(
          size: widget.target.size,
          child: KeyedSubtree(key: _content, child: widget.child),
        ),
      ),
    );

    return AnimatedBuilder(
      animation: Listenable.merge([progress, ?route?.linear]),
      child: content,
      builder: (context, content) {
        final t = progress.value;
        // Breeze 2.3: at its place the player is at rest, a finger on it
        // or not: nothing flies over it and it is no picture.
        final moving = t < 1;
        final frame = reduced ? null : _originOf(OndeaMorphPart.frame);
        final origin =
            frame?.$1 ??
            // No pill to grow from: the player rises from below.
            widget.target.shift(Offset(0, size.height - widget.target.top));
        final rect = reduced
            ? widget.target
            : Rect.lerp(origin, widget.target, t)!;
        final pillRadius = BorderRadius.circular(
          frame?.$2.radius ?? ondeaPillRadius,
        );
        final radius = !moving
            ? widget.radius
            : BorderRadius.lerp(
                frame == null
                    ? widget.movingRadius ?? widget.radius
                    : pillRadius,
                widget.movingRadius ?? widget.radius,
                t.clamp(0.0, 1.0),
              )!;
        final flying = moving && frame != null && !reduced;

        // The pill's glass gives way to the player's colours, then the
        // player shows; the pill's buttons go first.
        double phase(double from, double to) =>
            ((t - from) / (to - from)).clamp(0.0, 1.0);
        final glass = flying ? 1 - phase(0.15, 0.55) : 0.0;
        final background = reduced || frame == null ? t : phase(0, 0.4);
        final player = reduced ? t : phase(frame == null ? 0 : 0.3, 0.9);
        final pillButtons = flying ? 1 - phase(0, 0.25) : 0.0;
        // A picture of the player as long as the frame moves and it shows.
        _picture.allowSnapshotting = moving && !reduced && player > 0;

        final distance = math.max(160, origin.top - widget.target.top);
        Widget frameBox = ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (widget.backdropBlur > 0)
                BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: widget.backdropBlur,
                    sigmaY: widget.backdropBlur,
                  ),
                  child: const SizedBox.expand(),
                ),
              // The pill's glass over that blur: its tint alone.
              Opacity(
                opacity: glass,
                child: const GlassSurface(
                  showShadow: false,
                  blur: false,
                  child: SizedBox.expand(),
                ),
              ),
              Opacity(opacity: background, child: widget.background),
              Opacity(
                opacity: pillButtons,
                child: Align(
                  alignment: Alignment.topRight,
                  child: _PillButtons(height: frame?.$1.height ?? 64),
                ),
              ),
              Opacity(
                opacity: player,
                child: FittedBox(
                  fit: BoxFit.fitWidth,
                  alignment: Alignment.topCenter,
                  child: content,
                ),
              ),
            ],
          ),
        );
        if (widget.panel) {
          frameBox = CustomPaint(
            foregroundPainter: _RimPainter(radius: radius),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28 * background),
                    blurRadius: 32,
                    offset: const Offset(-6, 0),
                  ),
                ],
              ),
              child: frameBox,
            ),
          );
        }
        frameBox = GestureDetector(
          key: OndeaPlayerMorph.frameKey,
          onVerticalDragStart: (_) {
            _held = true;
            route?.dragStart();
          },
          onVerticalDragUpdate: (d) {
            if (route != null) {
              route.dragUpdate(d.delta.dy / distance);
            }
          },
          onVerticalDragEnd: (d) {
            _held = false;
            final v = (d.primaryVelocity ?? 0) / distance;
            if (route != null) {
              route.dragEnd(v);
            } else if (v > 1) {
              Navigator.of(context).maybePop();
            }
          },
          child: frameBox,
        );

        return _MorphScope(
          targets: _targets,
          flying: flying,
          // The app's text style for the flying title (no Material above
          // the player's route).
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                Positioned.fromRect(rect: rect, child: frameBox),
                if (flying) ..._flights(t),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The artwork, title and artist on their way.
  List<Widget> _flights(double t) {
    final flights = <Widget>[];
    final k = t.clamp(0.0, 1.0);

    final art = _originOf(OndeaMorphPart.art);
    if (art != null) {
      final to = _targetOf(OndeaMorphPart.art);
      final rect = to == null ? art.$1 : Rect.lerp(art.$1, to.$1, t)!;
      final radius = lerpDouble(
        art.$2.radius,
        to?.$2.radius ?? art.$2.radius,
        k,
      )!;
      flights.add(
        Positioned.fromRect(
          rect: rect,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3 * k),
                    blurRadius: 30 * k,
                    offset: Offset(0, 12 * k),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: _art,
              ),
            ),
          ),
        ),
      );
    }

    for (final part in const [OndeaMorphPart.title, OndeaMorphPart.artist]) {
      final from = _originOf(part);
      final to = _targetOf(part);
      if (from == null || to == null) continue;
      final text = to.$2.text ?? from.$2.text;
      if (text == null || text.isEmpty) continue;
      final style = TextStyle.lerp(from.$2.style, to.$2.style, k);
      final topLeft = Offset.lerp(from.$1.topLeft, to.$1.topLeft, t)!;
      final width = lerpDouble(from.$1.width, to.$1.width, k)!;
      flights.add(
        Positioned(
          left: topLeft.dx,
          top: topLeft.dy,
          width: math.max(1, width),
          child: IgnorePointer(
            child: Text(
              text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: style,
            ),
          ),
        ),
      );
    }
    return flights;
  }
}

/// The pill's play and next buttons, which fade as the player grows.
class _PillButtons extends StatelessWidget {
  const _PillButtons({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    // The same buttons, at the same places, as in the pill.
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayPauseButton(),
              SizedBox.square(
                dimension: 48,
                child: Icon(Icons.fast_forward_rounded, size: 34, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The side panel's rounded edge catches the light, like the glass of the
/// bars: a bright hairline on the side facing the middle of the screen.
class _RimPainter extends CustomPainter {
  _RimPainter({required this.radius});

  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    canvas.drawRRect(
      radius.toRRect(rect),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.08),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.06, 0.2],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RimPainter oldDelegate) => oldDelegate.radius != radius;
}
