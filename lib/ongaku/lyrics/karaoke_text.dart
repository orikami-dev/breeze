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
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/lyrics/word_timing.dart';

/// Breeze 2.4 « mot à mot »: the line being sung, lit word by word. The
/// words already sung are bright, the coming ones dim, and a soft edge
/// moves through the word being sung.
///
/// Built for the frame rate: the text is laid out once; while the song
/// plays only this leaf repaints (its own layer), and only when the light
/// has moved. Nothing here rebuilds: [playhead] (the song's position in
/// milliseconds) is listened to, and turned into a paint.
class KaraokeText extends StatefulWidget {
  const KaraokeText({
    super.key,
    required this.text,
    required this.spans,
    required this.playhead,
    required this.style,
    this.dim = 0.4,
  });

  final String text;

  /// When each word of [text] is sung (`lyricWordSpans`).
  final List<WordSpan> spans;
  final ValueListenable<int> playhead;

  /// The style of the words already sung.
  final TextStyle style;

  /// Opacity of the words to come, against the sung ones.
  final double dim;

  @override
  State<KaraokeText> createState() => KaraokeTextState();
}

class KaraokeTextState extends State<KaraokeText> {
  /// Words sung, with the fraction of the one being sung
  /// ([wordProgressAt]). Repaints the line when it changes.
  final _progress = ValueNotifier<double>(0);
  _KaraokeLayout? _layout;

  /// What is lit now, for tests: 0 nothing, `spans.length` everything.
  @visibleForTesting
  double get progress => _progress.value;

  /// How many times the line was painted, for tests.
  @visibleForTesting
  int paints = 0;

  @override
  void initState() {
    super.initState();
    widget.playhead.addListener(_onPlayhead);
    _onPlayhead();
  }

  @override
  void didUpdateWidget(KaraokeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playhead != widget.playhead) {
      oldWidget.playhead.removeListener(_onPlayhead);
      widget.playhead.addListener(_onPlayhead);
    }
    _onPlayhead();
  }

  void _onPlayhead() {
    // A ValueNotifier only tells its listeners when the value changed: a
    // line waiting for its first word, or already sung, costs nothing.
    _progress.value = wordProgressAt(widget.spans, widget.playhead.value);
  }

  @override
  void dispose() {
    widget.playhead.removeListener(_onPlayhead);
    _progress.dispose();
    _layout?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The same text as a `Text` with this style would draw, so the line
    // does not move when it starts or stops being the one sung.
    var style = widget.style;
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            var layout = _layout;
            if (layout == null ||
                !layout.matches(
                  widget.text,
                  widget.spans,
                  style,
                  scaler,
                  width,
                  direction,
                  locale,
                )) {
              layout?.dispose();
              layout = _layout = _KaraokeLayout(
                text: widget.text,
                spans: widget.spans,
                style: style,
                scaler: scaler,
                maxWidth: width,
                direction: direction,
                locale: locale,
              );
            }
            return RepaintBoundary(
              child: CustomPaint(
                size: layout.size,
                painter: _KaraokePainter(
                  layout: layout,
                  progress: _progress,
                  dim: widget.dim.clamp(0.0, 1.0),
                  onPaint: () => paints++,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One stretch of a word on one visual line: where the light enters and
/// leaves it.
class _Run {
  _Run(this.line, this.left, this.right);

  final int line;
  final double left;
  double right;

  double get width => math.max(0, right - left);
}

/// The laid out text and, for each word, where it is drawn.
class _KaraokeLayout {
  _KaraokeLayout({
    required this.text,
    required this.spans,
    required this.style,
    required this.scaler,
    required this.maxWidth,
    required this.direction,
    required this.locale,
  }) : painter = TextPainter(
         text: TextSpan(text: text, style: style),
         textDirection: direction,
         textScaler: scaler,
         locale: locale,
       ) {
    painter.layout(maxWidth: maxWidth.isFinite ? maxWidth : double.infinity);
    final fontSize = scaler.scale(style.fontSize ?? 14);
    soft = fontSize * 0.8;
    _measure();
  }

  final String text;
  final List<WordSpan> spans;
  final TextStyle style;
  final TextScaler scaler;
  final double maxWidth;
  final TextDirection direction;
  final Locale? locale;
  final TextPainter painter;

  /// Width of the soft edge between sung and to come.
  late final double soft;

  /// Top of each visual line (the next one's top is its bottom).
  final lineTops = <double>[];

  /// For each word, its runs; empty when the word could not be placed.
  final runs = <List<_Run>>[];

  /// False when the words cannot be lit one by one (right-to-left text, a
  /// word that is not in the text): the line then shows fully lit.
  bool usable = true;

  Size get size => painter.size;

  bool matches(
    String text,
    List<WordSpan> spans,
    TextStyle style,
    TextScaler scaler,
    double maxWidth,
    TextDirection direction,
    Locale? locale,
  ) =>
      text == this.text &&
      identical(spans, this.spans) &&
      style == this.style &&
      scaler == this.scaler &&
      maxWidth == this.maxWidth &&
      direction == this.direction &&
      locale == this.locale;

  void _measure() {
    for (final metrics in painter.computeLineMetrics()) {
      lineTops.add(metrics.baseline - metrics.ascent);
    }
    if (lineTops.isEmpty || spans.isEmpty) {
      usable = false;
      return;
    }
    int lineOf(double y) {
      var line = 0;
      for (var i = 1; i < lineTops.length; i++) {
        if (y >= lineTops[i]) line = i;
      }
      return line;
    }

    for (final span in spans) {
      final wordRuns = <_Run>[];
      final end = span.offset + span.length;
      if (span.offset < 0 || end > text.length || span.length <= 0) {
        usable = false;
        return;
      }
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: span.offset, extentOffset: end),
      );
      for (final box in boxes) {
        if (box.direction == TextDirection.rtl) {
          usable = false;
          return;
        }
        final line = lineOf((box.top + box.bottom) / 2);
        if (wordRuns.isNotEmpty && wordRuns.last.line == line) {
          wordRuns.last.right = math.max(wordRuns.last.right, box.right);
        } else {
          wordRuns.add(_Run(line, box.left, box.right));
        }
      }
      runs.add(wordRuns);
    }
    // The light crosses the space after a word with it, and takes the
    // soft edge's width more at the end of a visual line, so that line is
    // fully lit when the light moves to the next one.
    _Run? previous;
    for (final wordRuns in runs) {
      for (final run in wordRuns) {
        final before = previous;
        if (before != null) {
          if (before.line == run.line) {
            if (run.left > before.right) before.right = run.left;
          } else {
            before.right += soft;
          }
        }
        previous = run;
      }
    }
    previous?.right += soft;
  }

  /// Where the light's leading edge is at [progress]: the visual line and
  /// the x on it. Null when everything is lit.
  ({int line, double x})? edgeAt(double progress) {
    if (!usable || progress >= runs.length) return null;
    final p = math.max(0, progress);
    var index = p.floor();
    var fraction = p - index;
    // A word that could not be placed (collapsed spaces) is stepped over.
    while (index < runs.length && runs[index].isEmpty) {
      index++;
      fraction = 0;
    }
    if (index >= runs.length) return null;
    final wordRuns = runs[index];
    var total = 0.0;
    for (final run in wordRuns) {
      total += run.width;
    }
    var travel = total * fraction;
    for (final run in wordRuns) {
      if (travel <= run.width || identical(run, wordRuns.last)) {
        return (line: run.line, x: run.left + math.min(travel, run.width));
      }
      travel -= run.width;
    }
    return null;
  }

  void dispose() => painter.dispose();
}

class _KaraokePainter extends CustomPainter {
  _KaraokePainter({
    required this.layout,
    required this.progress,
    required this.dim,
    required this.onPaint,
  }) : super(repaint: progress);

  final _KaraokeLayout layout;
  final ValueListenable<double> progress;
  final double dim;
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    final edge = layout.edgeAt(progress.value);
    if (edge == null || dim >= 1) {
      layout.painter.paint(canvas, Offset.zero);
      return;
    }
    // The text once, then its opacity cut where it is not sung yet: full
    // on the lines above the light, [dim] below, and on the light's line
    // a short gradient that ends at its leading edge.
    final slack = layout.soft;
    final bounds = Rect.fromLTRB(
      -slack,
      -slack,
      size.width + slack,
      size.height + slack,
    );
    canvas.saveLayer(bounds, Paint());
    layout.painter.paint(canvas, Offset.zero);
    final dimColor = Color.fromRGBO(0, 0, 0, dim);
    final tops = layout.lineTops;
    for (var i = edge.line; i < tops.length; i++) {
      final top = i == 0 ? bounds.top : tops[i];
      final bottom = i + 1 < tops.length ? tops[i + 1] : bounds.bottom;
      final band = Rect.fromLTRB(bounds.left, top, bounds.right, bottom);
      final paint = Paint()..blendMode = BlendMode.dstIn;
      if (i == edge.line) {
        paint.shader = ui.Gradient.linear(
          Offset(edge.x - layout.soft, 0),
          Offset(edge.x, 0),
          [const Color(0xFF000000), dimColor],
        );
      } else {
        paint.color = dimColor;
      }
      canvas.drawRect(band, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_KaraokePainter old) =>
      old.layout != layout || old.dim != dim || old.progress != progress;
}
