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

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/dj/dj_widgets.dart';
import 'package:musify/ongaku/harmonie/song_swipe.dart';
import 'package:musify/ongaku/l10n/harmonie_strings.dart';
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/l10n/lecture_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_popover.dart';
import 'package:musify/ongaku/widgets/swipe_to_like.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/song_artwork.dart';

/// What the queue view needs from the player. [MusifyQueueSource] reads
/// Musify's audio handler; tests give a fake.
abstract class OndeaQueueSource {
  /// The whole queue, songs already played included.
  Stream<List<Map>> get queue;

  /// Index of the song playing in [queue].
  int get currentIndex;

  /// Fires when the song playing changes, the queue staying the same.
  Stream<void> get currentChanges;

  Future<void> play(int index);
  Future<void> remove(int index);

  /// Moves the entry [entryId] to [targetIndex] in the whole queue, the
  /// index it has once moved.
  Future<void> move(String entryId, int targetIndex);

  /// Removes every song after the current one.
  Future<void> clearUpNext();

  /// Breeze 2.3: puts [song], just removed, back at [index] of the whole
  /// queue (« Annuler »).
  Future<void> restore(Map song, int index);

  /// Endless radio: similar songs follow when the queue ends.
  ValueListenable<bool> get autoplay;
  void setAutoplay(bool on);

  /// Autoplay needs the network.
  ValueListenable<bool> get offline;

  bool isLiked(Map song);
  Future<void> toggleLike(BuildContext context, Map song);
}

/// The queue of Musify's audio handler.
class MusifyQueueSource implements OndeaQueueSource {
  const MusifyQueueSource();

  @override
  Stream<List<Map>> get queue => audioHandler.queueAsMapStream;

  @override
  int get currentIndex => audioHandler.currentQueueIndex;

  @override
  Stream<void> get currentChanges => audioHandler.mediaItem.map((_) {});

  @override
  Future<void> play(int index) => audioHandler.skipToSong(index);

  @override
  Future<void> remove(int index) => audioHandler.removeFromQueue(index);

  @override
  Future<void> move(String entryId, int targetIndex) =>
      audioHandler.reorderQueueById(entryId, targetIndex);

  @override
  Future<void> clearUpNext() async {
    // From the end, so the indexes still to remove do not move.
    final length = audioHandler.queue.valueOrNull?.length ?? 0;
    for (var i = length - 1; i > audioHandler.currentQueueIndex; i--) {
      await audioHandler.removeFromQueue(i);
    }
  }

  @override
  Future<void> restore(Map song, int index) async {
    // A new entry at the end, moved to the place the song had.
    final copy = Map<String, dynamic>.fromEntries(
      song.entries
          .where((e) => e.key != 'queueEntryId')
          .map((e) => MapEntry(e.key.toString(), e.value)),
    );
    await audioHandler.addToQueue(copy);
    final queue = audioHandler.browserQueue;
    if (queue.isEmpty) return;
    final target = index.clamp(0, queue.length - 1);
    if (target == queue.length - 1) return;
    final id = audioHandler.ensureBrowserQueueEntryId(queue.last);
    await audioHandler.reorderQueueById(id, target);
  }

  @override
  ValueListenable<bool> get autoplay => playNextSongAutomatically;

  @override
  void setAutoplay(bool on) {
    // Same storage as the switch in Musify's settings.
    addOrUpdateData<bool>('settings', 'playNextSongAutomatically', on);
    playNextSongAutomatically.value = on;
  }

  @override
  ValueListenable<bool> get offline => offlineMode;

  @override
  bool isLiked(Map song) => isSongAlreadyLiked(song['ytid']);

  @override
  Future<void> toggleLike(BuildContext context, Map song) =>
      ongakuToggleLike(context, song);
}

/// Stable identity of a queue entry: the same song can be in the queue
/// twice, each copy has its own entry id.
String queueEntryKey(Map song, int index) =>
    song['queueEntryId']?.toString() ?? '${song['ytid']}#$index';

/// The queue of the full screen player: the songs already played above
/// (greyed, a tap plays one again), then "À suivre" with the autoplay
/// switch. Drag ≡ to move a song, swipe left to remove it, right to add it
/// to the favourites. It opens on "À suivre" with the last song played just
/// showing above it.
class OndeaQueueView extends StatefulWidget {
  const OndeaQueueView({
    super.key,
    this.dense = false,
    this.source,
    this.artworkBuilder,
    this.showAutoplay = true,
    this.showRecent = true,
  });

  /// Breeze 2.2: « Historique », the songs played before (all sessions).
  final bool showRecent;

  /// The "Lecture automatique" card; the player shows a button instead,
  /// next to shuffle and repeat.
  final bool showAutoplay;

  /// In the side panel and the compact layouts: no side margins.
  final bool dense;

  /// Defaults to Musify's audio handler.
  final OndeaQueueSource? source;

  /// Defaults to the song's artwork.
  final Widget Function(Map song)? artworkBuilder;

  @override
  State<OndeaQueueView> createState() => _OndeaQueueViewState();
}

class _OndeaQueueViewState extends State<OndeaQueueView> {
  static const _rowHeight = 64.0;
  final _upNextKey = UniqueKey();
  final _scroll = ScrollController();
  bool _peeked = false;

  StreamSubscription<List<Map>>? _subscription;
  StreamSubscription<void>? _currentSubscription;
  List<Map> _queue = const [];
  int _current = -1;

  late OndeaQueueSource _source;

  @override
  void initState() {
    super.initState();
    _source = widget.source ?? const MusifyQueueSource();
    _listen();
  }

  @override
  void didUpdateWidget(OndeaQueueView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source) {
      _source = widget.source ?? const MusifyQueueSource();
      _listen();
    }
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    unawaited(_currentSubscription?.cancel());
    _current = _source.currentIndex;
    _subscription = _source.queue.listen((queue) {
      if (!mounted) return;
      setState(() {
        _queue = queue;
        _current = _source.currentIndex;
      });
    });
    _currentSubscription = _source.currentChanges.listen((_) {
      if (!mounted || _source.currentIndex == _current) return;
      setState(() => _current = _source.currentIndex);
    });
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_currentSubscription?.cancel());
    _scroll.dispose();
    super.dispose();
  }

  int get _start => _current + 1;

  List<Map> get _upcoming =>
      _start >= 0 && _start < _queue.length ? _queue.sublist(_start) : [];

  List<Map> get _played => _current > 0 && _current <= _queue.length
      ? _queue.sublist(0, _current)
      : const [];

  /// Shows the new order at once; the handler's queue follows.
  void _reorder(int oldIndex, int newIndex) {
    final upcoming = _upcoming;
    if (oldIndex < 0 || oldIndex >= upcoming.length) return;
    final target = newIndex.clamp(0, upcoming.length - 1);
    if (target == oldIndex) return;
    final song = upcoming[oldIndex];
    final id = song['queueEntryId']?.toString();
    if (id == null) return;
    HapticFeedback.selectionClick();
    final moved = List<Map>.of(upcoming)
      ..removeAt(oldIndex)
      ..insert(target, song);
    setState(() => _queue = [..._queue.take(_start), ...moved]);
    unawaited(_source.move(id, _start + target));
  }

  /// Takes the row out at once: a dismissed row must leave the tree in the
  /// same frame.
  void _remove(int upcomingIndex) {
    final index = _start + upcomingIndex;
    if (index >= _queue.length) return;
    setState(() => _queue = List<Map>.of(_queue)..removeAt(index));
    unawaited(_source.remove(index));
  }

  /// Swiped away: removed, with « Annuler » on a banner above the player
  /// (a snack bar would show behind it).
  void _removeWithUndo(int upcomingIndex, Map song) {
    final index = _start + upcomingIndex;
    if (index >= _queue.length) return;
    final strings = HarmonieStrings.of(context);
    _remove(upcomingIndex);
    showOndeaBanner(
      Overlay.of(context, rootOverlay: true),
      strings.removed,
      icon: Icons.playlist_remove_rounded,
      duration: const Duration(seconds: 4),
      actionLabel: strings.undo,
      onAction: () => unawaited(_source.restore(song, index)),
    );
  }

  void _clear() {
    if (_upcoming.isEmpty) return;
    setState(() => _queue = _queue.take(_start).toList());
    unawaited(_source.clearUpNext());
    // Above the player: a snack bar would show behind it.
    showOndeaBanner(
      Overlay.of(context, rootOverlay: true),
      LecteurStrings.of(context).queueCleared,
      icon: Icons.playlist_remove_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Once there is a history, show its last song just above "À suivre",
    // unless the list was scrolled already.
    if (_played.isNotEmpty && !_peeked) {
      _peeked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients && _scroll.offset == 0) {
          _scroll.jumpTo(-_rowHeight * 0.9);
        }
      });
    }

    return LayoutBuilder(
      builder: (context, constraints) =>
          _build(context, constraints.maxHeight < 380 || widget.dense),
    );
  }

  /// [compact]: little height (small phones, large text, panels).
  Widget _build(BuildContext context, bool compact) {
    final strings = LecteurStrings.of(context);
    final harmonie = HarmonieStrings.of(context);
    final side = widget.dense ? 0.0 : 24.0;
    final upcoming = _upcoming;
    final played = _played;

    return ShaderMask(
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, _white, _white, Colors.transparent],
        stops: [0, 0.04, 0.9, 1],
      ).createShader(rect),
      blendMode: BlendMode.dstIn,
      child: CustomScrollView(
        controller: _scroll,
        center: _upNextKey,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          // Before the centre, slivers grow upwards: the last song played
          // comes first, right above "À suivre".
          if (played.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: SliverList.builder(
                itemCount: played.length + 1,
                itemBuilder: (context, i) {
                  if (i == played.length) {
                    return _Title(strings.history, top: 4);
                  }
                  final index = _current - 1 - i;
                  return Opacity(
                    opacity: 0.45,
                    child: _QueueRow(
                      song: played[index],
                      artwork: _artwork(played[index]),
                      onTap: () => unawaited(_source.play(index)),
                    ),
                  );
                },
              ),
            ),
          SliverToBoxAdapter(
            key: _upNextKey,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (played.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Divider(
                        height: 1,
                        thickness: 0.5,
                        color: _whiteA(0.25),
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      _Title(strings.upNext),
                      // Breeze 2.4: in a narrow card (open Fold) or with
                      // large text, the actions shrink rather than overflow.
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerEnd,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Breeze 3.0: « Mix DJ » (lib/ongaku/dj/).
                                const DjQueueToggle(),
                                // Breeze 2.2: songs played before, to go
                                // back to one skipped by mistake.
                                if (widget.showRecent)
                                  Builder(
                                    builder: (anchor) => OndeaTextAction(
                                      label: LectureStrings.of(context).recent,
                                      onTap: () => showOndeaRecentSheet(
                                        anchor,
                                        artworkBuilder: _artwork,
                                      ),
                                    ),
                                  ),
                                AnimatedOpacity(
                                  opacity: upcoming.isEmpty ? 0 : 1,
                                  duration: OngakuMotion.quick,
                                  child: OndeaTextAction(
                                    label: strings.clear,
                                    onTap: upcoming.isEmpty ? null : _clear,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (widget.showAutoplay)
                    _AutoplayCard(source: _source, dense: compact),
                  if (upcoming.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        strings.queueEmpty,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _whiteA(0.6), fontSize: 15),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 4, side, 24),
            sliver: SliverReorderableList(
              itemCount: upcoming.length,
              proxyDecorator: (child, _, animation) => AnimatedBuilder(
                animation: animation,
                builder: (context, child) => Material(
                  color: _whiteA(0.12 * animation.value),
                  borderRadius: BorderRadius.circular(10),
                  child: child,
                ),
                child: child,
              ),
              onReorderItem: _reorder,
              itemBuilder: (context, i) {
                final song = upcoming[i];
                final key = queueEntryKey(song, _start + i);
                // Breeze 2.3: the swipes of every song row (harmonie/):
                // right for the favourite, left to remove, with « Annuler ».
                return OndeaSongSwipe(
                  key: ValueKey(key),
                  identity: key,
                  liked: () => _source.isLiked(song),
                  likeLabel: _source.isLiked(song)
                      ? harmonie.removeFromFavourites
                      : harmonie.addToFavourites,
                  onLike: () => _source.toggleLike(context, song),
                  removeLabel: strings.removeFromQueue,
                  removeIcon: Icons.playlist_remove_rounded,
                  onRemove: () {
                    _removeWithUndo(i, song);
                    return true;
                  },
                  // Breeze 3.0: the « Mix DJ » badge (lib/ongaku/dj/).
                  child: DjMixGap(
                    out: i > 0
                        ? upcoming[i - 1]
                        : (_current >= 0 && _current < _queue.length
                              ? _queue[_current]
                              : null),
                    into: song,
                    child: _QueueRow(
                      song: song,
                      artwork: _artwork(song),
                      onTap: () => unawaited(_source.play(_start + i)),
                      dragIndex: i,
                      dragLabel: strings.reorderHint,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _artwork(Map song) =>
      widget.artworkBuilder?.call(song) ??
      SongArtworkWidget(
        metadata: mapToMediaItem(song),
        size: 50,
        borderRadius: 5,
      );
}

const _white = Colors.white;
Color _whiteA(double a) => Colors.white.withValues(alpha: a);

/// A word to tap ("Effacer", "Désactiver"), white on the artwork's colours,
/// in the page's font (a TextButton would bring the theme's).
class OndeaTextAction extends StatelessWidget {
  const OndeaTextAction({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: const TextStyle(
                  color: _white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.top = 12});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(0, top, 0, 6),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          color: _white,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
    ),
  );
}

/// "Lecture automatique": a visible switch, greyed in offline mode.
class _AutoplayCard extends StatelessWidget {
  const _AutoplayCard({required this.source, this.dense = false});

  final OndeaQueueSource source;

  /// Panels and half folded phones: one line, the explanation for screen
  /// readers only (the offline note still shows).
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: source.offline,
      builder: (context, offline, _) => ValueListenableBuilder<bool>(
        valueListenable: source.autoplay,
        builder: (context, on, _) {
          final active = on && !offline;
          return Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Material(
              color: _whiteA(0.1),
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: MergeSemantics(
                child: InkWell(
                  onTap: offline ? null : () => source.setAutoplay(!on),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      dense ? 4 : 10,
                      8,
                      dense ? 4 : 10,
                    ),
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: OngakuMotion.quick,
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: active ? _whiteA(0.85) : _whiteA(0.14),
                          ),
                          child: Icon(
                            Icons.all_inclusive_rounded,
                            size: 20,
                            color: active
                                ? Colors.black.withValues(alpha: 0.75)
                                : _whiteA(0.7),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.autoplay,
                                style: const TextStyle(
                                  color: _white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (offline || !dense) ...[
                                const SizedBox(height: 1),
                                Text(
                                  offline
                                      ? strings.autoplayOffline
                                      : strings.autoplayDesc,
                                  style: TextStyle(
                                    color: _whiteA(0.62),
                                    fontSize: 12.5,
                                    height: 1.25,
                                  ),
                                ),
                              ] else
                                Semantics(
                                  label: strings.autoplayDesc,
                                  child: const SizedBox.shrink(),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Switch(
                          value: active,
                          onChanged: offline ? null : source.setAutoplay,
                          activeThumbColor: Colors.black.withValues(alpha: 0.8),
                          activeTrackColor: _whiteA(0.85),
                          inactiveThumbColor: _whiteA(0.85),
                          inactiveTrackColor: _whiteA(0.18),
                          trackOutlineColor: const WidgetStatePropertyAll(
                            Colors.transparent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.song,
    required this.artwork,
    required this.onTap,
    this.dragIndex,
    this.dragLabel,
  });

  final Map song;
  final Widget artwork;
  final VoidCallback onTap;

  /// Null for songs already played: they cannot be moved.
  final int? dragIndex;
  final String? dragLabel;

  @override
  Widget build(BuildContext context) {
    final artist = song['artist']?.toString() ?? '';
    final dragIndex = this.dragIndex;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            SizedBox.square(dimension: 50, child: artwork),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song['title']?.toString() ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _white,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (artist.isNotEmpty)
                    Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _whiteA(0.6), fontSize: 14),
                    ),
                ],
              ),
            ),
            if (dragIndex != null)
              ReorderableDragStartListener(
                index: dragIndex,
                child: Tooltip(
                  message: dragLabel ?? '',
                  excludeFromSemantics: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Icon(
                      Icons.drag_handle_rounded,
                      color: _whiteA(0.45),
                      semanticLabel: dragLabel,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ recently played

/// Breeze 2.2: the last [limit] songs played (all sessions, most recent
/// first) from Musify's recently played list, without broken entries.
List<Map> ondeaRecentSongs(Iterable<Object?> recent, {int limit = 50}) => [
  for (final song in recent.whereType<Map>())
    if ((song['ytid']?.toString() ?? '').isNotEmpty) song,
].take(limit).toList();

/// Plays [song] now, the queue kept: it goes right after the song playing.
Future<void> ondeaPlayRecent(Map song) async {
  final empty = (audioHandler.queue.valueOrNull ?? const []).isEmpty;
  await audioHandler.addToQueue(Map.of(song), playNext: true);
  if (!empty) await audioHandler.skipToSong(audioHandler.currentQueueIndex + 1);
}

/// « Historique »: the songs played before, in the player's glass sheet; a
/// tap plays one again.
void showOndeaRecentSheet(
  BuildContext anchor, {
  List<Map> Function()? songs,
  Future<void> Function(Map song) play = ondeaPlayRecent,
  Widget Function(Map song)? artworkBuilder,
}) {
  final strings = LectureStrings.of(anchor);
  final list = (songs ?? () => ondeaRecentSongs(userRecentlyPlayed.value))();
  unawaited(
    showOngakuPopover<void>(
      anchor,
      width: 340,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Title(strings.recentTitle, top: 0),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                strings.recentEmpty,
                textAlign: TextAlign.center,
                style: TextStyle(color: _whiteA(0.6), fontSize: 15),
              ),
            ),
          for (final song in list)
            _QueueRow(
              song: song,
              artwork:
                  artworkBuilder?.call(song) ??
                  SongArtworkWidget(
                    metadata: mapToMediaItem(song),
                    size: 50,
                    borderRadius: 5,
                  ),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(play(song));
              },
            ),
        ],
      ),
    ),
  );
}
