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
import 'package:musify/ongaku/casque/casque_routes.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/sound/equalizer_page.dart';
import 'package:musify/ongaku/sound/ondea_sound_page.dart';

/// Settings > Son (`/settings/audio`) and its equalizer
/// (`/settings/audio/equalizer`), under the settings route.
List<GoRoute> ondeaLecteurRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'audio',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaSoundPage(), state: state),
    routes: [
      GoRoute(
        path: 'equalizer',
        pageBuilder: (context, state) =>
            pushPage(child: const OndeaEqualizerPage(), state: state),
      ),
      ...breezeCasqueRoutes(pushPage), // Breeze 2.5: Appareils audio
    ],
  ),
];
