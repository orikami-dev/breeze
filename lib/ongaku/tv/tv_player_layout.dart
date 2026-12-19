/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1 (lot lecteur): where the parts of the TV player go, and
/// which panels it shows (remembered).
///
/// The player fills the screen, so it keeps its content inside the TV's
/// safe area by itself (5 % of each side: overscan), its background going
/// to the edges. With a panel, the player column (artwork, title, progress,
/// buttons) sits on the left and the panels take the rest: the lyrics
/// above the queue when the room is narrow (a 960 x 540 dp TV, like the
/// Z Fold's inner screen), side by side when it is wide.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:flutter/widgets.dart' show Size;
import 'package:hive_ce/hive_ce.dart';

/// How the lyrics and the queue share the room when both show.
enum BreezeTvPanelArrangement { stacked, columns }

/// Share of each side of the screen kept clear (TV overscan).
const double breezeTvSafeFraction = 0.05;

/// Room the two panels need to stand side by side.
const double breezeTvColumnsMinWidth = 640;

/// Space between the player column and the panels, and between panels.
const double breezeTvPanelGap = 24;

class BreezeTvPlayerGeometry {
  const BreezeTvPlayerGeometry({
    required this.safe,
    required this.content,
    required this.side,
    required this.arrangement,
  });

  /// The player's size [size] (the screen) with the system's [padding].
  factory BreezeTvPlayerGeometry.of(
    Size size, {
    EdgeInsets padding = EdgeInsets.zero,
  }) {
    // The TV layer (BreezeTvLayer) already hands the safe area down as
    // padding: the larger of the two, never both added up.
    final safe = EdgeInsets.fromLTRB(
      math.max(size.width * breezeTvSafeFraction, padding.left),
      math.max(size.height * breezeTvSafeFraction, padding.top),
      math.max(size.width * breezeTvSafeFraction, padding.right),
      math.max(size.height * breezeTvSafeFraction, padding.bottom),
    );
    final content = Size(
      math.max(0, size.width - safe.horizontal),
      math.max(0, size.height - safe.vertical),
    );
    // The player column beside the panels: room for its six buttons.
    final side = (content.width * 0.36).clamp(312.0, 420.0);
    final room = content.width - side - breezeTvPanelGap;
    return BreezeTvPlayerGeometry(
      safe: safe,
      content: content,
      side: side,
      arrangement: room - breezeTvPanelGap >= breezeTvColumnsMinWidth
          ? BreezeTvPanelArrangement.columns
          : BreezeTvPanelArrangement.stacked,
    );
  }

  /// Padding that keeps the content inside the safe area.
  final EdgeInsets safe;

  /// The room inside the safe area.
  final Size content;

  /// Width of the player column beside the panels.
  final double side;

  /// Lyrics and queue together: one above the other, or side by side.
  final BreezeTvPanelArrangement arrangement;
}

/// Which panels the TV player shows. Both by default; the choice is kept
/// (Hive box 'settings').
class BreezeTvPanels {
  const BreezeTvPanels({this.lyrics = true, this.queue = true});

  static const _lyricsKey = 'breezeTvPlayerLyrics';
  static const _queueKey = 'breezeTvPlayerQueue';

  final bool lyrics;
  final bool queue;

  bool get any => lyrics || queue;
  bool get both => lyrics && queue;

  /// The choice kept, or both panels.
  static BreezeTvPanels load() {
    try {
      if (!Hive.isBoxOpen('settings')) return const BreezeTvPanels();
      final box = Hive.box('settings');
      return BreezeTvPanels(
        lyrics: box.get(_lyricsKey, defaultValue: true) != false,
        queue: box.get(_queueKey, defaultValue: true) != false,
      );
    } catch (_) {
      return const BreezeTvPanels();
    }
  }

  Future<void> save() async {
    try {
      if (!Hive.isBoxOpen('settings')) return;
      final box = Hive.box('settings');
      await box.put(_lyricsKey, lyrics);
      await box.put(_queueKey, queue);
    } catch (_) {}
  }

  BreezeTvPanels copyWith({bool? lyrics, bool? queue}) =>
      BreezeTvPanels(lyrics: lyrics ?? this.lyrics, queue: queue ?? this.queue);

  @override
  bool operator ==(Object other) =>
      other is BreezeTvPanels && other.lyrics == lyrics && other.queue == queue;

  @override
  int get hashCode => Object.hash(lyrics, queue);
}
