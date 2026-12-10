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
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:hive_ce/hive_ce.dart';

/// Breeze 2.4 « fold »: the player of open foldables and tablets.
///
/// The player stays a panel on the right of the screen (the place the
/// mini player grows into). When the room on its left is wide enough, the
/// lyrics and the queue get their own glass cards there, side by side or
/// one above the other, instead of hiding the artwork or each other:
///
/// * [FoldArrangement.single]: under [foldCompanionMinWidth] of room (600
///   dp screens, a split screen): the 2.1 layout, the queue inside the
///   panel and the lyrics in one card beside it.
/// * [FoldArrangement.stacked]: lyrics above, queue below, a split the
///   finger can move (Z Fold inner screen, portrait and landscape; portrait
///   tablets).
/// * [FoldArrangement.tabs]: the same column when it is too short for two
///   cards (large text, short landscape windows): one card, two tabs.
/// * [FoldArrangement.columns]: from [foldColumnsMinWidth] of room (about
///   1030 dp screens: landscape tablets): queue | lyrics | player.
enum FoldArrangement { single, tabs, stacked, columns }

/// Room needed on the left of the panel for the lyrics and queue cards:
/// a queue row (artwork, two lines, ⋯) and three words of lyrics at 25 dp.
const double foldCompanionMinWidth = 300;

/// Room needed for two cards side by side, about 300 dp each.
const double foldColumnsMinWidth = 600;

/// Height a column needs for two cards one above the other (at 100 % text;
/// it grows with the text size).
const double foldStackedMinHeight = 560;

/// Space between the cards and around them.
const double foldGap = 12;

/// The split of the stacked cards: the lyrics' share of the height.
const double foldSplitDefault = 0.56;
const double foldSplitMin = 0.3;
const double foldSplitMax = 0.72;

/// Where the player panel and its cards go on a wide screen.
class FoldPlayerGeometry {
  const FoldPlayerGeometry({
    required this.size,
    required this.panel,
    required this.companion,
    required this.arrangement,
    required this.landscape,
  });

  final Size size;

  /// The player panel: the morph from the mini player lands here.
  final Rect panel;

  /// The room for the lyrics and queue cards; `Rect.zero` when
  /// [arrangement] is [FoldArrangement.single].
  final Rect companion;

  final FoldArrangement arrangement;
  final bool landscape;

  /// The queue and the lyrics have cards of their own.
  bool get split => arrangement != FoldArrangement.single;

  /// The panel goes from the top of the screen to the bottom: only its
  /// left edge, the one facing the middle of the screen, is rounded.
  bool get fullHeight => panel.height >= size.height;
}

/// The width of the player panel on a [size] screen (the 2.1 rule).
double foldPanelWidth(Size size) {
  final landscape = size.width > size.height;
  return (size.width * (landscape ? 0.4 : 0.5)).clamp(340.0, 500.0);
}

/// Where everything goes on a [size] screen whose system bars and cut-outs
/// take [padding]; [textScale] is the system's text size (1.3 at 130 %).
FoldPlayerGeometry foldPlayerGeometry(
  Size size, {
  EdgeInsets padding = EdgeInsets.zero,
  double textScale = 1,
}) {
  final w = size.width;
  final h = size.height;
  final landscape = w > h;
  final panelWidth = foldPanelWidth(size);
  final room = Rect.fromLTRB(
    padding.left + foldGap,
    padding.top + foldGap,
    w - panelWidth - foldGap,
    h - padding.bottom - foldGap,
  );

  FoldArrangement arrangement;
  if (room.width < foldCompanionMinWidth || room.height < 300) {
    arrangement = FoldArrangement.single;
  } else if (room.width >= foldColumnsMinWidth) {
    arrangement = FoldArrangement.columns;
  } else {
    final needed = foldStackedMinHeight * textScale.clamp(1.0, 1.6);
    arrangement = room.height >= needed
        ? FoldArrangement.stacked
        : FoldArrangement.tabs;
  }

  if (arrangement == FoldArrangement.single) {
    // 2.1: in portrait the panel rises from the bottom, the app above it.
    final panelHeight = landscape ? h : (h * 0.68).clamp(520.0, h);
    return FoldPlayerGeometry(
      size: size,
      panel: Rect.fromLTWH(
        w - panelWidth,
        h - panelHeight,
        panelWidth,
        panelHeight,
      ),
      companion: Rect.zero,
      arrangement: arrangement,
      landscape: landscape,
    );
  }
  return FoldPlayerGeometry(
    size: size,
    panel: Rect.fromLTWH(w - panelWidth, 0, panelWidth, h),
    companion: room,
    arrangement: arrangement,
    landscape: landscape,
  );
}

/// Which card the tabs show.
enum FoldTab { lyrics, queue }

/// Where the lyrics and queue cards go in the room of a [FoldPlayerGeometry].
class FoldCards {
  const FoldCards({
    required this.lyrics,
    required this.queue,
    required this.showLyrics,
    required this.showQueue,
    this.tabs,
    this.divider,
  });

  /// The cards' places. A hidden card keeps the place it has when both
  /// show, so it fades out (and back in) where it is.
  final Rect lyrics;
  final Rect queue;
  final bool showLyrics;
  final bool showQueue;

  /// The tab bar, when both cards share one place.
  final Rect? tabs;

  /// The handle between stacked cards, which moves the split.
  final Rect? divider;
}

/// Height of the tab bar of [FoldArrangement.tabs].
const double foldTabsHeight = 40;

/// Height of the handle between stacked cards (the touch area; the bar
/// drawn in it is thinner).
const double foldDividerHeight = 20;

/// The cards of [geometry] with the lyrics [lyrics] and the queue [queue]
/// shown or not; [split] is the lyrics' share of a stacked column, [tab]
/// the card the tabs show.
FoldCards foldCardRects(
  FoldPlayerGeometry geometry, {
  required bool lyrics,
  required bool queue,
  double split = foldSplitDefault,
  FoldTab tab = FoldTab.lyrics,
}) {
  final c = geometry.companion;
  switch (geometry.arrangement) {
    case FoldArrangement.single:
      return FoldCards(
        lyrics: Rect.zero,
        queue: Rect.zero,
        showLyrics: lyrics,
        showQueue: queue,
      );
    case FoldArrangement.columns:
      final both = (c.width * 0.42).clamp(300.0, 400.0);
      final alone = (c.width * 0.55).clamp(320.0, 460.0);
      final queueBoth = Rect.fromLTWH(c.left, c.top, both, c.height);
      final lyricsBoth = Rect.fromLTRB(
        queueBoth.right + foldGap,
        c.top,
        c.right,
        c.bottom,
      );
      return FoldCards(
        // Alone, the lyrics take the whole room; the queue goes next to
        // the player.
        lyrics: lyrics && !queue ? c : lyricsBoth,
        queue: queue && !lyrics
            ? Rect.fromLTRB(c.right - alone, c.top, c.right, c.bottom)
            : queueBoth,
        showLyrics: lyrics,
        showQueue: queue,
      );
    case FoldArrangement.stacked:
      final s = foldClampSplit(split);
      final lyricsHeight = (c.height - foldGap) * s;
      final lyricsBoth = Rect.fromLTWH(c.left, c.top, c.width, lyricsHeight);
      final queueBoth = Rect.fromLTRB(
        c.left,
        lyricsBoth.bottom + foldGap,
        c.right,
        c.bottom,
      );
      final both = lyrics && queue;
      return FoldCards(
        lyrics: lyrics && !queue ? c : lyricsBoth,
        queue: queue && !lyrics ? c : queueBoth,
        showLyrics: lyrics,
        showQueue: queue,
        divider: both
            ? Rect.fromCenter(
                center: Offset(c.center.dx, lyricsBoth.bottom + foldGap / 2),
                width: math.min(160, c.width),
                height: foldDividerHeight,
              )
            : null,
      );
    case FoldArrangement.tabs:
      final both = lyrics && queue;
      final bar = Rect.fromLTWH(c.left, c.top, c.width, foldTabsHeight);
      final below = Rect.fromLTRB(
        c.left,
        bar.bottom + foldGap / 2,
        c.right,
        c.bottom,
      );
      final place = both ? below : c;
      return FoldCards(
        lyrics: place,
        queue: place,
        showLyrics: lyrics && (!both || tab == FoldTab.lyrics),
        showQueue: queue && (!both || tab == FoldTab.queue),
        tabs: both ? bar : null,
      );
  }
}

/// [split] within the limits a stacked column allows.
double foldClampSplit(double split) =>
    split.isFinite ? split.clamp(foldSplitMin, foldSplitMax) : foldSplitDefault;

/// What the wide player shows, remembered between openings (Hive
/// 'settings'): the lyrics card, the queue card, the split of a stacked
/// column and the tab of a short one.
class FoldPlayerPrefs {
  const FoldPlayerPrefs({
    this.lyrics = true,
    this.queue = true,
    this.split = foldSplitDefault,
    this.tab = FoldTab.lyrics,
  });

  final bool lyrics;
  final bool queue;
  final double split;
  final FoldTab tab;

  static const _key = 'breezeFoldPlayer';

  FoldPlayerPrefs copyWith({
    bool? lyrics,
    bool? queue,
    double? split,
    FoldTab? tab,
  }) => FoldPlayerPrefs(
    lyrics: lyrics ?? this.lyrics,
    queue: queue ?? this.queue,
    split: split ?? this.split,
    tab: tab ?? this.tab,
  );

  Map<String, Object> toMap() => {
    'lyrics': lyrics,
    'queue': queue,
    'split': split,
    'tab': tab.name,
  };

  /// Reads a stored map; anything missing or odd takes its default.
  static FoldPlayerPrefs fromMap(Object? value) {
    if (value is! Map) return const FoldPlayerPrefs();
    final split = value['split'];
    return FoldPlayerPrefs(
      lyrics: value['lyrics'] != false,
      queue: value['queue'] != false,
      split: split is num ? foldClampSplit(split.toDouble()) : foldSplitDefault,
      tab: value['tab'] == FoldTab.queue.name ? FoldTab.queue : FoldTab.lyrics,
    );
  }

  /// What was chosen last; the defaults when nothing was (or Hive is not
  /// open, in tests).
  static FoldPlayerPrefs load() {
    try {
      if (!Hive.isBoxOpen('settings')) return const FoldPlayerPrefs();
      return fromMap(Hive.box('settings').get(_key));
    } catch (_) {
      return const FoldPlayerPrefs();
    }
  }

  Future<void> save() async {
    try {
      if (!Hive.isBoxOpen('settings')) return;
      await Hive.box('settings').put(_key, toMap());
    } catch (_) {}
  }
}
