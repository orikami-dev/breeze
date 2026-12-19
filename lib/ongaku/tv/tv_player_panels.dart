/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1 (lot lecteur): the parts of the TV player made for a weak
/// TV GPU: artwork decoded at the size shown, a backdrop without blur, the
/// lyrics and the queue as plain panels (no blur, no shader mask, no word
/// by word animation: the line sung is lit by colour and weight only).
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/l10n/tv_player_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart' show OndeaQueueSource;
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/utilities/artwork_provider.dart';

// ---------------------------------------------------------------- images

/// The artwork at [url], decoded at about the size it is shown (a TV has
/// little memory: a full-size cover is several megabytes once decoded).
class BreezeTvArt extends StatelessWidget {
  const BreezeTvArt(this.url, {super.key, this.radius = 0});

  final String? url;
  final double radius;

  /// Decode width for [logical] dp shown at [ratio]: by steps of 64 px,
  /// so a panel opening does not decode the cover again.
  static int decodeWidth(double logical, double ratio) {
    if (!logical.isFinite || logical <= 0) return 128;
    final px = logical * ratio;
    return ((px / 64).ceil() * 64).clamp(64, 1024);
  }

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    final Widget child;
    if (url == null || url.isEmpty) {
      child = const _ArtPlaceholder();
    } else {
      final ratio = MediaQuery.devicePixelRatioOf(context);
      child = LayoutBuilder(
        builder: (context, box) => Image(
          image: ResizeImage(
            ArtworkProvider.get(url),
            width: decodeWidth(box.biggest.shortestSide, ratio),
          ),
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const _ArtPlaceholder(),
        ),
      );
    }
    if (radius <= 0) return child;
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
  }
}

class _ArtPlaceholder extends StatelessWidget {
  const _ArtPlaceholder();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.white.withValues(alpha: 0.08),
      child: LayoutBuilder(
        builder: (context, box) => Center(
          child: Icon(
            Icons.music_note_rounded,
            size: (box.biggest.shortestSide * 0.32).clamp(16.0, 72.0),
            color: Colors.white.withValues(alpha: 0.3),
          ),
        ),
      ),
    );
  }
}

/// Under the whole player: the song's cover decoded tiny (24 px) and
/// stretched over the screen, which blurs it for free, darkened. Drawn
/// once per song (no blur filter, no animation).
class BreezeTvPlayerBackdrop extends StatelessWidget {
  const BreezeTvPlayerBackdrop({super.key, required this.url});

  final String? url;

  /// Width the backdrop's cover is decoded at.
  static const int decodeWidth = 24;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF0B0B0F)),
          if (url != null && url.isNotEmpty)
            Image(
              key: const ValueKey('breeze-tv-player-backdrop'),
              image: ResizeImage(ArtworkProvider.get(url), width: decodeWidth),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.low,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x99000000), Color(0xD9000000)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- pane

/// A panel of the player: a header and its content on a faint plate,
/// outlined while it has the remote. No clip, no blur: the lists clip to
/// their own rectangle.
class BreezeTvPane extends StatelessWidget {
  const BreezeTvPane({
    super.key,
    required this.title,
    required this.focused,
    required this.child,
    this.hint,
  });

  final String title;
  final bool focused;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: focused ? 0.1 : 0.06),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: focused
              ? Colors.white.withValues(alpha: 0.9)
              : Colors.white.withValues(alpha: 0.1),
          width: focused ? 2.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                  if (focused && hint != null)
                    Text(
                      hint,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.6),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- lyrics

/// Finds the lyrics of a song (tests give their own).
typedef BreezeTvLyricsLoader = Future<TimedLyrics?> Function(MediaItem item);

BreezeTvLyricsLoader breezeTvLyricsLoader = fetchTimedLyrics;

/// The lyrics of [item]. They follow the song (the line sung lit, kept in
/// the upper third); while the panel has the remote, Up and Down scroll
/// them ([BreezeTvLyricsPanelState.scroll]) and they stop following.
class BreezeTvLyricsPanel extends StatefulWidget {
  const BreezeTvLyricsPanel({
    super.key,
    required this.item,
    required this.focusNode,
    required this.positions,
    required this.position,
    this.fontSize = 24,
  });

  final MediaItem item;
  final FocusNode focusNode;
  final Stream<PositionData> positions;

  /// The position now (the stream only speaks when it changes).
  final Duration Function() position;
  final double fontSize;

  @override
  State<BreezeTvLyricsPanel> createState() => BreezeTvLyricsPanelState();
}

class BreezeTvLyricsPanelState extends State<BreezeTvLyricsPanel> {
  final _scroll = ScrollController();
  StreamSubscription<PositionData>? _positions;
  TimedLyrics? _lyrics;
  bool _ready = false;
  bool _focused = false;
  int _current = -1;
  List<GlobalKey> _keys = const [];

  /// The line lit, for tests (-1 before the first one).
  @visibleForTesting
  int get currentLine => _current;

  /// The lines shown, for tests (null: none, or not yet).
  @visibleForTesting
  TimedLyrics? get lyrics => _lyrics;

  @override
  void initState() {
    super.initState();
    breezeTvMarkSelfDrawn(widget.focusNode);
    widget.focusNode.addListener(_onFocus);
    _load();
    _positions = widget.positions.listen((data) => _at(data.position));
  }

  @override
  void didUpdateWidget(BreezeTvLyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
      breezeTvMarkSelfDrawn(widget.focusNode);
    }
    if (oldWidget.item.id != widget.item.id) {
      _lyrics = null;
      _ready = false;
      _current = -1;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _load();
    }
  }

  Future<void> _load() async {
    final id = widget.item.id;
    final known = timedLyricsInMemory(id);
    if (known != null) {
      _show(known.lyrics);
      return;
    }
    TimedLyrics? found;
    try {
      found = await breezeTvLyricsLoader(widget.item);
    } catch (e) {
      logger.log('Breeze TV: lyrics failed', error: e);
    }
    if (!mounted || widget.item.id != id) return;
    setState(() => _show(found));
  }

  void _show(TimedLyrics? lyrics) {
    _ready = true;
    _lyrics = lyrics == null || lyrics.lines.isEmpty ? null : lyrics;
    _keys = [for (final _ in _lyrics?.lines ?? const []) GlobalKey()];
    _current = -1;
    _at(widget.position(), build: false);
  }

  void _onFocus() {
    final focused = widget.focusNode.hasFocus;
    if (focused == _focused || !mounted) return;
    setState(() => _focused = focused);
    // Back to the song once the remote leaves.
    if (!focused) _follow(jump: true);
  }

  void _at(Duration position, {bool build = true}) {
    final lyrics = _lyrics;
    if (lyrics == null || !mounted) return;
    final index = lyricIndexAt(lyrics, position);
    if (index == _current) return;
    if (build) {
      setState(() => _current = index);
    } else {
      _current = index;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) => _follow());
  }

  /// The scroll offset that puts each line's top at the top of the panel.
  List<double> _lineTops() {
    final tops = <double>[];
    for (final key in _keys) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) continue;
      tops.add(viewport.getOffsetToReveal(box, 0).offset);
    }
    return tops;
  }

  void _scrollTo(double target, {bool jump = false}) {
    final position = _scroll.position;
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 1) return;
    if (jump) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  /// Brings the line sung near the top, the line before it above (a whole
  /// line at the top edge: none is cut there), unless the remote reads.
  void _follow({bool jump = false}) {
    if (!mounted || _focused || !_scroll.hasClients) return;
    final tops = _lineTops();
    if (_current <= 0 || tops.length != _keys.length) {
      _scrollTo(0, jump: jump);
      return;
    }
    _scrollTo(tops[_current - 1], jump: jump);
  }

  /// Moves the lyrics by about half the panel, a line's top at the top
  /// edge. False when they cannot move that way (the end, or no lyrics).
  bool scroll(bool down) {
    if (!_scroll.hasClients) return false;
    final position = _scroll.position;
    final pixels = position.pixels;
    final reach = position.viewportDimension * 0.6;
    final tops = _lineTops();
    double? target;
    if (down) {
      for (final top in tops) {
        if (top > pixels + 1 && top <= pixels + reach) target = top;
      }
      target ??= tops.where((t) => t > pixels + 1).firstOrNull;
    } else {
      for (final top in tops.reversed) {
        if (top < pixels - 1 && top >= pixels - reach) target = top;
      }
      target ??= tops.lastWhere((t) => t < pixels - 1, orElse: () => 0);
    }
    if (target == null) return false;
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - pixels).abs() < 1) return false;
    _scrollTo(target);
    return true;
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    unawaited(_positions?.cancel());
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    return Focus(
      focusNode: widget.focusNode,
      child: BreezeTvPane(
        key: const ValueKey('breeze-tv-player-lyrics-panel'),
        title: tv.lyrics,
        focused: _focused,
        hint: TvPlayerStrings.of(context).scrollHint,
        child: _body(context, tv),
      ),
    );
  }

  Widget _body(BuildContext context, TvStrings tv) {
    final lyrics = _lyrics;
    if (!_ready || lyrics == null) {
      return Center(
        child: Text(
          _ready ? tv.noLyrics : '…',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: Colors.white.withValues(alpha: 0.55),
          ),
        ),
      );
    }
    final size = widget.fontSize;
    TextStyle style(double alpha, FontWeight weight) => TextStyle(
      fontFamily: 'Inter',
      fontSize: size,
      height: 1.22,
      fontWeight: weight,
      letterSpacing: -0.3,
      color: Colors.white.withValues(alpha: alpha),
    );
    final lit = style(1, FontWeight.w800);
    final next = style(0.5, FontWeight.w700);
    final past = style(0.34, FontWeight.w700);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        controller: _scroll,
        physics: const ClampingScrollPhysics(),
        // Room under the last line so it can ride in the upper third.
        padding: EdgeInsets.fromLTRB(18, 6, 18, box.maxHeight * 0.6),
        child: RepaintBoundary(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, line) in lyrics.lines.indexed)
                Padding(
                  key: _keys[i],
                  padding: EdgeInsets.symmetric(vertical: size * 0.24),
                  child: Text(
                    line.text.trim().isEmpty ? lyricPauseText : line.text,
                    style: i == _current
                        ? lit
                        : i < _current
                        ? past
                        : next,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- queue

/// Height of a queue row at the text size of [context].
double breezeTvQueueRowExtent(BuildContext context) {
  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
  return (16 + 31 * 1.3 * scale).clamp(58.0, 120.0);
}

/// The song playing and those after it. OK on a row plays it; OK held (or
/// the menu key) opens its actions: Lire, Monter, Descendre, Retirer de la
/// file, favoris, Aller à l'artiste. Built lazily: a queue of 500 titles
/// builds the rows on screen only.
class BreezeTvQueuePanel extends StatefulWidget {
  const BreezeTvQueuePanel({
    super.key,
    required this.source,
    required this.nodeOf,
    required this.controller,
    required this.onLayout,
  });

  final OndeaQueueSource source;

  /// The focus node of a row (row 0: the song playing).
  final FocusNode Function(int row) nodeOf;
  final ScrollController controller;

  /// How many rows there are (the song playing and those after it), and
  /// the height of one: the rows fill the panel exactly, none cut.
  final void Function(int rows, double extent) onLayout;

  @override
  State<BreezeTvQueuePanel> createState() => _BreezeTvQueuePanelState();
}

class _BreezeTvQueuePanelState extends State<BreezeTvQueuePanel> {
  bool _focused = false;
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    // A new song: the list starts with it again, unless the remote reads.
    _changes = widget.source.currentChanges.listen((_) {
      if (!_focused && widget.controller.hasClients) {
        widget.controller.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _menu(BuildContext context, List<Map> queue, int index) {
    final source = widget.source;
    final song = queue[index];
    final current = source.currentIndex;
    final strings = TvPlayerStrings.of(context);
    final tv = TvStrings.of(context);
    final id = song['queueEntryId']?.toString();
    final upcoming = index > current;
    return showBreezeTvActions(
      context,
      title: song['title']?.toString() ?? '',
      subtitle: song['artist']?.toString(),
      artwork: BreezeTvArt(breezeTvQueueArt(song)),
      actions: [
        if (index != current)
          BreezeTvAction(
            id: 'play',
            icon: Icons.play_arrow_rounded,
            label: tv.play,
            run: () => source.play(index),
          ),
        if (upcoming && id != null && index > current + 1)
          BreezeTvAction(
            id: 'moveUp',
            icon: Icons.arrow_upward_rounded,
            label: strings.moveUp,
            run: () => source.move(id, index - 1),
          ),
        if (upcoming && id != null && index < queue.length - 1)
          BreezeTvAction(
            id: 'moveDown',
            icon: Icons.arrow_downward_rounded,
            label: strings.moveDown,
            run: () => source.move(id, index + 1),
          ),
        if (upcoming)
          BreezeTvAction(
            id: 'remove',
            icon: Icons.remove_circle_outline_rounded,
            label: strings.removeFromQueue,
            run: () => source.remove(index),
          ),
        // The favourites and the artist, as on every song of the TV.
        ...breezeTvSongActions(
          context,
          song,
        ).where((a) => a.id == 'like' || a.id == 'artist'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    final extent = breezeTvQueueRowExtent(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: BreezeTvPane(
        key: const ValueKey('breeze-tv-player-queue-panel'),
        title: tv.upNext,
        focused: _focused,
        child: StreamBuilder<List<Map>>(
          stream: widget.source.queue,
          builder: (context, snapshot) {
            final queue = snapshot.data ?? const <Map>[];
            final current = widget.source.currentIndex.clamp(0, queue.length);
            final rows = queue.length - current;
            if (rows <= 0) {
              widget.onLayout(0, extent);
              return _empty(context);
            }
            return LayoutBuilder(
              builder: (context, box) {
                // Whole rows only: the height shared between as many rows
                // as fit, so no row is cut at the bottom.
                final fit = (box.maxHeight / extent).floor().clamp(1, 1000);
                final row = box.maxHeight.isFinite
                    ? box.maxHeight / fit
                    : extent;
                widget.onLayout(rows, row);
                return ListView.builder(
                  key: const ValueKey('breeze-tv-player-queue-list'),
                  controller: widget.controller,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemExtent: row,
                  itemCount: rows + (rows == 1 ? 1 : 0),
                  itemBuilder: (context, row) {
                    if (row >= rows) return _empty(context);
                    final index = current + row;
                    return BreezeTvQueueRow(
                      key: ValueKey('breeze-tv-player-queue-row-$row'),
                      song: queue[index],
                      focusNode: widget.nodeOf(row),
                      playing: row == 0,
                      onTap: () => widget.source.play(index),
                      onMenu: () => unawaited(_menu(context, queue, index)),
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) => Center(
    child: Text(
      TvPlayerStrings.of(context).nothingNext,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: Colors.white.withValues(alpha: 0.5),
      ),
    ),
  );
}

/// The small cover of a queue row: the low resolution one first.
String? breezeTvQueueArt(Map song) =>
    (song['lowResImage'] ?? song['image'] ?? song['highResImage'])?.toString();

class BreezeTvQueueRow extends StatelessWidget {
  const BreezeTvQueueRow({
    super.key,
    required this.song,
    required this.focusNode,
    required this.playing,
    required this.onTap,
    required this.onMenu,
  });

  final Map song;
  final FocusNode focusNode;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return BreezeTvPressable(
      focusNode: focusNode,
      onTap: onTap,
      onMenu: onMenu,
      semanticLabel: song['title']?.toString(),
      builder: (context, focused) {
        final fg = focused ? Colors.black : Colors.white;
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: focused
                ? Colors.white
                : Colors.white.withValues(alpha: playing ? 0.12 : 0),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 40,
                child: BreezeTvArt(breezeTvQueueArt(song), radius: 8),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song['title']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                    Text(
                      song['artist']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13.5,
                        color: fg.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              if (playing) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.graphic_eq_rounded,
                  color: focused ? primary : Colors.white,
                  size: 22,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
