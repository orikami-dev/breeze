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

import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/l10n/harmonie_strings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.3 « harmonie »: what the swipe to the left takes a song out of,
/// with a real « Annuler »: the song comes back at the place it had.

/// The lists a song can be swiped out of (a user's playlist and the queue
/// have their own removal, given by their page).
enum OndeaListKind { liked, downloads, history }

/// Says which list the song rows under it belong to, so their swipe to the
/// left knows what to remove them from (set by the page's selection scope).
class OndeaSongListKind extends InheritedWidget {
  const OndeaSongListKind({
    super.key,
    required this.kind,
    required super.child,
  });

  final OndeaListKind? kind;

  static OndeaListKind? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OndeaSongListKind>()?.kind;

  /// The kind of Musify's liked, downloaded and history pages.
  static OndeaListKind? ofUserSongsPage(String? page) => switch (page) {
    'liked' => OndeaListKind.liked,
    'offline' => OndeaListKind.downloads,
    'recents' => OndeaListKind.history,
    _ => null,
  };

  @override
  bool updateShouldNotify(OndeaSongListKind oldWidget) =>
      kind != oldWidget.kind;
}

/// Puts back what was removed.
typedef OndeaUndo = void Function();

String _id(Map song) => song['ytid']?.toString() ?? '';

int _indexOf(List list, String id) =>
    list.indexWhere((s) => s is Map && s['ytid']?.toString() == id);

/// Takes [song] out of the favourites. The undo puts the same entry back
/// at its place. Null when it was not a favourite.
OndeaUndo? ondeaUnlikeWithUndo(Map song) {
  final id = _id(song);
  final before = userLikedSongsList.value;
  final index = _indexOf(before, id);
  if (id.isEmpty || index < 0) return null;
  final entry = before[index];
  unawaited(updateSongLikeStatus(id, false));
  return () {
    final now = List<dynamic>.from(userLikedSongsList.value);
    if (_indexOf(now, id) >= 0) return;
    now.insert(index.clamp(0, now.length), entry);
    userLikedSongsList.value = now;
    unawaited(addOrUpdateData<List>('user', 'likedSongs', now));
  };
}

/// Takes [song] out of the history. The undo puts it back at its place.
OndeaUndo? ondeaRemoveFromHistoryWithUndo(Map song) {
  final id = _id(song);
  final before = userRecentlyPlayed.value;
  final index = _indexOf(before, id);
  if (id.isEmpty || index < 0) return null;
  final entry = before[index];
  unawaited(removeFromRecentlyPlayed(song['ytid']));
  return () {
    final now = List<dynamic>.from(userRecentlyPlayed.value);
    if (_indexOf(now, id) >= 0) return;
    now.insert(index.clamp(0, now.length), entry);
    userRecentlyPlayed.value = now;
    unawaited(addOrUpdateData<List>('user', 'recentlyPlayedSongs', now));
  };
}

/// How long a download swiped away can still be brought back: its file is
/// only deleted after that.
const ondeaDownloadUndoWindow = Duration(seconds: 5);

final _pendingDownloads = <String, Timer>{};
AppLifecycleListener? _lifecycle;

/// Takes the download of [song] off the list at once and deletes its file
/// after [window], unless the undo is called before: the song is then back
/// at its place, its file untouched. Null when it is not downloaded.
///
/// Until then nothing is written: if the app closes meanwhile, the download
/// is simply still there.
OndeaUndo? ondeaRemoveDownloadWithUndo(
  Map song, {
  Duration window = ondeaDownloadUndoWindow,
  Future<bool> Function(String id)? delete,
}) {
  final id = _id(song);
  final before = userOfflineSongs.value;
  final index = _indexOf(before, id);
  if (id.isEmpty || index < 0) return null;
  final entry = before[index];
  userOfflineSongs.value = List<dynamic>.from(before)..removeAt(index);

  void commit() {
    _pendingDownloads.remove(id);
    // Downloaded again meanwhile: keep it.
    if (_indexOf(userOfflineSongs.value, id) >= 0) return;
    unawaited(
      (delete ?? OfflinePlaylistService().removeSongFromOfflineAndResync)(id)
          .catchError((Object e) {
            logger.log('Breeze: delete swiped download', error: e);
            return false;
          }),
    );
  }

  _pendingDownloads[id]?.cancel();
  _pendingDownloads[id] = Timer(window, commit);
  // Breeze 3.0.3: the app leaving the screen ends the wait, so a file swiped
  // away is never left on the phone when the app is closed at once.
  _lifecycle ??= AppLifecycleListener(
    onStateChange: (state) {
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        ondeaFlushSwipedDownloads();
      }
    },
  );
  return () {
    _pendingDownloads.remove(id)?.cancel();
    final now = List<dynamic>.from(userOfflineSongs.value);
    if (_indexOf(now, id) >= 0) return;
    now.insert(index.clamp(0, now.length), entry);
    userOfflineSongs.value = now;
  };
}

/// Deletes now the downloads swiped away and still waiting (tests, and
/// before the app closes its storage).
void ondeaFlushSwipedDownloads() {
  for (final id in _pendingDownloads.keys.toList()) {
    _pendingDownloads.remove(id)?.cancel();
    if (_indexOf(userOfflineSongs.value, id) < 0) {
      unawaited(
        OfflinePlaylistService()
            .removeSongFromOfflineAndResync(id)
            .catchError((Object _) => false),
      );
    }
  }
}

/// Takes [song] out of the list of [kind] and shows « Retiré » with
/// « Annuler ». True when the song left the list.
bool ondeaSwipeRemove(BuildContext context, Map song, OndeaListKind kind) {
  final undo = switch (kind) {
    OndeaListKind.liked => ondeaUnlikeWithUndo(song),
    OndeaListKind.downloads => ondeaRemoveDownloadWithUndo(song),
    OndeaListKind.history => ondeaRemoveFromHistoryWithUndo(song),
  };
  if (undo == null) return false;
  ondeaRemovedToast(context, undo);
  return true;
}

/// « Retiré », with « Annuler ».
void ondeaRemovedToast(BuildContext context, OndeaUndo undo) {
  final strings = HarmonieStrings.of(context);
  showToastWithButton(
    context,
    strings.removed,
    strings.undo,
    undo,
    duration: const Duration(seconds: 4),
    icon: Icons.remove_circle_outline_rounded,
  );
}
