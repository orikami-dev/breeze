/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/decouverte/travel_page.dart'
    show BreezeTravelPage;
import 'package:musify/ongaku/galaxie/galaxy_page.dart' show GalaxyPage;
import 'package:musify/ongaku/podcasts/podcast_page.dart';
import 'package:musify/ongaku/screens/local_files_page.dart';
import 'package:musify/ongaku/screens/ongaku_acoustic_test_page.dart';
import 'package:musify/ongaku/screens/ongaku_all_songs_page.dart';
import 'package:musify/ongaku/screens/ongaku_hearing_test_page.dart';
import 'package:musify/ongaku/screens/ongaku_import_playlist_page.dart';
import 'package:musify/ongaku/screens/ongaku_library_page.dart';
import 'package:musify/ongaku/screens/ongaku_logs_page.dart';
import 'package:musify/ongaku/screens/ongaku_sound_page.dart';
import 'package:musify/ongaku/screens/ongaku_you_page.dart';
import 'package:musify/ongaku/serveurs/servers_library_pages.dart';
import 'package:musify/ongaku/sound/ondea_sound_page.dart'
    show ondeaEqualizerPath;
import 'package:musify/ongaku/stats/stats_routes.dart';
import 'package:musify/ongaku/transfert/transfer_progress.dart'
    show ondeaTransferPath;
import 'package:musify/ongaku/tv/tv_motion.dart' show BreezeTvMotion;
import 'package:musify/ongaku/tv/tv_routes.dart' show breezeTvPushed;
import 'package:musify/screens/library_page.dart';
import 'package:musify/screens/user_songs_page.dart';

/// Path of the local files screen, under the Library tab.
const localFilesPath = '/library/localFiles';

typedef PushPageBuilder = Page<void> Function({
  required Widget child,
  required GoRouterState state,
});

/// iOS push: slides in from the right and supports the swipe-back gesture.
Page<void> ongakuPushPage({
  required Widget child,
  required GoRouterState state,
}) => BreezeTvMotion.lite
    // Breeze 3.1.1: on a TV, the cheap transition (no slide, no ghost).
    ? BreezeTvMotion.page<void>(
        key: state.pageKey,
        child: breezeTvPushed(child),
      )
    : CupertinoPage<void>(
        key: state.pageKey,
        // Breeze 3.1: on a TV, the remote-first page when it has one.
        child: breezeTvPushed(child),
      );

/// Library > Podcasts (Breeze 2.1).
const podcastsPath = '/library/podcasts';

/// Path of the A to Z list of every song, under the Library tab.
const allSongsPath = '/library/allSongs';

/// Library > All Songs.
GoRoute ongakuAllSongsRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'allSongs',
  pageBuilder: (context, state) =>
      pushPage(child: const OngakuAllSongsPage(), state: state),
);

/// Path of Library > Serveurs (Breeze 2.1).
const serversLibraryPath = '/library/servers';

/// Library > Playlists, Artists and Albums (Breeze 2.1: and Serveurs).
List<GoRoute> ongakuLibraryRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'servers',
    pageBuilder: (context, state) =>
        pushPage(child: const ServersLibraryPage(), state: state),
  ),
  GoRoute(
    path: 'playlists',
    pageBuilder: (context, state) => pushPage(
      child: const LibraryPage(ongakuPlaylistsOnly: true),
      state: state,
    ),
  ),
  GoRoute(
    path: 'artists',
    pageBuilder: (context, state) => pushPage(
      child: const OngakuCollectionPage(artists: true),
      state: state,
    ),
  ),
  GoRoute(
    path: 'albums',
    pageBuilder: (context, state) => pushPage(
      child: const OngakuCollectionPage(artists: false),
      state: state,
    ),
  ),
  // Breeze 2.1: Library > Podcasts.
  GoRoute(
    path: 'podcasts',
    pageBuilder: (context, state) =>
        pushPage(child: const PodcastsPage(), state: state),
  ),
  // Breeze 3.2: Library > Galaxie.
  GoRoute(
    path: 'galaxy',
    pageBuilder: (context, state) =>
        pushPage(child: const GalaxyPage(), state: state),
  ),
  // Breeze 2.3: Library > Mode voyage.
  GoRoute(
    path: 'travel',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeTravelPage(), state: state),
  ),
];

/// Library > Local Files.
GoRoute ongakuLocalFilesRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'localFiles',
  pageBuilder: (context, state) =>
      pushPage(child: const LocalFilesPage(), state: state),
);

/// Home > You: listening history and statistics.
GoRoute ongakuYouRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'you',
  pageBuilder: (context, state) =>
      pushPage(child: const OngakuYouPage(), state: state),
  // Breeze 2.3: « Vos artistes » and an artist's « Vos écoutes ».
  routes: ondeaStatsRoutes(pushPage),
);

/// Home > Recently played (a page of its own, so back always works).
GoRoute ongakuRecentsRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'recents',
  pageBuilder: (context, state) => pushPage(
    child: const UserSongsPage(page: 'recents'),
    state: state,
  ),
);

/// Home > "Morceaux préférés" tile, opened inside the home tab.
GoRoute ongakuLikedRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'liked',
  pageBuilder: (context, state) => pushPage(
    child: const UserSongsPage(page: 'liked'),
    state: state,
  ),
);

/// The import page that reads files (Music and iTunes text exports, CSV)
/// and Apple Music links, opened by « Transférer votre musique ».
List<GoRoute> ongakuImportRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'import-apple-music-playlist',
    pageBuilder: (context, state) =>
        pushPage(child: const OngakuImportPlaylistPage(), state: state),
  ),
];

/// Breeze 3.1: settings pages opened by nothing any more (Musify's
/// equalizer and Spotify import, the Spotify, Deezer and SoundCloud
/// import pages of 2.0, all covered by « Transférer votre musique »). An
/// old link lands on the page that does it today.
const breezeOldSettingsPaths = {
  'equalizer': ondeaEqualizerPath,
  'import-spotify-playlist': ondeaTransferPath,
  'import-spotify': ondeaTransferPath,
  'import-deezer-playlist': ondeaTransferPath,
  'import-soundcloud-playlist': ondeaTransferPath,
};

List<GoRoute> breezeOldSettingsRedirects() => [
  for (final MapEntry(key: path, value: target)
      in breezeOldSettingsPaths.entries)
    GoRoute(path: path, redirect: (context, state) => target),
];

/// Settings > Son calibré, with its acoustic and hearing tests, and
/// Settings > Exporter les journaux.
List<GoRoute> ongakuSoundRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'logs',
    pageBuilder: (context, state) =>
        pushPage(child: const OngakuLogsPage(), state: state),
  ),
  GoRoute(
    path: 'sound',
    pageBuilder: (context, state) =>
        pushPage(child: const OngakuSoundPage(), state: state),
    routes: [
      GoRoute(
        path: 'acoustic',
        pageBuilder: (context, state) =>
            pushPage(child: const OngakuAcousticTestPage(), state: state),
      ),
      GoRoute(
        path: 'hearing',
        pageBuilder: (context, state) =>
            pushPage(child: const OngakuHearingTestPage(), state: state),
      ),
    ],
  ),
];
