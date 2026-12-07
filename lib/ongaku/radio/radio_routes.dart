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
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/radio/radio_page.dart';
import 'package:musify/ongaku/radio/radio_station_page.dart';

/// The radio page and a station's page, to add under any tab:
///
/// ```dart
/// routes: [...ondeaRadioRoutes(_pushPage)]   // → <tab>/radio, <tab>/radio/station/<id>
/// ```
///
/// `/library/radioStations` (Musify's route) already opens the same page.
/// Inside the pages, sub pages are pushed with the navigator, so these
/// routes are only needed for links (e.g. `OndeaRadioShelf(seeAllPath:)`).
List<GoRoute> ondeaRadioRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'radio',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaRadioPage(), state: state),
    routes: [
      GoRoute(
        path: 'station/:id',
        pageBuilder: (context, state) => pushPage(
          child: OndeaRadioStationPage.fromRoute(
            id: state.pathParameters['id'] ?? '',
            extra: state.extra,
          ),
          state: state,
        ),
      ),
    ],
  ),
];
