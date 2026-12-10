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

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/theme/ongaku_motion.dart';

/// Breeze 2.3 « harmonie »: the swipes of a song row, the same in every
/// list and in the queue. To the right, the favourite (the row springs
/// back). To the left, where a song can be taken out (a playlist of the
/// user, the queue, the favourites, the downloads, the history): it is
/// removed, with « Annuler » in a toast.
///
/// One look for both: the colour rises under the row with its icon, which
/// grows when the swipe has gone far enough, with a tick of the haptics at
/// that point.

/// How far a row must be swiped (share of its width) for the action.
const ondeaSwipeThreshold = 0.3;

/// A fast flick does it from this share of the width on.
const _flingFrom = 0.06;
const _flingSpeed = 700.0;

class OndeaSongSwipe extends StatefulWidget {
  const OndeaSongSwipe({
    super.key,
    required this.child,
    this.identity,
    this.onLike,
    this.liked,
    this.likeLabel,
    this.onRemove,
    this.removeLabel,
    this.removeIcon = Icons.remove_circle_outline_rounded,
    this.borderRadius,
  });

  final Widget child;

  /// What the row shows (the song's id): when it changes, the row is back
  /// in place (a list that reuses its rows).
  final Object? identity;

  /// Swipe to the right. Null: no such swipe.
  final Future<void> Function()? onLike;

  /// Whether the song is a favourite now (the icon under the row).
  final bool Function()? liked;
  final String? likeLabel;

  /// Swipe to the left: takes the song out. True when it left its list
  /// (the row then closes); false puts the row back. Null: no such swipe.
  final FutureOr<bool> Function()? onRemove;
  final String? removeLabel;
  final IconData removeIcon;

  final BorderRadius? borderRadius;

  @override
  State<OndeaSongSwipe> createState() => _OndeaSongSwipeState();
}

class _OndeaSongSwipeState extends State<OndeaSongSwipe>
    with TickerProviderStateMixin {
  /// Where the row is: share of its width, to the right when positive.
  late final _dx = AnimationController.unbounded(vsync: this);

  /// The row's height once removed: 1, then 0.
  late final _height = AnimationController(
    vsync: this,
    value: 1,
    duration: OngakuMotion.quick,
  );

  /// Which side shows under the row (1 favourite, -1 remove, 0 none) and
  /// whether the swipe is far enough.
  final _side = ValueNotifier<int>(0);
  final _armed = ValueNotifier<bool>(false);

  double _width = 1;
  bool _busy = false;
  Timer? _restore;

  bool get _canLike => widget.onLike != null;
  bool get _canRemove => widget.onRemove != null;

  @override
  void didUpdateWidget(OndeaSongSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.identity != oldWidget.identity) _reset();
  }

  void _reset() {
    _restore?.cancel();
    _busy = false;
    _dx
      ..stop()
      ..value = 0;
    _height
      ..stop()
      ..value = 1;
    _side.value = 0;
    _armed.value = false;
  }

  @override
  void dispose() {
    _restore?.cancel();
    _dx.dispose();
    _height.dispose();
    _side.dispose();
    _armed.dispose();
    super.dispose();
  }

  /// Right-to-left languages swipe the other way.
  double get _sign => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _start(DragStartDetails details) {
    if (_busy) return;
    _width = (context.size?.width ?? 1).clamp(1, double.infinity);
    _dx.stop();
  }

  void _update(DragUpdateDetails details) {
    if (_busy) return;
    var value = _dx.value + (details.primaryDelta ?? 0) / _width * _sign;
    if (!_canLike && value > 0) value = 0;
    if (!_canRemove && value < 0) value = 0;
    value = value.clamp(-1.0, 1.0);
    _dx.value = value;
    _side.value = value > 0
        ? 1
        : value < 0
        ? -1
        : 0;
    final armed = value.abs() >= ondeaSwipeThreshold;
    if (armed != _armed.value) {
      _armed.value = armed;
      // A tick when the swipe has gone far enough (and when it goes back).
      if (armed) unawaited(HapticFeedback.selectionClick());
    }
  }

  void _end(DragEndDetails details) {
    if (_busy) return;
    final value = _dx.value;
    final speed = (details.primaryVelocity ?? 0) * _sign;
    final flung =
        value.abs() >= _flingFrom &&
        speed.abs() >= _flingSpeed &&
        speed.sign == value.sign;
    if (value.abs() >= ondeaSwipeThreshold || flung) {
      value > 0 ? unawaited(_like()) : unawaited(_remove());
    } else {
      unawaited(_back());
    }
  }

  Future<void> _back() async {
    _armed.value = false;
    try {
      await _dx.animateTo(
        0,
        duration: OngakuMotion.of(context, const Duration(milliseconds: 220)),
        curve: OngakuMotion.curve,
      );
    } on TickerCanceled {
      return;
    }
    if (mounted && _dx.value == 0) _side.value = 0;
  }

  Future<void> _like() async {
    final like = widget.onLike;
    if (like == null) return _back();
    _busy = true;
    try {
      await like();
    } catch (e) {
      logger.log('Breeze: swipe to like', error: e);
    }
    if (!mounted) return;
    _busy = false;
    await _back();
  }

  Future<void> _remove() async {
    final remove = widget.onRemove;
    if (remove == null) return _back();
    _busy = true;
    unawaited(HapticFeedback.mediumImpact());
    final identity = widget.identity;
    try {
      // The row leaves by the side and its place closes; then the song is
      // taken out of its list, which drops the row.
      await _dx.animateTo(
        -1,
        duration: OngakuMotion.of(context, const Duration(milliseconds: 160)),
        curve: OngakuMotion.curveIn,
      );
      if (!mounted || widget.identity != identity) return;
      await _height.animateTo(0, curve: OngakuMotion.curve);
      if (!mounted || widget.identity != identity) return;
      var removed = false;
      try {
        removed = await remove();
      } catch (e) {
        logger.log('Breeze: swipe to remove', error: e);
      }
      if (!mounted || widget.identity != identity) return;
      if (!removed) return _comeBack();
      // If the row is still here a moment later, the song was not removed
      // after all: it comes back.
      _restore?.cancel();
      _restore = Timer(const Duration(milliseconds: 900), () {
        if (mounted && widget.identity == identity) _comeBack();
      });
    } on TickerCanceled {
      // Reset meanwhile.
    }
  }

  /// The row back in its place after a removal that did not happen.
  void _comeBack() {
    _dx.value = 0;
    _side.value = 0;
    _armed.value = false;
    _busy = false;
    _height.animateTo(1, curve: OngakuMotion.curve);
  }

  @override
  Widget build(BuildContext context) {
    if (!_canLike && !_canRemove) return widget.child;
    final likeLabel = widget.likeLabel;
    final removeLabel = widget.removeLabel;
    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: _start,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: () {
        if (!_busy) unawaited(_back());
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<int>(
              valueListenable: _side,
              builder: (context, side, _) => side == 0
                  ? const SizedBox.shrink()
                  : OndeaSwipeBackground(
                      icon: side > 0
                          ? (widget.liked?.call() ?? false)
                                ? Icons.star_border_rounded
                                : Icons.star_rounded
                          : widget.removeIcon,
                      atStart: side > 0,
                      destructive: side < 0,
                      armed: _armed,
                      borderRadius: widget.borderRadius,
                    ),
            ),
          ),
          AnimatedBuilder(
            animation: _dx,
            builder: (context, child) => FractionalTranslation(
              translation: Offset(_dx.value * _sign, 0),
              child: child,
            ),
            child: widget.child,
          ),
        ],
      ),
    );
    return Semantics(
      customSemanticsActions: {
        if (_canLike && likeLabel != null)
          CustomSemanticsAction(label: likeLabel): () {
            if (!_busy) unawaited(_like());
          },
        if (_canRemove && removeLabel != null)
          CustomSemanticsAction(label: removeLabel): () {
            if (!_busy) unawaited(_remove());
          },
      },
      child: SizeTransition(
        sizeFactor: _height,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: _height, child: row),
      ),
    );
  }
}

/// What shows under a row being swiped: the accent for the favourite, the
/// error colour for a removal, lighter until the swipe has gone far enough
/// ([armed]); the icon then grows.
class OndeaSwipeBackground extends StatelessWidget {
  const OndeaSwipeBackground({
    super.key,
    required this.icon,
    required this.atStart,
    required this.armed,
    this.destructive = false,
    this.borderRadius,
  });

  final IconData icon;

  /// The icon sits at the start of the row (a swipe to the end).
  final bool atStart;
  final bool destructive;
  final ValueListenable<bool> armed;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = destructive ? colorScheme.error : colorScheme.primary;
    final onColor = destructive ? colorScheme.onError : colorScheme.onPrimary;
    return ValueListenableBuilder<bool>(
      valueListenable: armed,
      builder: (context, armed, _) => AnimatedContainer(
        duration: OngakuMotion.fast,
        alignment: atStart
            ? AlignmentDirectional.centerStart
            : AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(
          color: color.withValues(alpha: armed ? 1 : 0.62),
          borderRadius: borderRadius,
        ),
        child: AnimatedScale(
          scale: armed ? 1.2 : 0.9,
          duration: OngakuMotion.quick,
          curve: OngakuMotion.glass,
          child: Icon(icon, color: onColor, size: 26),
        ),
      ),
    );
  }
}
