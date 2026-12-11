/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';

/// Breeze 2.5 « Mode invité »: the one switch every recorder asks before
/// it writes (taste signals, listening statistics, monthly statistics,
/// « Récemment écoutés », « Reprendre la lecture », scrobbling, search
/// history, recent radios, « Ne plus proposer »). While it is on, what is
/// played changes nothing of the owner's.
///
/// Kept tiny on purpose: upstream files import it for one `if`. The
/// session (timer, restart, snapshot) is `guest_session.dart`.
class OndeaGuestMode {
  OndeaGuestMode._();

  /// On while a guest session runs.
  static final active = ValueNotifier<bool>(false);

  /// Breeze 3.0: on while this phone listens in someone else's « Ensemble »
  /// session (`lib/ongaku/ensemble/`): what the host chooses is not this
  /// listener's taste, so nothing is recorded either. Not the switch of
  /// guest mode: [active] and its row stay off.
  static final borrowed = ValueNotifier<bool>(false);

  static bool get isGuest => active.value || borrowed.value;
}
