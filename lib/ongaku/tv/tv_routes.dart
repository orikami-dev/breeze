/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: the pages pushed in a tab, on a TV. Every one goes through
/// `ongakuPushPage`, which asks [breezeTvPushed]: on a TV, the remote-first
/// page of the same thing (same id, same data, same loader); elsewhere, and
/// for the pages that have no TV version yet, the page itself, unchanged.
library;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/explore/explore_browse_page.dart';
import 'package:musify/ongaku/home/home_layout_page.dart';
import 'package:musify/ongaku/radio/radio_page.dart';
import 'package:musify/ongaku/screens/local_files_page.dart';
import 'package:musify/ongaku/screens/ongaku_all_songs_page.dart';
import 'package:musify/ongaku/screens/ongaku_library_page.dart'
    show OngakuCollectionPage;
import 'package:musify/ongaku/tv/tv_artist.dart';
import 'package:musify/ongaku/tv/tv_collections.dart';
import 'package:musify/ongaku/tv/tv_grid.dart';
import 'package:musify/ongaku/tv/tv_home_layout.dart';
import 'package:musify/ongaku/tv/tv_radio.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/screens/artist_page.dart';
import 'package:musify/screens/library_page.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/screens/radio_stations_page.dart';
import 'package:musify/screens/user_songs_page.dart';

/// The TV page of [page], or null when it has none.
Widget? breezeTvPageFor(Widget page) => switch (page) {
  PlaylistPage() => BreezeTvPlaylistPage(
    playlistId: page.playlistId,
    playlistData: page.playlistData is Map ? page.playlistData as Map : null,
    kind: page.isArtist
        ? BreezeTvListKind.artist
        : page.cubeIcon == FluentIcons.cd_16_regular
        ? BreezeTvListKind.album
        : BreezeTvListKind.playlist,
  ),
  ArtistPage() => BreezeTvArtistPage(
    artistId: page.artistId,
    artistData: page.artistData,
  ),
  UserSongsPage() => BreezeTvUserSongsPage(page: page.page),
  LibraryPage(ongakuPlaylistsOnly: true) => const BreezeTvLibraryGridPage(
    kind: 'playlists',
  ),
  OngakuCollectionPage() => BreezeTvLibraryGridPage(
    kind: page.artists ? 'artists' : 'albums',
  ),
  OngakuAllSongsPage() => const BreezeTvAllSongsPage(),
  LocalFilesPage() => const BreezeTvLocalFilesPage(),
  ExploreBrowsePage() => BreezeTvBrowsePage(page: page),
  OndeaHomeLayoutPage() => const BreezeTvHomeLayoutPage(),
  OndeaRadioPage() || RadioStationsPage() => const BreezeTvRadioPage(),
  _ => null,
};

/// [page], or on a TV its remote-first version when it has one.
Widget breezeTvPushed(Widget page) {
  final tv = breezeTvPageFor(page);
  if (tv == null) return page;
  return BreezeTvSwitch(tv: (_) => tv, child: page);
}
