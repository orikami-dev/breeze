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
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/catalogues/catalogue_keys.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';

/// Settings > Sources > Musique libre: one switch per catalogue (Hive
/// `settings`, `ondeaCatalogue_<id>`). Audius is on by default; Jamendo
/// too, but only exists once the user saved a client id ([CatalogueKeys]).
class FreeMusicSettings {
  FreeMusicSettings._();

  /// Whether a Jamendo client id is known (the user's, or the build's).
  static bool get jamendoAvailable => CatalogueKeys.jamendoReady;

  static final Map<FreeCatalogue, ValueNotifier<bool>> _switches = {};

  static String _key(FreeCatalogue c) => 'ondeaCatalogue_${c.id}';

  /// The switch of [catalogue] (read from Hive the first time).
  static ValueNotifier<bool> switchOf(FreeCatalogue catalogue) =>
      _switches.putIfAbsent(catalogue, () {
        final box = Hive.isBoxOpen('settings') ? Hive.box('settings') : null;
        final saved = box?.get(_key(catalogue));
        return ValueNotifier(saved is! bool || saved);
      });

  /// Listens to every switch and to the Jamendo client id at once.
  static Listenable get changes => Listenable.merge([
    for (final c in FreeCatalogue.values) switchOf(c),
    CatalogueKeys.changes,
  ]);

  /// Catalogues the settings may show: Jamendo only with a client id.
  static List<FreeCatalogue> get offered => [
    for (final c in FreeCatalogue.values)
      if (c != FreeCatalogue.jamendo || jamendoAvailable) c,
  ];

  /// Catalogues to show in Explore and search.
  static List<FreeCatalogue> get enabled => [
    for (final c in offered)
      if (switchOf(c).value) c,
  ];

  static bool isEnabled(FreeCatalogue catalogue) => enabled.contains(catalogue);

  static Future<void> setEnabled(FreeCatalogue catalogue, bool value) async {
    switchOf(catalogue).value = value;
    if (Hive.isBoxOpen('settings')) {
      await Hive.box('settings').put(_key(catalogue), value);
    }
  }

  /// Forgets the switches read so far (tests).
  @visibleForTesting
  static void reset() {
    for (final s in _switches.values) {
      s.dispose();
    }
    _switches.clear();
    CatalogueKeys.reset();
  }
}
