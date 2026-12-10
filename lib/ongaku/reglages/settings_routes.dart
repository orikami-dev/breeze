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
import 'package:musify/screens/settings_page.dart';

/// Breeze 2.3: `/settings/section/<id>`, the page of one Settings category
/// (`playback`, `sound`, `storage`, `appearance`, `sources`, `about`).
GoRoute ondeaSettingsSectionRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'section/:sectionId',
  pageBuilder: (context, state) => pushPage(
    child: SettingsPage(section: state.pathParameters['sectionId']),
    state: state,
  ),
);

/// Link of the page of the category [sectionId].
String ondeaSettingsSectionPath(String sectionId) =>
    '/settings/section/${Uri.encodeComponent(sectionId)}';
