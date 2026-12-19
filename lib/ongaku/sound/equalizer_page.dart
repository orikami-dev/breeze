/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/casque/casque_widgets.dart';
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show equalizerEnabled;
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Musify's presets (same shapes as its equalizer page), by position from
/// the lowest band (0) to the highest (1).
const _presets = <String, double Function(double)>{
  'balanced': _flat,
  'bassBoost': _bass,
  'trebleBoost': _treble,
  'vocal': _vocal,
  'rock': _rock,
  'pop': _pop,
  'electronic': _electronic,
};

double _flat(double p) => 0;
double _bass(double p) => p < 0.33 ? 8 : (p < 0.66 ? 3 : -2);
double _treble(double p) => p < 0.33 ? -2 : (p < 0.66 ? 2 : 8);
double _vocal(double p) => p < 0.2 ? 2 : (p < 0.5 ? 6 : (p < 0.8 ? 4 : 1));
double _rock(double p) => p < 0.25 ? 7 : (p < 0.5 ? 2 : (p < 0.75 ? 4 : 6));
double _pop(double p) => p < 0.3 ? 3 : (p < 0.6 ? 4 : 2);
double _electronic(double p) =>
    p < 0.2 ? 9 : (p < 0.5 ? -1 : (p < 0.8 ? 3 : 7));

/// Gains of the preset [id] for [bands] bands, clamped to [min]..[max].
List<double> presetGains(String id, int bands, double min, double max) => [
  for (var i = 0; i < bands; i++)
    (_presets[id] ?? _flat)(bands > 1 ? i / (bands - 1) : 0).clamp(min, max),
];

/// Settings > Son > Égaliseur: Musify's equalizer (Android's, on the
/// player), drawn as one curve with a handle per band.
class OndeaEqualizerPage extends StatefulWidget {
  const OndeaEqualizerPage({super.key});

  @override
  State<OndeaEqualizerPage> createState() => _OndeaEqualizerPageState();
}

class _OndeaEqualizerPageState extends State<OndeaEqualizerPage> {
  AndroidEqualizerParameters? _params;
  List<double> _gains = const [];
  bool _loading = true;
  String? _preset;
  Timer? _throttle;
  final _pending = <int, double>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _throttle?.cancel();
    _flush();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final params = await audioHandler.getEqualizerParameters();
      if (!mounted) return;
      setState(() {
        _params = params;
        _gains = [for (final band in params?.bands ?? const []) band.gain];
        _preset = _matchPreset();
        _loading = false;
      });
    } catch (e) {
      logger.log('Breeze equalizer: load failed', error: e);
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _matchPreset() {
    final params = _params;
    if (params == null) return null;
    for (final id in _presets.keys) {
      final gains = presetGains(
        id,
        _gains.length,
        params.minDecibels,
        params.maxDecibels,
      );
      var same = true;
      for (var i = 0; i < gains.length; i++) {
        if ((gains[i] - _gains[i]).abs() > 0.05) same = false;
      }
      if (same) return id;
    }
    return null;
  }

  /// Applies a band while it moves, a few times a second at most.
  void _setBand(int index, double gain) {
    setState(() {
      _gains = [..._gains]..[index] = gain;
      _preset = null;
    });
    _pending[index] = gain;
    _throttle ??= Timer(const Duration(milliseconds: 120), () {
      _throttle = null;
      _flush();
    });
  }

  void _flush() {
    final pending = Map.of(_pending);
    _pending.clear();
    for (final entry in pending.entries) {
      unawaited(audioHandler.setEqualizerBandGain(entry.key, entry.value));
    }
  }

  Future<void> _applyPreset(String id) async {
    final params = _params;
    if (params == null) return;
    final gains = presetGains(
      id,
      _gains.length,
      params.minDecibels,
      params.maxDecibels,
    );
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _gains = gains;
      _preset = id;
    });
    for (var i = 0; i < gains.length; i++) {
      await audioHandler.setEqualizerBandGain(i, gains[i]);
    }
    if (!equalizerEnabled.value) await audioHandler.setEqualizerEnabled(true);
  }

  String _presetName(BuildContext context, String id) {
    final l10n = context.l10n!;
    return switch (id) {
      'balanced' => LecteurStrings.of(context).flat,
      'bassBoost' => l10n.equalizerPresetBassBoost,
      'trebleBoost' => l10n.equalizerPresetTrebleBoost,
      'vocal' => l10n.equalizerPresetVocal,
      'rock' => l10n.equalizerPresetRock,
      'pop' => l10n.equalizerPresetPop,
      'electronic' => l10n.equalizerPresetElectronic,
      _ => id,
    };
  }

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final params = _params;

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(
              title: strings.equalizer,
              showBack: true,
              trailing: params == null
                  ? null
                  : OngakuCircleButton(
                      icon: Icons.restart_alt_rounded,
                      tooltip: context.l10n!.equalizerResetBands,
                      onTap: () => _applyPreset('balanced'),
                    ),
            ),
          ),
          // Breeze 2.5: « Profil : <modèle> » of the headphones in use.
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: const SliverToBoxAdapter(child: BreezeProfileChip()),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
            sliver: SliverToBoxAdapter(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : params == null || _gains.isEmpty
                  ? _Card(
                      child: Text(
                        strings.equalizerUnavailable,
                        style: TextStyle(
                          color: colorScheme.onSurface.withValues(alpha: 0.7),
                          height: 1.35,
                        ),
                      ),
                    )
                  : ValueListenableBuilder<bool>(
                      valueListenable: equalizerEnabled,
                      builder: (context, enabled, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Card(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        strings.equalizerOn,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        strings.equalizerStacks,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: colorScheme.onSurface
                                              .withValues(alpha: 0.55),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Switch(
                                  value: enabled,
                                  onChanged: (v) =>
                                      audioHandler.setEqualizerEnabled(v),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          AnimatedOpacity(
                            duration: OngakuMotion.medium,
                            opacity: enabled ? 1 : 0.45,
                            child: _Card(
                              padding: const EdgeInsets.fromLTRB(8, 18, 8, 12),
                              child: EqualizerBoard(
                                frequencies: [
                                  for (final band in params.bands)
                                    band.centerFrequency,
                                ],
                                gains: _gains,
                                min: params.minDecibels,
                                max: params.maxDecibels,
                                onChanged: (i, g) {
                                  if (!enabled) {
                                    audioHandler.setEqualizerEnabled(true);
                                  }
                                  _setBand(i, g);
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Padding(
                            padding: const EdgeInsets.only(left: 6, bottom: 10),
                            child: Text(
                              strings.presets.toUpperCase(),
                              style: TextStyle(
                                color: colorScheme.onSurface.withValues(
                                  alpha: 0.5,
                                ),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final id in _presets.keys)
                                _PresetPill(
                                  label: _presetName(context, id),
                                  selected: _preset == id,
                                  onTap: () => _applyPreset(id),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class _PresetPill extends StatelessWidget {
  const _PresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? colorScheme.primary
            : colorScheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? colorScheme.onPrimary : colorScheme.onSurface,
                fontSize: 15,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bands as handles on one smooth curve: drag a handle up or down.
class EqualizerBoard extends StatefulWidget {
  const EqualizerBoard({
    super.key,
    required this.frequencies,
    required this.gains,
    required this.min,
    required this.max,
    required this.onChanged,
    this.height = 230,
  });

  /// Centre of each band, in Hz.
  final List<double> frequencies;
  final List<double> gains;
  final double min;
  final double max;
  final void Function(int band, double gain) onChanged;
  final double height;

  @override
  State<EqualizerBoard> createState() => _EqualizerBoardState();
}

class _EqualizerBoardState extends State<EqualizerBoard> {
  int? _active;

  /// Breeze 3.1.1, on a TV: the band OK took; Up and Down move it, OK or
  /// Back lets it go (the arrows then go from band to band, and out).
  int? _held;

  void _step(int band, double delta) => widget.onChanged(
    band,
    (widget.gains[band] + delta).clamp(widget.min, widget.max),
  );

  void _hold(int? band) => setState(() => _active = _held = band);

  /// A band as a remote stop on a TV; [child] alone elsewhere.
  Widget _remote(int band, Widget child) {
    if (!BreezeTv.active.value) return child;
    return Focus(
      debugLabel: 'Breeze equalizer band $band',
      onFocusChange: (focused) {
        if (!focused && _held == band) _hold(null);
      },
      onKeyEvent: (node, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        final ok =
            key == LogicalKeyboardKey.select ||
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.gameButtonA;
        if (ok && event is KeyDownEvent) {
          HapticFeedback.selectionClick();
          _hold(_held == band ? null : band);
          return KeyEventResult.handled;
        }
        if (_held != band) return KeyEventResult.ignored;
        if (key == LogicalKeyboardKey.arrowUp) {
          _step(band, 1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          _step(band, -1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.goBack ||
            key == LogicalKeyboardKey.escape) {
          _hold(null);
          return KeyEventResult.handled;
        }
        // Left or Right: the next band (the focus leaves this one).
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }

  static String _hz(double hz) {
    if (hz >= 1000) {
      final k = hz / 1000;
      return '${k >= 10 ? k.round() : k.toStringAsFixed(1).replaceAll('.0', '')}k';
    }
    return '${hz.round()}';
  }

  double _gainAt(double y, double top, double span) {
    final t = ((y - top) / span).clamp(0.0, 1.0);
    final gain = widget.max - t * (widget.max - widget.min);
    // Half a dB steps, with a little stick at 0.
    final stepped = (gain * 2).round() / 2;
    return stepped.abs() < 0.5 ? 0 : stepped;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final n = widget.gains.length;
    const labelHeight = 40.0;
    const pad = 16.0;
    return SizedBox(
      height: widget.height + labelHeight,
      child: LayoutBuilder(
        builder: (context, c) {
          final column = c.maxWidth / n;
          final span = widget.height - pad * 2;
          return Stack(
            children: [
              Positioned.fill(
                bottom: labelHeight,
                child: CustomPaint(
                  painter: _BoardPainter(
                    gains: widget.gains,
                    min: widget.min,
                    max: widget.max,
                    pad: pad,
                    active: _active,
                    accent: colorScheme.primary,
                    grid: colorScheme.onSurface.withValues(alpha: 0.12),
                    thumb: colorScheme.surface,
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < n; i++)
                    SizedBox(
                      width: column,
                      child: _remote(
                        i,
                        _BandColumn(
                          label: _hz(widget.frequencies[i]),
                          gain: widget.gains[i],
                          height: widget.height,
                          labelHeight: labelHeight,
                          active: _active == i,
                          min: widget.min,
                          max: widget.max,
                          onStart: () {
                            HapticFeedback.selectionClick();
                            setState(() => _active = i);
                          },
                          onDrag: (y) =>
                              widget.onChanged(i, _gainAt(y, pad, span)),
                          onEnd: () => setState(() => _active = null),
                          onStep: (delta) => _step(i, delta),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BandColumn extends StatelessWidget {
  const _BandColumn({
    required this.label,
    required this.gain,
    required this.height,
    required this.labelHeight,
    required this.active,
    required this.min,
    required this.max,
    required this.onStart,
    required this.onDrag,
    required this.onEnd,
    required this.onStep,
  });

  final String label;
  final double gain;
  final double height;
  final double labelHeight;
  final bool active;
  final double min;
  final double max;
  final VoidCallback onStart;
  final void Function(double y) onDrag;
  final VoidCallback onEnd;
  final void Function(double delta) onStep;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final value =
        '${gain > 0 ? '+' : ''}${gain.toStringAsFixed(gain.truncateToDouble() == gain ? 0 : 1)} dB';
    return Semantics(
      slider: true,
      label: '$label Hz',
      value: value,
      increasedValue: '${(gain + 1).clamp(min, max)} dB',
      decreasedValue: '${(gain - 1).clamp(min, max)} dB',
      onIncrease: () => onStep(1),
      onDecrease: () => onStep(-1),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (d) {
          onStart();
          onDrag(d.localPosition.dy);
        },
        onVerticalDragUpdate: (d) => onDrag(d.localPosition.dy),
        onVerticalDragEnd: (_) => onEnd(),
        onVerticalDragCancel: onEnd,
        onTapDown: (d) {
          if (d.localPosition.dy > height) return;
          onStart();
          onDrag(d.localPosition.dy);
        },
        onTapUp: (_) => onEnd(),
        child: Column(
          children: [
            SizedBox(height: height),
            SizedBox(
              height: labelHeight,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                  FittedBox(
                    child: AnimatedDefaultTextStyle(
                      duration: OngakuMotion.quick,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: active
                            ? colorScheme.primary
                            : colorScheme.onSurface.withValues(alpha: 0.45),
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                      child: Text(value),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({
    required this.gains,
    required this.min,
    required this.max,
    required this.pad,
    required this.active,
    required this.accent,
    required this.grid,
    required this.thumb,
  });

  final List<double> gains;
  final double min;
  final double max;
  final double pad;
  final int? active;
  final Color accent;
  final Color grid;
  final Color thumb;

  @override
  void paint(Canvas canvas, Size size) {
    final n = gains.length;
    if (n == 0) return;
    final column = size.width / n;
    final span = size.height - pad * 2;
    double y(double gain) => pad + (max - gain) / (max - min) * span;
    final zero = y(0);

    // Guides: 0 dB, the top and bottom, and a track per band.
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final g in [max, max / 2, min / 2, min]) {
      canvas.drawLine(Offset(8, y(g)), Offset(size.width - 8, y(g)), line);
    }
    canvas.drawLine(
      Offset(8, zero),
      Offset(size.width - 8, zero),
      line..strokeWidth = 1.6,
    );
    final track = Paint()
      ..color = grid
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final points = <Offset>[];
    for (var i = 0; i < n; i++) {
      final x = column * (i + 0.5);
      canvas.drawLine(Offset(x, pad), Offset(x, size.height - pad), track);
      points.add(Offset(x, y(gains[i])));
    }

    // One smooth curve through the handles (Catmull-Rom), extended flat to
    // the edges, with a soft fill towards 0 dB.
    final all = [
      Offset(0, points.first.dy),
      ...points,
      Offset(size.width, points.last.dy),
    ];
    final curve = Path()..moveTo(all.first.dx, all.first.dy);
    for (var i = 0; i < all.length - 1; i++) {
      final p0 = all[math.max(0, i - 1)];
      final p1 = all[i];
      final p2 = all[i + 1];
      final p3 = all[math.min(all.length - 1, i + 2)];
      curve.cubicTo(
        p1.dx + (p2.dx - p0.dx) / 6,
        p1.dy + (p2.dy - p0.dy) / 6,
        p2.dx - (p3.dx - p1.dx) / 6,
        p2.dy - (p3.dy - p1.dy) / 6,
        p2.dx,
        p2.dy,
      );
    }
    final fill = Path.from(curve)
      ..lineTo(size.width, zero)
      ..lineTo(0, zero)
      ..close();
    canvas
      ..drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accent.withValues(alpha: 0.28),
              accent.withValues(alpha: 0.04),
              accent.withValues(alpha: 0.28),
            ],
          ).createShader(Offset.zero & size),
      )
      ..drawPath(
        curve,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );

    for (var i = 0; i < n; i++) {
      final p = points[i];
      final big = i == active;
      canvas
        ..drawCircle(
          p,
          big ? 15 : 11,
          Paint()..color = accent.withValues(alpha: big ? 0.25 : 0.0),
        )
        ..drawCircle(p, big ? 10 : 8.5, Paint()..color = thumb)
        ..drawCircle(
          p,
          big ? 10 : 8.5,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) =>
      old.gains != gains ||
      old.active != active ||
      old.accent != accent ||
      old.min != min ||
      old.max != max;
}
