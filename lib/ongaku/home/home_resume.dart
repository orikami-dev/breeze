/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/playlists_manager.dart' show isArtistPlaylist;
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/song_artwork.dart';

enum ResumeKind { liked, playlist, song, localFiles }

/// One "Reprendre" shortcut.
class ResumeShortcut {
  const ResumeShortcut(this.kind, this.id, this.title, {this.data});

  final ResumeKind kind;
  final String id;
  final String title;

  /// The playlist or song map behind it.
  final Map? data;
}

/// The eight "Reprendre" shortcuts: favourite songs, then the playlists and
/// albums heard most lately alternating with the songs heard most (this
/// month's top first, then the last played), and local files.
///
/// A playlist ranks by how many of the last songs played are in it, then by
/// how recently it was added.
List<ResumeShortcut> buildResumeShortcuts({
  required List liked,
  required List recent,
  required List topSongs,
  required List customPlaylists,
  required List likedPlaylists,
  required int localCount,
  int limit = 8,
}) {
  final recentIds = <String>[
    for (final song in recent.take(40))
      if (song is Map) song['ytid']?.toString() ?? '',
  ];
  final rank = <String, int>{
    for (final (i, id) in recentIds.indexed) id: recentIds.length - i,
  };

  // Newest last in both lists: walk them backwards.
  final playlists = <(double, Map)>[];
  final seenPlaylists = <String>{};
  var order = 0;
  for (final raw in [...customPlaylists.reversed, ...likedPlaylists.reversed]) {
    if (raw is! Map || isArtistPlaylist(raw)) continue;
    final id = raw['ytid']?.toString() ?? '';
    if (id.isEmpty || !seenPlaylists.add(id)) continue;
    final list = raw['list'];
    var score = 0.0;
    if (list is List) {
      for (final song in list) {
        if (song is Map) score += rank[song['ytid']?.toString()] ?? 0;
      }
    }
    // Recency of the playlist itself breaks ties.
    score += 1 / (2 + order++);
    playlists.add((score, raw));
  }
  playlists.sort((a, b) => b.$1.compareTo(a.$1));

  // Statistics keep a short copy of a song: the full one from the history
  // is used when there is one (local artwork, audio path).
  final full = <String, Map>{
    for (final song in recent.reversed)
      if (song is Map) song['ytid']?.toString() ?? '': song,
  };
  final songs = <Map>[];
  final seenSongs = <String>{};
  for (final raw in [...topSongs, ...recent]) {
    if (raw is! Map) continue;
    final id = raw['ytid']?.toString() ?? '';
    if (id.isEmpty || !seenSongs.add(id)) continue;
    songs.add(full[id] ?? raw);
  }

  final result = <ResumeShortcut>[];
  void add(ResumeShortcut shortcut) {
    if (result.length < limit) result.add(shortcut);
  }

  if (liked.isNotEmpty)
    add(const ResumeShortcut(ResumeKind.liked, 'liked', ''));
  var p = 0;
  var s = 0;
  var localAdded = localCount == 0;
  while (result.length < limit && (p < playlists.length || s < songs.length)) {
    if (p < playlists.length) {
      final playlist = playlists[p++].$2;
      add(
        ResumeShortcut(
          ResumeKind.playlist,
          playlist['ytid'].toString(),
          playlist['title']?.toString() ?? '',
          data: playlist,
        ),
      );
    }
    if (s < songs.length) {
      final song = songs[s++];
      add(
        ResumeShortcut(
          ResumeKind.song,
          song['ytid'].toString(),
          song['title']?.toString() ?? '',
          data: song,
        ),
      );
    }
    if (!localAdded && result.length >= 3) {
      add(const ResumeShortcut(ResumeKind.localFiles, 'local', ''));
      localAdded = true;
    }
  }
  if (!localAdded)
    add(const ResumeShortcut(ResumeKind.localFiles, 'local', ''));
  return result;
}

/// The shortcuts in a grid: two columns on phones, three or four on wide
/// screens, each a cover and a title in a rounded tile.
class ResumeGrid extends StatelessWidget {
  const ResumeGrid({super.key, required this.shortcuts});

  final List<ResumeShortcut> shortcuts;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.7);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - margin * 2;
        final columns = width < 520 ? 2 : (width < 760 ? 3 : 4);
        // Full rows only: 8 on two or four columns, 6 on three.
        final count = shortcuts.length >= columns
            ? shortcuts.length - shortcuts.length % columns
            : shortcuts.length;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: count,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: 58 * textScale,
            ),
            itemBuilder: (context, index) =>
                _ResumeTile(shortcut: shortcuts[index], siblings: shortcuts),
          ),
        );
      },
    );
  }
}

class _ResumeTile extends StatelessWidget {
  const _ResumeTile({required this.shortcut, required this.siblings});

  final ResumeShortcut shortcut;
  final List<ResumeShortcut> siblings;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = NavigationStrings.of(context);
    final title = switch (shortcut.kind) {
      ResumeKind.liked => strings.likedSongs,
      ResumeKind.localFiles => strings.localFiles,
      _ => shortcut.title,
    };
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: OngakuPressable(
        onTap: () => _open(context),
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: colorScheme.onSurface.withValues(alpha: 0.065),
            child: Row(
              children: [
                AspectRatio(aspectRatio: 1, child: _artwork(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: colorScheme.onSurface,
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _artwork(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    switch (shortcut.kind) {
      case ResumeKind.liked:
        return _IconCover(
          icon: Icons.star_rounded,
          colors: [
            colorScheme.primary,
            colorScheme.primary.withValues(alpha: 0.6),
          ],
        );
      case ResumeKind.localFiles:
        return const _IconCover(
          icon: Icons.folder_rounded,
          colors: [Color(0xFF5AC8FA), Color(0xFF007AFF)],
        );
      case ResumeKind.playlist:
        return OngakuCoverImage(shortcut.data?['image']?.toString());
      case ResumeKind.song:
        return LayoutBuilder(
          builder: (context, c) => SongArtworkWidget(
            metadata: mapToMediaItem(shortcut.data!),
            size: c.maxHeight,
            borderRadius: 0,
          ),
        );
    }
  }

  void _open(BuildContext context) {
    switch (shortcut.kind) {
      case ResumeKind.liked:
        context.push('/home/liked');
      case ResumeKind.localFiles:
        context.go('/library/localFiles');
      case ResumeKind.playlist:
        context.push('/home/playlist/${Uri.encodeComponent(shortcut.id)}');
      case ResumeKind.song:
        final songs = [
          for (final s in siblings)
            if (s.kind == ResumeKind.song && s.data != null) s.data!,
        ];
        final index = songs.indexWhere((s) => s['ytid'] == shortcut.id);
        audioHandler.playPlaylistSong(
          playlist: {
            'title': NavigationStrings.of(context).resume,
            'list': songs,
          },
          songIndex: index < 0 ? 0 : index,
        );
    }
  }
}

class _IconCover extends StatelessWidget {
  const _IconCover({required this.icon, required this.colors});

  final IconData icon;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Center(child: Icon(icon, color: Colors.white, size: 28)),
    );
  }
}
