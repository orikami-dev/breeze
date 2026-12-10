/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/stats/artist_listening_view.dart';

/// Breeze 2.3: pages under the statistics page (`/home/you`): « Vos
/// artistes » and one artist's « Vos écoutes » (`artist?name=`).
List<GoRoute> ondeaStatsRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'artists',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaYourArtistsPage(), state: state),
  ),
  GoRoute(
    path: 'artist',
    pageBuilder: (context, state) {
      final raw = state.uri.queryParameters['name'] ?? '';
      final name = raw.length > 200 ? raw.substring(0, 200) : raw;
      return pushPage(
        child: OndeaArtistListeningPage(name: name),
        state: state,
      );
    },
  ),
];
