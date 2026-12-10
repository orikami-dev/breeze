/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/bibliotheque/playlist_export_sheet.dart';
import 'package:musify/ongaku/home/home_widgets.dart';
import 'package:musify/ongaku/l10n/playlists_strings.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart'
    show saveSongMixPlaylist;
import 'package:musify/ongaku/playlists/library_pool.dart' show SongOrigin;
import 'package:musify/ongaku/playlists/playlists_store.dart';
import 'package:musify/ongaku/playlists/smart_editor_page.dart';
import 'package:musify/ongaku/playlists/smart_rules.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.3: a smart playlist, worked out from the library when it
/// opens and again when the library changes. Lecture, Aléatoire, its
/// songs; Modifier, Figer, Télécharger, Exporter, Supprimer.

/// Icon of smart playlists (their badge in the lists).
const smartPlaylistIcon = Icons.auto_mode_rounded;

/// The colours of a smart playlist (one of the mixes' pairs, always the
/// same for a playlist).
List<Color> smartPlaylistColors(String id) {
  var sum = 0;
  for (final unit in id.codeUnits) {
    sum = (sum + unit) % 997;
  }
  return mixColors(1 + sum % 4);
}

/// Opens the smart playlist [id] in the current navigator.
void openSmartPlaylist(BuildContext context, String id) {
  unawaited(
    Navigator.of(context).push(
      CupertinoPageRoute<void>(builder: (_) => OndeaSmartPlaylistPage(id: id)),
    ),
  );
}

/// A smart playlist's cover: four artworks of its songs (or one) over its
/// colours, and its badge.
class SmartPlaylistCover extends StatelessWidget {
  const SmartPlaylistCover({
    super.key,
    required this.songs,
    required this.colors,
    this.badgeSize = 24,
  });

  final List<Map> songs;
  final List<Color> colors;
  final double badgeSize;

  @override
  Widget build(BuildContext context) {
    final images = <String>[];
    for (final song in songs) {
      final image = song['image']?.toString() ?? '';
      if (image.startsWith('https://') && !images.contains(image)) {
        images.add(image);
      }
      if (images.length == 4) break;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
        ),
        if (images.length == 4)
          Column(
            children: [
              for (var row = 0; row < 2; row++)
                Expanded(
                  child: Row(
                    children: [
                      for (var col = 0; col < 2; col++)
                        Expanded(
                          child: OngakuCoverImage(images[row * 2 + col]),
                        ),
                    ],
                  ),
                ),
            ],
          )
        else if (images.isNotEmpty)
          OngakuCoverImage(images.first),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                colors.first.withValues(alpha: images.isEmpty ? 0 : 0.7),
                colors.first.withValues(alpha: 0),
              ],
              stops: const [0, 0.45],
            ),
          ),
        ),
        Positioned(
          right: badgeSize * 0.35,
          top: badgeSize * 0.3,
          child: Icon(
            smartPlaylistIcon,
            size: badgeSize,
            color: Colors.white.withValues(alpha: 0.95),
            shadows: const [Shadow(color: Color(0x55000000), blurRadius: 10)],
          ),
        ),
      ],
    );
  }
}

/// The cover of the smart playlist [id] as it is now.
class SmartPlaylistArtwork extends StatelessWidget {
  const SmartPlaylistArtwork({super.key, required this.id, this.badgeSize});

  final String id;
  final double? badgeSize;

  @override
  Widget build(BuildContext context) {
    final playlist = smartPlaylistById(id);
    final songs = playlist == null
        ? const <Map>[]
        : [for (final s in smartPlaylistSongs(playlist).take(12)) s.song];
    return LayoutBuilder(
      builder: (context, constraints) => SmartPlaylistCover(
        songs: songs,
        colors: smartPlaylistColors(id),
        badgeSize: badgeSize ?? (constraints.maxWidth * 0.22).clamp(12, 30),
      ),
    );
  }
}

class OndeaSmartPlaylistPage extends StatelessWidget {
  const OndeaSmartPlaylistPage({super.key, required this.id});

  /// Without `smart:`.
  final String id;

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        smartPlaylists,
        libraryPoolVersion,
        offlineMode,
      ]),
      builder: (context, _) {
        final playlist = smartPlaylistById(id);
        if (playlist == null) {
          return Scaffold(body: Center(child: Text(strings.emptySmart)));
        }
        final offline = offlineMode.value;
        final songs = librarySongMaps(
          smartPlaylistSongs(playlist).where(
            // Offline: only what plays without a connection.
            (s) => !offline || s.downloaded || s.origin == SongOrigin.phone,
          ),
        );
        final colors = smartPlaylistColors(playlist.id);
        return OndeaSongListPage(
          key: ValueKey('breeze-smart-page-${playlist.id}'),
          title: playlist.name,
          subtitle:
              '${strings.smartPlaylist} · ${strings.songCount(songs.length)}',
          songs: songs,
          colors: colors,
          cover: SmartPlaylistCover(
            songs: songs,
            colors: colors,
            badgeSize: 34,
          ),
          actions: _SmartActions(playlist: playlist, songs: songs),
          footer: songs.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                  child: Column(
                    children: [
                      Text(
                        strings.emptySmart,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        strings.emptySmartBody,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface
                              .withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                )
              : null,
        );
      },
    );
  }
}

/// Modifier, Figer, Télécharger, Exporter, Supprimer.
class _SmartActions extends StatelessWidget {
  const _SmartActions({required this.playlist, required this.songs});

  final SmartPlaylist playlist;
  final List<Map<String, dynamic>> songs;

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        SmallPill(
          key: const ValueKey('breeze-smart-edit'),
          icon: Icons.tune_rounded,
          label: strings.edit,
          onTap: () => editSmartPlaylist(context, playlist),
        ),
        SmallPill(
          key: const ValueKey('breeze-smart-freeze'),
          icon: Icons.ac_unit_rounded,
          label: strings.freeze,
          onTap: () => freezeSmartPlaylist(context, playlist),
        ),
        if (songs.isNotEmpty)
          SmallPill(
            key: const ValueKey('breeze-smart-download'),
            icon: Icons.arrow_circle_down_rounded,
            label: strings.download,
            onTap: () => downloadSmartPlaylist(context, playlist),
          ),
        if (songs.isNotEmpty)
          SmallPill(
            key: const ValueKey('breeze-smart-export'),
            icon: Icons.ios_share_rounded,
            label: strings.export,
            onTap: () => showOndeaExportSheet(
              context,
              title: playlist.name,
              songs: songs,
            ),
          ),
        SmallPill(
          key: const ValueKey('breeze-smart-delete'),
          icon: Icons.delete_outline_rounded,
          label: strings.delete,
          destructive: true,
          onTap: () async {
            final deleted = await confirmDeleteSmartPlaylist(context, playlist);
            if (deleted && context.mounted) Navigator.of(context).maybePop();
          },
        ),
      ],
    );
  }
}

/// A small grey pill with an icon and a label.
class SmallPill extends StatelessWidget {
  const SmallPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = destructive ? colorScheme.error : colorScheme.primary;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: OngakuPressable(
        onTap: onTap ?? () {},
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: colorScheme.onSurface.withValues(alpha: 0.07),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: destructive ? color : colorScheme.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the editor on [playlist].
Future<void> editSmartPlaylist(BuildContext context, SmartPlaylist playlist) =>
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => OndeaSmartEditorPage(initial: playlist),
      ),
    );

/// « Playlist intelligente »: the editor, then the new playlist.
Future<void> createSmartPlaylist(BuildContext context) async {
  final saved = await Navigator.of(context).push(
    CupertinoPageRoute<SmartPlaylist>(
      fullscreenDialog: true,
      builder: (_) => const OndeaSmartEditorPage(),
    ),
  );
  if (saved != null && context.mounted) openSmartPlaylist(context, saved.id);
}

/// « Figer »: a regular playlist with the songs of [playlist] now.
Future<void> freezeSmartPlaylist(
  BuildContext context,
  SmartPlaylist playlist,
) async {
  final strings = PlaylistsStrings.of(context);
  final songs = librarySongMaps(smartPlaylistSongs(playlist));
  var name = strings.frozenName(playlist.name);
  if (name.length > 60) name = name.substring(0, 60).trim();
  String? id;
  try {
    id = saveSongMixPlaylist(context, name, songs);
  } catch (e) {
    logger.log('Breeze smart: freeze failed', error: e);
  }
  if (!context.mounted) return;
  if (id == null) {
    showToast(context, strings.saveFailed);
    return;
  }
  final playlistId = id;
  HapticFeedback.lightImpact().ignore();
  showToastWithButton(context, strings.frozen, strings.view, () {
    if (!context.mounted) return;
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => PlaylistPage(playlistId: playlistId),
      ),
    );
  }, icon: Icons.playlist_add_check_rounded);
}

/// Downloads the songs of [playlist] now (Musify's playlist download).
Future<void> downloadSmartPlaylist(
  BuildContext context,
  SmartPlaylist playlist,
) => offlinePlaylistService.downloadPlaylist(context, {
  'ytid': smartPlaylistKey(playlist.id),
  'title': playlist.name,
  'source': smartPlaylistSource,
  'list': librarySongMaps(smartPlaylistSongs(playlist)),
});

/// Asks, then deletes [playlist] (its songs stay). True when deleted.
Future<bool> confirmDeleteSmartPlaylist(
  BuildContext context,
  SmartPlaylist playlist,
) async {
  final strings = PlaylistsStrings.of(context);
  final ok = await showOndeaDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(strings.deleteSmart),
        content: Text(strings.deleteSmartBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            key: const ValueKey('breeze-smart-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.delete),
          ),
        ],
      );
    },
  );
  if (ok != true) return false;
  deleteSmartPlaylist(playlist.id);
  final key = smartPlaylistKey(playlist.id);
  if (offlinePlaylistService.isPlaylistDownloaded(key)) {
    unawaited(offlinePlaylistService.removeOfflinePlaylist(key));
  }
  return true;
}
