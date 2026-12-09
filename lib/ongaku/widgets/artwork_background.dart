/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';

/// Slowly moving colour fields taken from the current artwork, like the
/// Apple Music player and lyrics backgrounds. Only gradients are painted
/// (no blur), so it stays smooth on any phone.
///
/// Ondéa 2.0: the fields move only while the music plays ([playing]) and
/// never with the system's "remove animations"; they are redrawn about 20
/// times a second, which is enough for so slow a drift and spares the
/// blur behind them a full redraw at every frame.
class ArtworkBackground extends StatefulWidget {
  const ArtworkBackground({
    super.key,
    this.dim = 0,
    this.translucent = false,
    this.blur = true,
    this.playing,
    this.child,
  });

  /// Extra darkening, 0 to 1, for panels that sit on top of the background.
  final double dim;

  /// Lets the page behind show through, blurred, like Apple Music's panels.
  final bool translucent;

  /// With [translucent]: blurs the page behind itself. False when what
  /// holds it does that already (the player's moving frame).
  final bool blur;

  /// Whether the music plays; the fields rest while it is paused. Null:
  /// they always move.
  final Stream<bool>? playing;
  final Widget? child;

  @override
  State<ArtworkBackground> createState() => _ArtworkBackgroundState();
}

class _ArtworkBackgroundState extends State<ArtworkBackground>
    with TickerProviderStateMixin {
  late final _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );

  // About 20 redraws a second: 50 ms of a 28 s loop.
  late final _slowDrift = _Throttled(_drift, 50 / 28000);
  StreamSubscription<bool>? _playingSubscription;
  bool _playing = true;
  bool _still = false;

  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );

  late ArtworkPalette _from = currentArtworkPalette.value;
  late ArtworkPalette _to = currentArtworkPalette.value;

  @override
  void initState() {
    super.initState();
    currentArtworkPalette.addListener(_onPalette);
    _listenPlaying();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _updateDrift();
  }

  @override
  void didUpdateWidget(ArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _listenPlaying();
  }

  void _listenPlaying() {
    unawaited(_playingSubscription?.cancel());
    _playing = true;
    _playingSubscription = widget.playing?.listen((playing) {
      _playing = playing;
      _updateDrift();
    });
  }

  /// Rests where it is (no jump), and goes on from there.
  void _updateDrift() {
    final move = _playing && !_still;
    if (move && !_drift.isAnimating) {
      _drift.repeat();
    } else if (!move && _drift.isAnimating) {
      _drift.stop();
    }
  }

  void _onPalette() {
    _from = ArtworkPalette.lerp(
      _from,
      _to,
      Curves.easeInOut.transform(_fade.value),
    );
    _to = currentArtworkPalette.value;
    _fade.forward(from: 0);
  }

  @override
  void dispose() {
    currentArtworkPalette.removeListener(_onPalette);
    unawaited(_playingSubscription?.cancel());
    _slowDrift.dispose();
    _drift.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fields = RepaintBoundary(
      child: CustomPaint(
        painter: _FieldsPainter(
          drift: _slowDrift,
          fade: _fade,
          palette: () => ArtworkPalette.lerp(
            _from,
            _to,
            Curves.easeInOut.transform(_fade.value),
          ),
          dim: widget.dim,
          translucent: widget.translucent,
        ),
        child: widget.child,
      ),
    );
    if (!widget.translucent || !widget.blur) return fields;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
      child: fields,
    );
  }
}

class _FieldsPainter extends CustomPainter {
  _FieldsPainter({
    required this.drift,
    required Animation<double> fade,
    required this.palette,
    required this.dim,
    required this.translucent,
  }) : super(repaint: Listenable.merge([drift, fade]));

  final ValueListenable<double> drift;
  final ArtworkPalette Function() palette;
  final double dim;
  final bool translucent;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = palette().colors;
    final rect = Offset.zero & size;
    // Translucent: the colours tint the blurred page instead of hiding it.
    final strength = translucent ? 0.62 : 1.0;
    canvas.drawRect(
      rect,
      Paint()..color = colors[0].withValues(alpha: strength),
    );

    final t = drift.value * 2 * math.pi;
    final extent = math.max(size.width, size.height);
    // Each field follows its own slow loop.
    final fields = [
      (colors[1], 0.25 + 0.18 * math.sin(t), 0.22 + 0.14 * math.cos(t), 0.85),
      (
        colors[2],
        0.80 + 0.14 * math.cos(t + 1.7),
        0.40 + 0.20 * math.sin(t + 1.1),
        0.75,
      ),
      (
        colors[3],
        0.40 + 0.22 * math.sin(t + 3.3),
        0.85 + 0.12 * math.cos(t + 2.4),
        0.80,
      ),
      (
        colors[1],
        0.90 + 0.08 * math.sin(t + 4.4),
        0.95 + 0.10 * math.cos(t + 0.6),
        0.55,
      ),
    ];

    for (final (color, fx, fy, radius) in fields) {
      final center = Offset(fx * size.width, fy * size.height);
      final r = radius * extent;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.9 * strength),
              color.withValues(alpha: 0.35 * strength),
              color.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    // Keep white text readable whatever the artwork.
    canvas.drawRect(
      rect,
      Paint()..color = Colors.black.withValues(alpha: 0.18 + 0.5 * dim),
    );
  }

  @override
  bool shouldRepaint(_FieldsPainter oldDelegate) =>
      oldDelegate.dim != dim || oldDelegate.translucent != translucent;
}

/// Follows an animation in steps of at least `step`, so listeners hear of it
/// less often than every frame.
class _Throttled extends ChangeNotifier implements ValueListenable<double> {
  _Throttled(this._source, this._step) : _value = _source.value {
    _source.addListener(_onTick);
  }

  final Animation<double> _source;
  final double _step;
  double _value;

  @override
  double get value => _value;

  void _onTick() {
    final v = _source.value;
    if ((v - _value).abs() < _step) return;
    _value = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _source.removeListener(_onTick);
    super.dispose();
  }
}
