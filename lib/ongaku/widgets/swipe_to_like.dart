/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/harmonie/song_swipe.dart';
import 'package:musify/ongaku/harmonie/swipe_remove.dart';
import 'package:musify/ongaku/l10n/harmonie_strings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// What shows under a row being swiped: the theme colour and an icon.
class OngakuSwipeBackground extends StatelessWidget {
  const OngakuSwipeBackground({
    super.key,
    required this.icon,
    required this.alignment,
    this.borderRadius,
  });

  final IconData icon;
  final Alignment alignment;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: borderRadius,
      ),
      child: Icon(icon, color: colorScheme.onPrimary, size: 26),
    );
  }
}

/// Likes the song (or takes it out of the favourites) and says so.
Future<void> ongakuToggleLike(BuildContext context, Map song) async {
  final id = song['ytid']?.toString() ?? '';
  if (id.isEmpty) return;
  final liked = !isSongAlreadyLiked(id);
  unawaited(HapticFeedback.mediumImpact());
  final l10n = context.l10n!;
  showToast(
    context,
    liked ? l10n.addedToLikedSongs : l10n.removedFromLikedSongs,
    duration: const Duration(seconds: 1),
  );
  await updateSongLikeStatus(id, liked, songData: song);
}

/// Swipe a song to the right to add it to the favourite songs: the row
/// springs back in place, nothing leaves the list.
///
/// Breeze 2.3: and to the left to take it out, where that makes sense
/// ([OndeaSongSwipe], the same swipe as the queue's): out of the user's
/// playlist the row belongs to ([onRemove], the row's own removal, which
/// offers its undo), or out of the favourites, the downloads or the
/// history when the page says its rows are those ([OndeaSongListKind]),
/// with « Annuler ». Nowhere else: albums, YouTube playlists and search
/// results only have the swipe to the right.
class OngakuSwipeToLike extends StatelessWidget {
  const OngakuSwipeToLike({
    super.key,
    required this.song,
    required this.child,
    this.borderRadius,
    this.onRemove,
  });

  final Map song;
  final Widget child;
  final BorderRadius? borderRadius;

  /// Removes the song from the playlist it is shown in.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final id = song['ytid']?.toString() ?? '';
    if (id.isEmpty || song['isLive'] == true) return child;
    final strings = HarmonieStrings.of(context);
    final liked = isSongAlreadyLiked(id);
    final remove = onRemove;
    final kind = remove == null ? OndeaSongListKind.maybeOf(context) : null;
    return OndeaSongSwipe(
      identity: id,
      borderRadius: borderRadius,
      liked: () => isSongAlreadyLiked(id),
      likeLabel: liked ? strings.removeFromFavourites : strings.addToFavourites,
      onLike: () => ongakuToggleLike(context, song),
      removeLabel: remove != null
          ? strings.removeFromPlaylist
          : switch (kind) {
              OndeaListKind.liked => strings.removeFromFavourites,
              OndeaListKind.downloads => strings.removeDownload,
              OndeaListKind.history => strings.removeFromHistory,
              null => null,
            },
      removeIcon: kind == OndeaListKind.downloads
          ? Icons.cloud_off_rounded
          : Icons.remove_circle_outline_rounded,
      onRemove: remove != null
          ? () {
              remove();
              return true;
            }
          : kind != null
          ? () => ondeaSwipeRemove(context, song, kind)
          : null,
      child: child,
    );
  }
}
