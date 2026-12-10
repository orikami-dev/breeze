/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Lecture à la connexion »: the songs a device's rule plays,
/// read from the library without any page (the app may be in the
/// background).
library;

import 'package:musify/ongaku/android/widget_shortcuts.dart'
    show breezeWidgetFavorites;
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userOfflineSongs;
import 'package:musify/services/playlists_manager.dart';

/// A playlist the user can choose for a device.
class ConnectPlaylist {
  const ConnectPlaylist({required this.id, required this.title});

  final String id;
  final String title;
}

/// The user's playlists (made in the app first, then the saved ones), by
/// name as the library shows them.
List<ConnectPlaylist> breezeConnectPlaylists() {
  final seen = <String>{};
  return [
    for (final playlist in [
      ...getUserCustomPlaylists(),
      ...getLikedPlaylistItems(),
    ])
      if ((playlist['ytid']?.toString() ?? '').isNotEmpty &&
          (playlist['title']?.toString() ?? '').trim().isNotEmpty &&
          seen.add(playlist['ytid'].toString()))
        ConnectPlaylist(
          id: playlist['ytid'].toString(),
          title: playlist['title'].toString().trim(),
        ),
  ];
}

List<Map> _playable(Iterable<Object?> songs) {
  final seen = <String>{};
  return [
    for (final song in songs)
      if (song is Map &&
          song['isLive'] != true &&
          (song['ytid']?.toString() ?? '').isNotEmpty &&
          seen.add(song['ytid'].toString()))
        Map.of(song),
  ];
}

/// The songs [rule] plays, in their order (the caller shuffles). Empty
/// when there is nothing: the playlist is gone, nothing is downloaded...
Future<List<Map>> breezeConnectSongs(ConnectRule rule) async {
  switch (rule.action) {
    case ConnectAction.nothing:
    case ConnectAction.resume:
      return const [];
    case ConnectAction.favorites:
      return [
        for (final song in breezeWidgetFavorites(userLikedSongsList.value))
          Map.of(song),
      ];
    case ConnectAction.downloads:
      return OndeaFiltres.proposals(_playable(userOfflineSongs.value));
    case ConnectAction.dailyMix:
      final mix = await BreezeDailyMix.today();
      return _playable(mix.songs);
    case ConnectAction.playlist:
      final playlist = await getPlaylistInfoForWidget(rule.playlistId);
      final list = playlist?['list'];
      return list is List ? _playable(list) : const [];
  }
}
