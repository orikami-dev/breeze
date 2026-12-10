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

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/bibliotheque/library_filters.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/harmonie/swipe_remove.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/l10n/harmonie_strings.dart';
import 'package:musify/ongaku/l10n/tags_strings.dart'; // Breeze 2.5
import 'package:musify/ongaku/tags/tag_editor_page.dart'; // Breeze 2.5
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/playlist_dialogs.dart';

/// The key a song is selected by: its id, or its title and artist.
String ondeaSongKey(Map song) {
  final id = song['ytid']?.toString() ?? '';
  return id.isNotEmpty ? id : '${song['title']}|${song['artist']}';
}

/// The songs picked in a list after a long press.
class OndeaSongSelection extends ChangeNotifier {
  final _keys = <String>{};
  bool _active = false;

  /// True from the first long press until the selection is left.
  bool get active => _active;

  int get count => _keys.length;

  bool contains(Map song) => _keys.contains(ondeaSongKey(song));

  /// Enters selection with [song] selected.
  void start(Map song) {
    _active = true;
    _keys.add(ondeaSongKey(song));
    notifyListeners();
  }

  /// Selects or deselects [song]; leaves selection when nothing is left.
  void toggle(Map song) {
    final key = ondeaSongKey(song);
    if (!_keys.remove(key)) _keys.add(key);
    if (_keys.isEmpty) _active = false;
    notifyListeners();
  }

  /// Selects every song of [songs].
  void selectAll(Iterable<Map> songs) {
    _active = true;
    _keys.addAll(songs.map(ondeaSongKey));
    notifyListeners();
  }

  /// Leaves selection.
  void clear() {
    if (!_active && _keys.isEmpty) return;
    _active = false;
    _keys.clear();
    notifyListeners();
  }

  /// The selected songs of [source], in its order (not the order they
  /// were picked in), each once.
  List<Map> pick(List<Map> source) {
    final seen = <String>{};
    return [
      for (final song in source)
        if (_keys.contains(ondeaSongKey(song)) && seen.add(ondeaSongKey(song)))
          song,
    ];
  }
}

/// What the bar's remove button takes the songs out of.
enum OndeaRemovalKind { playlist, liked, history }

/// The remove action of a list (a playlist, the liked songs, the history).
class OndeaSelectionRemoval {
  const OndeaSelectionRemoval({required this.kind, required this.onRemove});

  final OndeaRemovalKind kind;
  final FutureOr<void> Function(List<Map> songs) onRemove;
}

/// Everything the action bar does to songs, behind one interface so the
/// bar can be tested without a player.
abstract class OndeaSongActions {
  const OndeaSongActions();

  bool get offline;
  Future<void> playNext(List<Map> songs);
  Future<void> addToQueue(List<Map> songs);
  void addToPlaylist(BuildContext context, List<Map> songs);
  bool isDownloaded(Map song);
  Future<bool> download(Map song);
  Future<bool> removeDownload(Map song);
  void toast(BuildContext context, String text);
}

/// The app's player, playlists and downloads.
class OndeaAppSongActions extends OndeaSongActions {
  const OndeaAppSongActions();

  @override
  bool get offline => offlineMode.value;

  @override
  Future<void> playNext(List<Map> songs) async {
    if (audioHandler.browserQueue.isEmpty) {
      await audioHandler.addPlaylistToQueue(
        songs,
        replace: true,
        shuffle: false,
      );
      return;
    }
    // Each one goes right after the current song: last first keeps the
    // list's order.
    for (final song in songs.reversed) {
      await audioHandler.playNext(song);
    }
  }

  @override
  Future<void> addToQueue(List<Map> songs) async {
    if (audioHandler.browserQueue.isEmpty) {
      await audioHandler.addPlaylistToQueue(
        songs,
        replace: true,
        shuffle: false,
      );
      return;
    }
    for (final song in songs) {
      await audioHandler.addToQueue(song);
    }
  }

  @override
  void addToPlaylist(BuildContext context, List<Map> songs) =>
      showAddToPlaylistDialog(context, songs: songs);

  @override
  bool isDownloaded(Map song) => isSongAlreadyOffline(song['ytid']);

  @override
  Future<bool> download(Map song) => makeSongOffline(song);

  @override
  Future<bool> removeDownload(Map song) => offlinePlaylistService
      .removeSongFromOfflineAndResync(song['ytid']?.toString() ?? '');

  @override
  void toast(BuildContext context, String text) => showToast(context, text);
}

/// Downloads [songs], two at a time; returns how many worked and failed.
Future<({int done, int failed})> ondeaDownloadSongs(
  OndeaSongActions actions,
  List<Map> songs,
) async {
  var done = 0;
  var failed = 0;
  final queue = [...songs];
  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final song = queue.removeAt(0);
      try {
        (await actions.download(song)) ? done++ : failed++;
      } catch (e) {
        failed++;
        logger.log('Breeze: download failed', error: e);
      }
    }
  }

  await Future.wait([worker(), worker()]);
  return (done: done, failed: failed);
}

/// Removes [songs] from a user playlist whose stored order is [canonical]
/// and returns its new list. Storage is updated by Musify's
/// `removeSongFromPlaylist`, song by song.
List<dynamic> ondeaRemoveFromPlaylist(
  Map playlist,
  List<dynamic> canonical,
  List<Map> songs,
) {
  final working = <dynamic, dynamic>{
    ...playlist,
    'list': List<dynamic>.from(canonical),
  };
  for (final song in songs) {
    removeSongFromPlaylist(working, song);
  }
  return List<dynamic>.from(working['list'] as List? ?? const []);
}

/// The remove action of Musify's liked songs and history pages.
OndeaSelectionRemoval? ondeaUserSongsRemoval(String page) => switch (page) {
  'liked' => OndeaSelectionRemoval(
    kind: OndeaRemovalKind.liked,
    onRemove: (songs) async {
      for (final song in songs) {
        await updateSongLikeStatus(song['ytid'], false);
      }
    },
  ),
  'recents' => OndeaSelectionRemoval(
    kind: OndeaRemovalKind.history,
    onRemove: (songs) async {
      for (final song in songs) {
        await removeFromRecentlyPlayed(song['ytid']);
      }
    },
  ),
  _ => null,
};

/// The songs of Musify's liked, downloaded and history pages.
List<Map> ondeaUserSongs(String page) => List<Map>.from(
  (page == 'liked'
          ? userLikedSongsList.value
          : page == 'offline'
          ? userOfflineSongs.value
          : userRecentlyPlayed.value)
      .whereType<Map>(),
);

/// Breeze 2.3: true while a list is in selection mode. The selection bar
/// then takes the place of the dock and the mini player (OngakuShell hides
/// them): one glass bar at the bottom, nothing over anything.
final ValueNotifier<bool> ondeaSelecting = ValueNotifier<bool>(false);

final _selecting = <OndeaSongSelection>{};

void _setSelecting(OndeaSongSelection selection, bool active) {
  active ? _selecting.add(selection) : _selecting.remove(selection);
  final value = _selecting.isNotEmpty;
  if (ondeaSelecting.value == value) return;
  // Never during a build (a scope leaving the tree).
  final phase = WidgetsBinding.instance.schedulerPhase;
  if (phase == SchedulerPhase.persistentCallbacks) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ondeaSelecting.value = _selecting.isNotEmpty,
    );
  } else {
    ondeaSelecting.value = value;
  }
}

/// Leaves every selection (the tab changed, a page opened over the list).
void ondeaLeaveSelection() {
  for (final selection in _selecting.toList()) {
    selection.clear();
  }
}

class _SelectionInherited extends InheritedNotifier<OndeaSongSelection> {
  const _SelectionInherited({required super.notifier, required super.child});
}

/// Puts a list of songs in selection mode on a long press: a bar at the
/// bottom shows the count and the actions; back (or the cross) leaves.
/// Wrap each song row in an [OndeaSelectableSong].
class OndeaSongSelectionScope extends StatefulWidget {
  const OndeaSongSelectionScope({
    super.key,
    required this.songs,
    required this.child,
    this.removal,
    this.actions,
    this.listKind,
  });

  /// The songs of the list, in their displayed order ("Select All" and the
  /// order the actions use).
  final List<Map> Function() songs;
  final Widget child;
  final OndeaSelectionRemoval? removal;

  /// Breeze 2.3: what the rows' swipe to the left removes them from (the
  /// favourites, the downloads, the history); null: no such swipe.
  final OndeaListKind? listKind;

  /// Defaults to [OndeaAppSongActions].
  final OndeaSongActions? actions;

  static OndeaSongSelection? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_SelectionInherited>()
      ?.notifier;

  @override
  State<OndeaSongSelectionScope> createState() =>
      _OndeaSongSelectionScopeState();
}

class _OndeaSongSelectionScopeState extends State<OndeaSongSelectionScope> {
  final _selection = OndeaSongSelection();
  double _barHeight = 0;

  OndeaSongActions get _actions =>
      widget.actions ?? const OndeaAppSongActions();

  @override
  void initState() {
    super.initState();
    _selection.addListener(_onSelection);
  }

  void _onSelection() => _setSelecting(_selection, _selection.active);

  @override
  void dispose() {
    _selection.removeListener(_onSelection);
    _setSelecting(_selection, false);
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) {
        final active = _selection.active;
        final media = MediaQuery.of(context);
        return PopScope(
          canPop: !active,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _selection.clear();
          },
          child: _SelectionInherited(
            notifier: _selection,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                // The list scrolls above the bar while it is shown.
                OndeaSongListKind(
                  kind: widget.listKind,
                  child: MediaQuery(
                    data: media.copyWith(
                      padding: media.padding.copyWith(
                        // The bar's height holds the system's inset already.
                        bottom: active
                            ? math.max(media.padding.bottom, _barHeight + 6)
                            : media.padding.bottom,
                      ),
                    ),
                    child: widget.child,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AnimatedSwitcher(
                    duration: OngakuMotion.medium,
                    switchInCurve: OngakuMotion.curve,
                    switchOutCurve: OngakuMotion.curveIn,
                    transitionBuilder: (child, animation) => SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 1),
                        end: Offset.zero,
                      ).animate(animation),
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: active
                        ? _SizeReporter(
                            key: const ValueKey('bar'),
                            onSize: (size) {
                              if (size.height != _barHeight && mounted) {
                                setState(() => _barHeight = size.height);
                              }
                            },
                            child: _SelectionBar(
                              selection: _selection,
                              songs: widget.songs,
                              removal: widget.removal,
                              actions: _actions,
                              onAction: _perform,
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('none')),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<bool> _confirm(String question, String action) async {
    final strings = BibliothequeStrings.of(context);
    final result = await showOndeaDialog<bool>(
      context: context,
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        return AlertDialog(
          content: Text(question, style: const TextStyle(fontSize: 16)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  Future<void> _perform(_SelectionAction action) async {
    final songs = _selection.pick(widget.songs());
    if (songs.isEmpty) return;
    final strings = BibliothequeStrings.of(context);
    final actions = _actions;
    final n = songs.length;
    try {
      switch (action) {
        case _SelectionAction.playNext:
          _selection.clear();
          await actions.playNext(songs);
          if (mounted) actions.toast(context, strings.playingNext(n));
        case _SelectionAction.addToQueue:
          _selection.clear();
          await actions.addToQueue(songs);
          if (mounted) actions.toast(context, strings.queued(n));
        case _SelectionAction.addToPlaylist:
          _selection.clear();
          actions.addToPlaylist(context, songs);
        case _SelectionAction.download:
          final todo = songs
              .where((s) => !actions.isDownloaded(s) && !ondeaIsLocalSong(s))
              .toList();
          _selection.clear();
          if (todo.isEmpty) {
            actions.toast(context, strings.nothingToDownload);
            return;
          }
          actions.toast(context, strings.downloading(todo.length));
          final result = await ondeaDownloadSongs(actions, todo);
          if (!mounted) return;
          actions.toast(
            context,
            result.failed == 0
                ? strings.downloaded(result.done)
                : strings.downloadFailed(result.failed),
          );
        case _SelectionAction.removeDownload:
          final todo = songs.where(actions.isDownloaded).toList();
          if (todo.isEmpty) return;
          final ok = await _confirm(
            strings.removeDownloadsQuestion(todo.length),
            strings.delete,
          );
          if (!ok || !mounted) return;
          _selection.clear();
          var removed = 0;
          for (final song in todo) {
            if (await actions.removeDownload(song)) removed++;
          }
          if (mounted)
            actions.toast(context, strings.downloadsRemoved(removed));
        case _SelectionAction.editTags:
          // Breeze 2.5: « Modifier les infos » of the phone files picked.
          final files = songs.where(tagEditorAccepts).toList();
          _selection.clear();
          await openTagEditor(context, files);
        case _SelectionAction.remove:
          final removal = widget.removal;
          if (removal == null) return;
          final question = switch (removal.kind) {
            OndeaRemovalKind.playlist => strings.removeFromPlaylistQuestion(n),
            OndeaRemovalKind.liked => strings.removeFromLikedQuestion(n),
            OndeaRemovalKind.history => strings.removeFromHistoryQuestion(n),
          };
          // The button says what the chip said: « Retirer ».
          final ok = await _confirm(
            question,
            HarmonieStrings.of(context).remove,
          );
          if (!ok || !mounted) return;
          _selection.clear();
          await removal.onRemove(songs);
          if (mounted) actions.toast(context, strings.removed(n));
      }
    } catch (e, stackTrace) {
      logger.log('Breeze: selection action', error: e, stackTrace: stackTrace);
    }
  }
}

enum _SelectionAction {
  playNext,
  addToQueue,
  addToPlaylist,
  download,
  removeDownload,
  remove,
  editTags, // Breeze 2.5
}

/// The floating glass bar of the selection (Breeze 2.3): cross, count,
/// Select All, then the actions as compact chips with short labels. It
/// stands where the dock and the mini player are, which step aside while
/// songs are selected.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.selection,
    required this.songs,
    required this.removal,
    required this.actions,
    required this.onAction,
  });

  final OndeaSongSelection selection;
  final List<Map> Function() songs;
  final OndeaSelectionRemoval? removal;
  final OndeaSongActions actions;
  final ValueChanged<_SelectionAction> onAction;

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final long = HarmonieStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final all = songs();
    final picked = selection.pick(all);
    final count = picked.length;
    final everything = count >= all.length && all.isNotEmpty;
    final offline = actions.offline;
    final canDownload =
        !offline &&
        picked.any((s) => !ondeaIsLocalSong(s) && !actions.isDownloaded(s));
    final anyDownloaded = picked.any(actions.isDownloaded);

    final chips = <Widget>[
      OndeaActionChip(
        icon: Icons.playlist_play_rounded,
        label: strings.actPlayNext,
        height: 54,
        onTap: () => onAction(_SelectionAction.playNext),
      ),
      OndeaActionChip(
        icon: Icons.queue_music_rounded,
        label: strings.actAddToQueue,
        semanticLabel: long.addToQueue,
        height: 54,
        onTap: () => onAction(_SelectionAction.addToQueue),
      ),
      if (!offline)
        OndeaActionChip(
          icon: Icons.playlist_add_rounded,
          label: strings.actAddToPlaylist,
          semanticLabel: long.addToPlaylist,
          height: 54,
          onTap: () => onAction(_SelectionAction.addToPlaylist),
        ),
      if (canDownload)
        OndeaActionChip(
          icon: Icons.arrow_circle_down_rounded,
          label: strings.actDownload,
          height: 54,
          onTap: () => onAction(_SelectionAction.download),
        ),
      if (anyDownloaded)
        OndeaActionChip(
          icon: Icons.cloud_off_rounded,
          label: strings.actRemoveDownload,
          semanticLabel: long.removeDownloads,
          destructive: true,
          height: 54,
          onTap: () => onAction(_SelectionAction.removeDownload),
        ),
      // Breeze 2.5: « Modifier les infos » when phone files are picked.
      if (picked.any(tagEditorAccepts))
        OndeaActionChip(
          icon: Icons.edit_note_rounded,
          label: TagsStrings.of(context).actEdit,
          semanticLabel: TagsStrings.of(context).editInfo,
          height: 54,
          onTap: () => onAction(_SelectionAction.editTags),
        ),
      if (removal != null)
        OndeaActionChip(
          icon: Icons.remove_circle_outline_rounded,
          label: switch (removal!.kind) {
            OndeaRemovalKind.playlist => strings.actRemoveFromPlaylist,
            OndeaRemovalKind.liked => strings.actRemoveFromLiked,
            OndeaRemovalKind.history => strings.actRemoveFromHistory,
          },
          semanticLabel: switch (removal!.kind) {
            OndeaRemovalKind.playlist => long.removeFromPlaylist,
            OndeaRemovalKind.liked => long.removeFromLiked,
            OndeaRemovalKind.history => long.removeFromHistory,
          },
          destructive: true,
          height: 54,
          onTap: () => onAction(_SelectionAction.remove),
        ),
    ];

    final media = MediaQuery.of(context);
    return Padding(
      // The margins of the dock, above the system's bar.
      padding: EdgeInsets.fromLTRB(
        14 + media.padding.left,
        0,
        14 + media.padding.right,
        10 + media.padding.bottom,
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: OndeaGlassPanel(
            radius: 26,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: strings.exitSelection,
                        onPressed: selection.clear,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 22,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      // On a narrow screen or with large fonts both
                      // shrink a little rather than being cut.
                      Expanded(
                        flex: 2,
                        child: Semantics(
                          liveRegion: true,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              strings.selectedCount(count),
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        flex: 3,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _SelectAllPill(
                            label: everything
                                ? strings.deselectAll
                                : strings.selectAll,
                            onTap: everything
                                ? selection.clear
                                : () => selection.selectAll(all),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // Every action stays in sight: one row when they fit, two
                  // even rows on the cover screen; labels never cut.
                  OndeaChipGrid(
                    maxColumns: 6,
                    minChipWidth: 64,
                    gap: 6,
                    children: chips,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Tout sélectionner » as a small pill on the glass.
class _SelectAllPill extends StatelessWidget {
  const _SelectAllPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: Material(
        color: ondeaGlassFill(context),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            height: 34,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A song row that can be selected: long press starts the selection, then a
/// tap selects or deselects. Without an [OndeaSongSelectionScope] above, it
/// is just [child].
class OndeaSelectableSong extends StatelessWidget {
  const OndeaSelectableSong({
    super.key,
    required this.song,
    required this.child,
    this.borderRadius = BorderRadius.zero,
  });

  final Map song;
  final Widget child;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final selection = OndeaSongSelectionScope.maybeOf(context);
    if (selection == null) return child;
    final colorScheme = Theme.of(context).colorScheme;
    final active = selection.active;
    final selected = active && selection.contains(song);

    return Semantics(
      selected: active ? selected : null,
      onLongPressHint: active
          ? null
          : BibliothequeStrings.of(context).selectHint,
      child: GestureDetector(
        behavior: active
            ? HitTestBehavior.opaque
            : HitTestBehavior.deferToChild,
        onLongPress: active
            ? null
            : () {
                HapticFeedback.selectionClick();
                selection.start(song);
              },
        onTap: active ? () => selection.toggle(song) : null,
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          curve: OngakuMotion.curve,
          // Over the row (its own card colour would hide a tint behind).
          foregroundDecoration: BoxDecoration(
            color: selected
                ? colorScheme.primary.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: borderRadius,
          ),
          child: Row(
            children: [
              AnimatedSize(
                duration: OngakuMotion.quick,
                curve: OngakuMotion.curve,
                child: active
                    ? Padding(
                        padding: const EdgeInsets.only(left: 10, right: 2),
                        child: _Check(selected: selected),
                      )
                    : const SizedBox.shrink(),
              ),
              Expanded(
                child: IgnorePointer(ignoring: active, child: child),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: OngakuMotion.quick,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? colorScheme.primary : Colors.transparent,
        border: Border.all(
          color: selected
              ? colorScheme.primary
              : colorScheme.onSurface.withValues(alpha: 0.35),
          width: 2,
        ),
      ),
      child: selected
          ? Icon(Icons.check_rounded, size: 16, color: colorScheme.onPrimary)
          : null,
    );
  }
}

/// Reports its child's size after layout.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({super.key, required this.onSize, super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onSize);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) => renderObject.onSize = onSize;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onSize);

  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size != _last) {
      _last = size;
      final reported = size;
      WidgetsBinding.instance.addPostFrameCallback((_) => onSize(reported));
    }
  }
}

/// One-line hooks for upstream pages, chained after an existing widget so
/// the upstream code keeps its indentation: `Padding(...).ondeaSongSelection(
/// ...)`, `SongBar(...).ondeaSelectable(song)`.
extension OndeaSelectionHooks on Widget {
  Widget ondeaSongSelection({
    required List<Map> Function() songs,
    OndeaSelectionRemoval? removal,
    String? page,
  }) => OndeaSongSelectionScope(
    songs: songs,
    removal: removal,
    // Breeze 2.3: the swipe to the left of Musify's liked, downloaded and
    // history pages.
    listKind: OndeaSongListKind.ofUserSongsPage(page),
    child: this,
  );

  Widget ondeaSelectable(
    Map song, {
    BorderRadius borderRadius = BorderRadius.zero,
  }) =>
      OndeaSelectableSong(song: song, borderRadius: borderRadius, child: this);
}
