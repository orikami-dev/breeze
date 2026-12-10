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
import 'package:musify/ongaku/casque/autoeq_picker_page.dart';
import 'package:musify/ongaku/casque/casque_pages.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;

/// Breeze 2.5: Settings > Son > Appareils audio
/// (`/settings/audio/devices`), one device (`devices/device?id=`) and its
/// model picker (`devices/model?id=`), under the Son route.
List<GoRoute> breezeCasqueRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'devices',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeAudioDevicesPage(), state: state),
    routes: [
      GoRoute(
        path: 'device',
        pageBuilder: (context, state) => pushPage(
          child: BreezeAudioDevicePage(
            id: state.uri.queryParameters['id'] ?? '',
          ),
          state: state,
        ),
      ),
      GoRoute(
        path: 'model',
        pageBuilder: (context, state) => pushPage(
          child: BreezeAutoEqPickerPage(
            id: state.uri.queryParameters['id'] ?? '',
          ),
          state: state,
        ),
      ),
    ],
  ),
];
