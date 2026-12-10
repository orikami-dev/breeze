/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/decouverte/daily_mix_page.dart'
    show breezeDailyMixPath;
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/filtres/filtres_actions.dart'
    show ondeaStartOfflineRadio;
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/services/common_services.dart' show userLikedSongsList;
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.3: what a chip of the « Raccourcis » widget asks the app to do
/// once it is open. The names are the ones the widget stores
/// (`ShortcutsWidget.kt` in packages/ongaku_android); « Reprendre » is a
/// plain play and does not come through here.
enum BreezeWidgetShortcut {
  dailyMix('mix'),
  favorites('favorites'),
  offlineRadio('offlineRadio');

  const BreezeWidgetShortcut(this.action);

  /// The launch action the widget leaves for the app.
  final String action;

  static BreezeWidgetShortcut? fromAction(String? action) {
    for (final shortcut in values) {
      if (shortcut.action == action) return shortcut;
    }
    return null;
  }
}

/// What a shortcut does; replaced in tests.
typedef BreezeWidgetShortcutRunner = Future<void> Function(
  BuildContext context,
  BreezeWidgetShortcut shortcut,
);

BreezeWidgetShortcutRunner breezeWidgetShortcutRunner = _run;

/// The app's page, once it is on screen (a cold start takes a moment).
Future<BuildContext?> _appContext() async {
  for (var i = 0; i < 40; i++) {
    final context = NavigationManager.parentNavigatorKey.currentContext;
    if (context != null && context.mounted) return context;
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  return null;
}

/// Runs the shortcut named [action]; false when it is not one.
Future<bool> breezeRunWidgetShortcut(String action) async {
  final shortcut = BreezeWidgetShortcut.fromAction(action);
  if (shortcut == null) return false;
  final context = await _appContext();
  if (context == null || !context.mounted) return true;
  try {
    await breezeWidgetShortcutRunner(context, shortcut);
  } catch (error) {
    logger.log('Widget shortcut failed', error: error);
  }
  return true;
}

/// The liked songs « Favoris » plays (shuffled), without the ones hidden by
/// « Ne plus proposer ».
List<Map> breezeWidgetFavorites(Iterable<Object?> liked) {
  final seen = <String>{};
  return OndeaFiltres.proposals(<Map>[
    for (final song in liked)
      if (song is Map &&
          song['isLive'] != true &&
          (song['ytid']?.toString() ?? '').isNotEmpty &&
          seen.add(song['ytid'].toString()))
        song,
  ]);
}

Future<void> _run(BuildContext context, BreezeWidgetShortcut shortcut) async {
  switch (shortcut) {
    case BreezeWidgetShortcut.dailyMix:
      // The mix's page shows while it is made (the first opening of the
      // day), then it plays.
      NavigationManager.router.go(breezeDailyMixPath);
      final mix = await BreezeDailyMix.today();
      if (mix.songs.isEmpty) return;
      await audioHandler.addPlaylistToQueue(
        [for (final song in mix.songs) Map.of(song)],
        replace: true,
        startIndex: 0,
      );
    case BreezeWidgetShortcut.favorites:
      final songs = breezeWidgetFavorites(userLikedSongsList.value);
      if (songs.isEmpty) {
        showToast(context, NavigationStrings.of(context).nothingToMix);
        return;
      }
      await ondeaPlaySongs(context, songs, shuffle: true);
    case BreezeWidgetShortcut.offlineRadio:
      await ondeaStartOfflineRadio(context);
  }
}
