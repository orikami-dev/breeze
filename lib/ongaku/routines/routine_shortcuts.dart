/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: the app shortcuts of the playlists heard most lately (a long
/// press on the app icon, Samsung « Modes et routines », Google Assistant
/// routines). The four fixed ones (Favoris, Mix du jour, Hors ligne,
/// Reprendre) are in android/app/src/main/res/xml/shortcuts.xml.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/routines/routine_links.dart';
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userRecentlyPlayed;
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists, userLikedPlaylists;

/// At most this many playlist shortcuts (with the four fixed ones, what
/// launchers show).
const breezeMaxPlaylistShortcuts = 4;

/// Longest shortcut label (Android advises 10 to 25 characters).
const breezeShortcutLabelMax = 25;

/// One dynamic shortcut.
@immutable
class BreezeShortcutSpec {
  const BreezeShortcutSpec({
    required this.id,
    required this.label,
    required this.uri,
  });

  /// Stable for a playlist, so a shortcut pinned on the home screen keeps
  /// working: `breeze_pl_` and a hash of the playlist's id.
  final String id;
  final String label;
  final String uri;

  Map<String, String> toMap() => {'id': id, 'label': label, 'uri': uri};

  @override
  bool operator ==(Object other) =>
      other is BreezeShortcutSpec &&
      other.id == id &&
      other.label == label &&
      other.uri == uri;

  @override
  int get hashCode => Object.hash(id, label, uri);
}

/// The playlists to offer, most heard first: the « Reprendre » ranking of
/// the home page (how many of the last songs played are in each), without
/// the favourites, which have their own fixed shortcut.
List<BreezeShortcutSpec> breezePlaylistShortcuts({
  required List recent,
  required List customPlaylists,
  required List likedPlaylists,
  int max = breezeMaxPlaylistShortcuts,
}) {
  final ranked = buildResumeShortcuts(
    liked: const [],
    recent: recent,
    topSongs: const [],
    customPlaylists: customPlaylists,
    likedPlaylists: likedPlaylists,
    localCount: 0,
    limit: 50,
  );
  final specs = <BreezeShortcutSpec>[];
  for (final shortcut in ranked) {
    if (shortcut.kind != ResumeKind.playlist) continue;
    final id = shortcut.id.trim();
    final title = shortcut.title.trim();
    if (id.isEmpty || title.isEmpty) continue;
    if (id.length > breezeLinkMaxRef) continue;
    specs.add(
      BreezeShortcutSpec(
        id: 'breeze_pl_${sha1.convert(utf8.encode(id)).toString().substring(0, 16)}',
        label: title.length > breezeShortcutLabelMax
            ? '${title.substring(0, breezeShortcutLabelMax - 1).trimRight()}…'
            : title,
        uri: BreezePlaylistLink(id).uri,
      ),
    );
    if (specs.length >= max) break;
  }
  return specs;
}

/// Talks to `BreezeRoutines.kt`; replaced in tests.
@visibleForTesting
MethodChannel breezeRoutinesChannel = const MethodChannel('breeze/routines');

List<BreezeShortcutSpec>? _published;
Timer? _debounce;
bool _shortcutsStarted = false;

/// Publishes the playlist shortcuts a little after the start, then again
/// when the playlists or the songs heard change, at most once every 30
/// seconds, and only when the list itself changed.
void breezeStartRoutineShortcuts() {
  if (_shortcutsStarted || !Platform.isAndroid) return;
  _shortcutsStarted = true;
  void schedule([Duration wait = const Duration(seconds: 30)]) {
    if (_debounce?.isActive ?? false) return;
    _debounce = Timer(wait, () => unawaited(breezePublishRoutineShortcuts()));
  }

  for (final source in [
    userRecentlyPlayed,
    userCustomPlaylists,
    userLikedPlaylists,
    userLikedSongsList,
  ]) {
    source.addListener(schedule);
  }
  schedule(const Duration(seconds: 8));
}

/// Sends the shortcuts when they changed since the last time.
Future<void> breezePublishRoutineShortcuts() async {
  final specs = breezePlaylistShortcuts(
    recent: userRecentlyPlayed.value,
    customPlaylists: userCustomPlaylists.value,
    likedPlaylists: userLikedPlaylists.value,
  );
  if (_published != null && listEquals(_published, specs)) return;
  try {
    await breezeRoutinesChannel.invokeMethod<void>('setPlaylistShortcuts', [
      for (final spec in specs) spec.toMap(),
    ]);
    _published = specs;
  } catch (error) {
    logger.log('Playlist shortcuts not published', error: error);
  }
}

@visibleForTesting
void breezeResetRoutineShortcuts() {
  _published = null;
  _debounce?.cancel();
  _debounce = null;
}
