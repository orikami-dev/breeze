/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 (tv10): the action list of a card on a TV (a long press on
/// OK, or the remote's menu key): a glass panel in the middle of the screen
/// with large rows, the first one under the remote; Back closes it.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/harmonie/song_menu.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart' show isSongAlreadyLiked;
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// One row of the action list.
class BreezeTvAction {
  const BreezeTvAction({
    required this.icon,
    required this.label,
    required this.run,
    this.id,
  });

  final IconData icon;
  final String label;

  /// Runs after the list closed, with the page's context.
  final FutureOr<void> Function() run;

  /// For tests: `breeze-tv-action-<id>`.
  final String? id;
}

/// Opens the action list of [title] (its [artwork] and [subtitle] at the
/// top). The chosen action runs once the list has closed.
Future<void> showBreezeTvActions(
  BuildContext context, {
  required String title,
  String? subtitle,
  Widget? artwork,
  required List<BreezeTvAction> actions,
}) async {
  if (actions.isEmpty) return;
  final chosen = await showOndeaGlassSheet<BreezeTvAction>(
    context,
    width: 460,
    handle: false,
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
    builder: (sheet) => _ActionList(
      title: title,
      subtitle: subtitle,
      artwork: artwork,
      actions: actions,
    ),
  );
  if (chosen == null) return;
  try {
    await chosen.run();
  } catch (e) {
    logger.log('Breeze TV: action failed', error: e);
  }
}

class _ActionList extends StatelessWidget {
  const _ActionList({
    required this.title,
    required this.subtitle,
    required this.artwork,
    required this.actions,
  });

  final String title;
  final String? subtitle;
  final Widget? artwork;
  final List<BreezeTvAction> actions;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final subtitle = this.subtitle;
    return FocusTraversalGroup(
      child: Column(
        key: const ValueKey('breeze-tv-actions'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (artwork != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(dimension: 64, child: artwork),
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          color: colorScheme.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          for (final (index, action) in actions.indexed) ...[
            if (index > 0) const SizedBox(height: 10),
            BreezeTvButton(
              key: ValueKey('breeze-tv-action-${action.id ?? index}'),
              icon: action.icon,
              label: action.label,
              expand: true,
              autofocus: index == 0,
              onTap: () => Navigator.of(context).pop(action),
            ),
          ],
        ],
      ),
    );
  }
}

/// The cover of a song map, for cards and lists.
Widget breezeTvSongArt(Map song) => OngakuCoverImage(
  (song['highResImage'] ?? song['image'] ?? song['lowResImage'])?.toString(),
);

/// The actions of a song: Lire (with the rest of [list] after it), Lire
/// ensuite, Ajouter à la file, the favourites, Aller à l'artiste.
List<BreezeTvAction> breezeTvSongActions(
  BuildContext context,
  Map song, {
  List<Map>? list,
  int index = 0,
  String? listTitle,
}) {
  final strings = TvStrings.of(context);
  final id = song['ytid']?.toString() ?? '';
  final liked = id.isNotEmpty && _safe(() => isSongAlreadyLiked(id));
  final artist = song['artist']?.toString().trim() ?? '';
  return [
    BreezeTvAction(
      id: 'play',
      icon: Icons.play_arrow_rounded,
      label: strings.play,
      run: () => breezeTvPlaySong(song, list: list, index: index),
    ),
    BreezeTvAction(
      id: 'playNext',
      icon: Icons.playlist_play_rounded,
      label: strings.playNext,
      run: () => ondeaRunSongAction(context, OndeaSongAction.playNext, song),
    ),
    BreezeTvAction(
      id: 'queue',
      icon: Icons.queue_music_rounded,
      label: strings.addToQueue,
      run: () => ondeaRunSongAction(context, OndeaSongAction.addToQueue, song),
    ),
    if (id.isNotEmpty)
      BreezeTvAction(
        id: 'like',
        icon: liked ? Icons.star_rounded : Icons.star_border_rounded,
        label: liked ? strings.removeFavorite : strings.addFavorite,
        run: () => ondeaRunSongAction(context, OndeaSongAction.like, song),
      ),
    if (artist.isNotEmpty && !offlineMode.value)
      BreezeTvAction(
        id: 'artist',
        icon: Icons.person_rounded,
        label: strings.goToArtist,
        run: () =>
            ondeaRunSongAction(context, OndeaSongAction.goToArtist, song),
      ),
  ];
}

/// The actions of a playlist, album or mix: Ouvrir, and Lire / Aléatoire
/// when its [songs] are known.
List<BreezeTvAction> breezeTvCollectionActions(
  BuildContext context, {
  required VoidCallback open,
  List<Map>? songs,
}) {
  final strings = TvStrings.of(context);
  final playable = songs != null && songs.isNotEmpty;
  return [
    if (playable)
      BreezeTvAction(
        id: 'play',
        icon: Icons.play_arrow_rounded,
        label: strings.play,
        run: () => ondeaPlaySongs(context, songs),
      ),
    BreezeTvAction(
      id: 'open',
      icon: Icons.open_in_full_rounded,
      label: strings.open,
      run: open,
    ),
    if (playable)
      BreezeTvAction(
        id: 'shuffle',
        icon: Icons.shuffle_rounded,
        label: strings.shuffle,
        run: () => ondeaPlaySongs(context, songs, shuffle: true),
      ),
  ];
}

/// Plays [song], with the rest of [list] after it when given.
Future<void> breezeTvPlaySong(Map song, {List<Map>? list, int index = 0}) {
  if (list == null || list.isEmpty) {
    return audioHandler.addPlaylistToQueue([song], replace: true);
  }
  return audioHandler.playPlaylistSong(
    playlist: {'title': song['title'], 'list': list},
    songIndex: index.clamp(0, list.length - 1),
  );
}

bool _safe(bool Function() test) {
  try {
    return test();
  } catch (_) {
    return false;
  }
}
