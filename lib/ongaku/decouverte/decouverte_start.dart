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

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/decouverte/sorties_page.dart'
    show breezeSortiesPath;
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/services/router_service.dart';

bool _started = false;

/// Breeze 2.3 at app start (from `ondeaWireZones`): the « Sorties » check
/// (at most every 12 hours) and what a notification tap opens.
void breezeStartDecouverte() {
  if (_started) return;
  _started = true;
  BreezeSorties.openRelease = _openRelease;
  unawaited(
    BreezeSorties.start(
      // The store is open: Home's « Mix du jour » tile can read it.
      onLoaded: () => BreezeDailyMix.changes.value++,
    ).catchError((Object e) {
      logger.log('Breeze sorties: start failed', error: e);
    }),
  );
}

void _openRelease(String id) {
  try {
    final release = BreezeSorties.release(id);
    if (release == null) {
      unawaited(NavigationManager.router.push(breezeSortiesPath));
      return;
    }
    unawaited(BreezeSorties.markOpened(id));
    unawaited(
      NavigationManager.router.push(
        '${NavigationManager.homePath}/album/${Uri.encodeComponent(id)}',
        extra: release.toAlbumMap(),
      ),
    );
  } catch (e) {
    logger.log('Breeze sorties: could not open a release', error: e);
  }
}
