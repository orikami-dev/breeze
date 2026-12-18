/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: double tap on the big artwork likes the song, with a small
/// glass heart on the artwork.
///
/// The double tap is seen by a [Listener], outside the gesture arena: the
/// artwork's single tap (show the clip) still fires at once, without the
/// 300 ms wait a `GestureDetector.onDoubleTap` would add, and the swipe to
/// change song keeps working (a drag is not a tap).
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart'
    show kDoubleTapSlop, kDoubleTapTimeout, kTouchSlop;
import 'package:material_ui/material_ui.dart';

/// Tells a double tap from two taps. Pure: fed pointer downs and ups.
class DoubleTapTracker {
  DoubleTapTracker({
    this.timeout = kDoubleTapTimeout,
    this.slop = kDoubleTapSlop,
    this.touchSlop = kTouchSlop,
    this.longest = const Duration(milliseconds: 250),
  });

  /// The most between the end of the first tap and the second one.
  final Duration timeout;

  /// The most between the two taps' places.
  final double slop;

  /// The most a finger may move during a tap.
  final double touchSlop;

  /// The longest press that is still a tap.
  final Duration longest;

  Offset? _downAt;
  Duration? _downTime;
  Offset? _lastTapAt;
  Duration? _lastTapTime;
  bool _moved = false;

  void down(Offset at, Duration time) {
    _downAt = at;
    _downTime = time;
    _moved = false;
  }

  void move(Offset at) {
    final start = _downAt;
    if (start != null && (at - start).distance > touchSlop) _moved = true;
  }

  /// A second finger, a cancel: no tap.
  void cancel() {
    _downAt = null;
    _downTime = null;
  }

  /// True when this up ends a double tap.
  bool up(Offset at, Duration time) {
    final downAt = _downAt, downTime = _downTime;
    _downAt = null;
    _downTime = null;
    if (downAt == null || downTime == null) return false;
    final isTap =
        !_moved &&
        (at - downAt).distance <= touchSlop &&
        time - downTime <= longest;
    if (!isTap) {
      _lastTapAt = null;
      _lastTapTime = null;
      return false;
    }
    final lastAt = _lastTapAt, lastTime = _lastTapTime;
    if (lastAt != null &&
        lastTime != null &&
        downTime - lastTime <= timeout &&
        (downAt - lastAt).distance <= slop) {
      // A third tap starts again.
      _lastTapAt = null;
      _lastTapTime = null;
      return true;
    }
    _lastTapAt = at;
    _lastTapTime = time;
    return false;
  }
}

/// Wraps the big artwork: [onDoubleTap] (when [enabled]) answers whether
/// the song is now liked, and a heart shows it.
class OndeaDoubleTapLike extends StatefulWidget {
  const OndeaDoubleTapLike({
    super.key,
    required this.enabled,
    required this.onDoubleTap,
    required this.child,
  });

  final ValueListenable<bool> enabled;
  final Future<bool?> Function() onDoubleTap;
  final Widget child;

  @override
  State<OndeaDoubleTapLike> createState() => _OndeaDoubleTapLikeState();
}

class _OndeaDoubleTapLikeState extends State<OndeaDoubleTapLike>
    with SingleTickerProviderStateMixin {
  final _tracker = DoubleTapTracker();
  final _clock = Stopwatch()..start();
  late final _heart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  /// The heart is full (liked) or broken (taken out).
  final _liked = ValueNotifier<bool>(true);

  @override
  void dispose() {
    _heart.dispose();
    _liked.dispose();
    super.dispose();
  }

  Future<void> _double() async {
    final liked = await widget.onDoubleTap();
    if (!mounted || liked == null) return;
    _liked.value = liked;
    await _heart.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (!widget.enabled.value) return;
        _tracker.down(e.localPosition, _clock.elapsed);
      },
      onPointerMove: (e) => _tracker.move(e.localPosition),
      onPointerCancel: (_) => _tracker.cancel(),
      onPointerUp: (e) {
        if (!widget.enabled.value) return;
        if (_tracker.up(e.localPosition, _clock.elapsed)) {
          _double();
        }
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          // Only built while it shows: no blur at rest.
          IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _heart,
                builder: (context, _) {
                  final t = _heart.value;
                  if (t == 0 || t == 1) return const SizedBox.shrink();
                  return _GlassHeart(t: t, liked: _liked.value);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassHeart extends StatelessWidget {
  const _GlassHeart({required this.t, required this.liked});

  /// 0 → 1 over the animation.
  final double t;
  final bool liked;

  @override
  Widget build(BuildContext context) {
    // Pops in (0 → 30 %), stays, fades out (70 → 100 %).
    final grow = Curves.easeOutBack.transform((t / 0.3).clamp(0.0, 1.0));
    final fade = 1 - Curves.easeIn.transform(((t - 0.7) / 0.3).clamp(0, 1));
    final scale = 0.5 + 0.5 * grow + 0.08 * (t > 0.7 ? (t - 0.7) / 0.3 : 0);
    return Opacity(
      opacity: fade,
      child: Transform.scale(
        scale: scale,
        child: ClipOval(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.3),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.32),
                  width: 0.8,
                ),
              ),
              child: Icon(
                // Breeze 3.0.3: the favourites' star, as everywhere else.
                liked ? Icons.star_rounded : Icons.star_outline_rounded,
                color: Colors.white,
                size: 42,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
