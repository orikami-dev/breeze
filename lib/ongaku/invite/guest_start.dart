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
import 'package:musify/ongaku/invite/guest_keepers.dart';
import 'package:musify/ongaku/invite/guest_session.dart';

/// Breeze 2.5 at app start (from `ondeaWireZones`): a guest session still
/// within its time comes back; one whose time is over ends and puts the
/// owner's history and resume point back.
void breezeStartGuestMode() {
  BreezeGuestSession.keepers = breezeGuestKeepers();
  unawaited(
    BreezeGuestSession.start().catchError((Object e) {
      logger.log('Guest mode: start failed', error: e);
    }),
  );
}
