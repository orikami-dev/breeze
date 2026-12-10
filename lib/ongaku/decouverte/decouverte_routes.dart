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
import 'package:musify/ongaku/decouverte/daily_mix_page.dart';
import 'package:musify/ongaku/decouverte/sorties_page.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;

/// Breeze 2.3 routes under Home: `/home/sorties`, `/home/daily`.
List<GoRoute> breezeDecouverteRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'sorties',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeSortiesPage(), state: state),
  ),
  GoRoute(
    path: 'daily',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeDailyMixPage(), state: state),
  ),
];
