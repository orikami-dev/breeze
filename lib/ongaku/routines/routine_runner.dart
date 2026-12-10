/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: what a `breeze://` link or an assistant's « play from
/// search » does once the app has it (a launch action left by
/// `BreezeLinks.kt`, like the « Raccourcis » widget's chips).
library;

import 'dart:async';

import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/android/widget_shortcuts.dart';
import 'package:musify/ongaku/routines/routine_links.dart';
import 'package:musify/services/playlists_manager.dart'
    show getLikedPlaylistItems, getSongsFromPlaylist, getUserCustomPlaylists;

export 'package:musify/ongaku/routines/routine_shortcuts.dart'
    show breezeStartRoutineShortcuts;

/// The player actions a link may ask for; replaced in tests.
class BreezeLinkActions {
  const BreezeLinkActions({
    required this.shortcut,
    required this.playPlaylist,
    required this.control,
    required this.sleep,
    required this.search,
  });

  /// « Favoris », « Mix du jour », « Radio hors ligne »: the widget's chips.
  final Future<void> Function(BreezeWidgetShortcut shortcut) shortcut;

  /// Plays the playlist a link names (by name or id); false when none.
  final Future<bool> Function(String ref) playPlaylist;
  final Future<void> Function(BreezeControl command) control;
  final Future<void> Function(Duration duration) sleep;
  final Future<void> Function(String query, Map<String, dynamic> extras) search;
}

BreezeLinkActions breezeLinkActions = BreezeLinkActions(
  shortcut: (shortcut) => breezeRunWidgetShortcut(shortcut.action),
  playPlaylist: _playPlaylist,
  control: _control,
  sleep: (duration) => audioHandler.setSleepTimer(duration),
  search: (query, extras) => audioHandler.playFromSearch(query, extras),
);

/// Runs [action] when it is a link or a search left for the app; false
/// when it is something else (the tile's "play", a widget chip).
Future<bool> breezeRunLaunchLink(String action) async {
  if (action.startsWith(breezeSearchActionPrefix)) {
    final request = parseBreezeSearch(
      action.substring(breezeSearchActionPrefix.length),
    );
    if (request != null) {
      await _guard(
        () => breezeLinkActions.search(request.query, request.extras),
      );
    }
    return true;
  }
  if (!action.startsWith(breezeLinkActionPrefix)) return false;
  final link = parseBreezeLink(action.substring(breezeLinkActionPrefix.length));
  if (link != null) await _guard(() => breezeRunLink(link));
  return true;
}

/// Does what [link] asks.
Future<void> breezeRunLink(BreezeLink link) async {
  final actions = breezeLinkActions;
  switch (link) {
    case BreezePlayLink(:final target):
      await actions.shortcut(switch (target) {
        BreezePlayTarget.favorites => BreezeWidgetShortcut.favorites,
        BreezePlayTarget.mix => BreezeWidgetShortcut.dailyMix,
        BreezePlayTarget.offline => BreezeWidgetShortcut.offlineRadio,
      });
    case BreezePlaylistLink(:final ref):
      await actions.playPlaylist(ref);
    case BreezeControlLink(:final command):
      await actions.control(command);
    case BreezeSleepLink(:final minutes):
      await actions.sleep(Duration(minutes: minutes));
  }
}

Future<void> _guard(Future<void> Function() run) async {
  try {
    await run();
  } catch (error) {
    logger.log('Breeze link failed', error: error);
  }
}

Future<void> _control(BreezeControl command) => switch (command) {
  BreezeControl.play => audioHandler.play(),
  BreezeControl.pause => audioHandler.pause(),
  BreezeControl.next => audioHandler.skipToNext(),
  BreezeControl.previous => audioHandler.skipToPrevious(),
};

Future<bool> _playPlaylist(String ref) async {
  final playlist = breezeFindPlaylist([
    ...getUserCustomPlaylists(),
    ...getLikedPlaylistItems(),
  ], ref);
  if (playlist == null) return false;
  var songs = playlist['list'] is List ? playlist['list'] as List : const [];
  if (songs.isEmpty && playlist['ytid'] != null) {
    songs = await getSongsFromPlaylist(playlist['ytid']);
  }
  final playable = [
    for (final song in songs)
      if (song is Map && (song['ytid']?.toString() ?? '').isNotEmpty)
        Map.of(song),
  ];
  if (playable.isEmpty) return false;
  await audioHandler.addPlaylistToQueue(
    playable,
    replace: true,
    startIndex: 0,
  );
  return true;
}
