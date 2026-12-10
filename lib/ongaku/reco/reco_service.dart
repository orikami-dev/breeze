/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener, registerOndeaBackupBox;
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/reco/imported_taste.dart';
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';
import 'package:musify/ongaku/reco/taste_store.dart';
import 'package:musify/services/common_services.dart' show userLikedSongsList;
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/settings_manager.dart' show wrappedEnabled;
import 'package:musify/utilities/listening_stats_utils.dart';

/// The recommendations' state: the signals, the switches, the profile.
/// Everything is computed on the phone; nothing here talks to a server.

T _read<T>(String key, T fallback) {
  try {
    final value = Hive.box('settings').get(key);
    return value is T ? value : fallback;
  } catch (_) {
    return fallback;
  }
}

void _write(String key, Object value) {
  try {
    Hive.box('settings').put(key, value).ignore();
  } catch (_) {}
}

/// "Personnaliser mes recommandations" (on by default). Off: no signal is
/// recorded and nothing is ranked by taste (songs set aside and artists
/// blocked stay out: the user asked for it).
final ValueNotifier<bool> recoPersonalize = ValueNotifier<bool>(
  _read('ondeaPersonalize', true),
)..addListener(() => _write('ondeaPersonalize', recoPersonalize.value));

/// Share of discoveries in the mixes, 0 (only what you know) to 0.6.
final ValueNotifier<double> recoDiscoveryShare = ValueNotifier<double>(
  _readShare(),
)..addListener(() => _write('ondeaDiscoveryShare', recoDiscoveryShare.value));

const maxDiscoveryShare = 0.6;

double _readShare() {
  final value = _read<Object>('ondeaDiscoveryShare', defaultDiscoveryShare);
  return value is num
      ? value.toDouble().clamp(0.0, maxDiscoveryShare)
      : defaultDiscoveryShare;
}

bool _statsOn() {
  try {
    return wrappedEnabled.value;
  } catch (_) {
    return true;
  }
}

TastePriors _musifyPriors(DateTime now) {
  try {
    return TastePriors(
      liked: userLikedSongsList.value,
      topSongs: listeningStatsService.monthTopSongs(
        listeningStatsMonthKey(now),
        limit: 60,
      ),
    );
  } catch (_) {
    return TastePriors.empty;
  }
}

abstract final class OndeaReco {
  /// The signals and the user's choices (in memory until the box is open).
  static final TasteStore store = TasteStore();

  /// Replaced in tests.
  static DateTime Function() clock = DateTime.now;

  /// Whether Musify's listening statistics are on (Statistiques d'écoute):
  /// off, nothing is recorded here either.
  static bool Function() statsEnabled = _statsOn;

  /// Favourites and top songs the profile starts from.
  static TastePriors Function(DateTime now) priors = _musifyPriors;

  static Future<void>? _opening;
  static bool _listening = false;

  /// Opens the box (once) and adds it to backups.
  static Future<void> open() => _opening ??= _open();

  static Future<void> _open() async {
    try {
      registerOndeaBackupBox(tasteBoxName);
      if (!_listening) {
        _listening = true;
        addOndeaRestoreListener(store.reload);
      }
      final box = Hive.isBoxOpen(tasteBoxName)
          ? Hive.box(tasteBoxName)
          : await Hive.openBox(tasteBoxName);
      store.attach(box);
    } catch (_) {
      // Without the box the signals stay in memory for this session.
      _opening = null;
    }
  }

  /// Signals are recorded: personalisation on and statistics on.
  /// Breeze 2.5: and no guest session (« Mode invité »).
  static bool get recording =>
      recoPersonalize.value && statsEnabled() && !OndeaGuestMode.isGuest;

  /// Changes when the profile may change (signals, choices, switches).
  static final Listenable changes = Listenable.merge([
    store,
    recoPersonalize,
    recoDiscoveryShare,
    OndeaFiltres.store, // Breeze 2.3: « Ne plus proposer », explicit
  ]);

  /// Keeps [event] if signals are recorded.
  static void record(TasteEvent event) {
    if (!recording) return;
    store.add(event);
    _profile = null;
  }

  static TasteProfile? _profile;
  static (int, bool, int, int)? _profileKey;

  /// The profile now (rebuilt at most once a minute, or when something
  /// changed). Personalisation off: an empty profile that only knows the
  /// songs set aside and the artists blocked.
  static TasteProfile profile({DateTime? now}) {
    final at = now ?? clock();
    final personal = recoPersonalize.value;
    final priors = personal ? _safePriors(at) : TastePriors.empty;
    final key = (
      store.version,
      personal,
      at.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute,
      identityHashCode(priors.liked) ^ priors.topSongs.length,
    );
    final cached = _profile;
    if (cached != null && _profileKey == key && now == null) return cached;
    final less = store.lessLiked.keys.toSet();
    final blocked = store.blockedArtists.keys.toSet();
    final built = personal
        ? TasteProfile.build(
            store.events,
            now: at,
            priors: priors,
            lessLiked: less,
            blockedArtists: blocked,
            // Breeze 2.3: the Last.fm import, if any.
            imported: importedWeights(store.imported, at),
          )
        : TasteProfile.empty(now: at, lessLiked: less, blockedArtists: blocked);
    if (now == null) {
      _profile = built;
      _profileKey = key;
    }
    return built;
  }

  static TastePriors _safePriors(DateTime at) {
    try {
      return priors(at);
    } catch (_) {
      return TastePriors.empty;
    }
  }

  /// "Moins comme ça": [song] stays out of recommendations; as a signal,
  /// its artist comes a little less.
  static void lessLikeThis(Map song) {
    if (OndeaGuestMode.isGuest) return; // Breeze 2.5: not the owner's
    final now = clock();
    store.addLess(song, at: now);
    record(TasteEvent.about(TasteKind.less, song, at: now));
    _profile = null;
  }

  /// "Ne plus recommander cet artiste".
  static void blockArtist(String name) {
    if (OndeaGuestMode.isGuest) return; // Breeze 2.5: not the owner's
    store.block(name);
    _profile = null;
  }

  static void unblockArtist(String key) {
    store.unblock(key);
    _profile = null;
  }

  static void restoreSong(String id) {
    store.removeLess(id);
    _profile = null;
  }

  /// Breeze 2.3: keeps tastes imported from Last.fm.
  static void setImported(ImportedTaste taste) {
    store.setImported(taste);
    _profile = null;
  }

  /// « Retirer l'import ».
  static void removeImported() {
    store.removeImported();
    _profile = null;
  }

  /// "Réinitialiser mes goûts": signals, songs set aside, artists blocked.
  static Future<void> reset() async {
    _profile = null;
    await store.clear();
  }

  /// [songs] without those set aside or by a blocked artist (lists saved
  /// before the choice, such as yesterday's mixes).
  /// Breeze 2.3: nor those set to « Ne plus proposer » or explicit while
  /// the explicit switch is on.
  static List<T> visible<T extends Map>(List<T> songs) {
    final less = store.lessLiked;
    final blocked = store.blockedArtists;
    final filtered = OndeaFiltres.proposals(songs);
    if (less.isEmpty && blocked.isEmpty) return filtered;
    return [
      for (final song in filtered)
        if (!less.containsKey(song['ytid']?.toString()) &&
            !songArtistKeys(song).any(blocked.containsKey))
          song,
    ];
  }

  @visibleForTesting
  static Future<void> resetForTests() async {
    _profile = null;
    _profileKey = null;
    clock = DateTime.now;
    statsEnabled = _statsOn;
    priors = _musifyPriors;
    recoPersonalize.value = true;
    recoDiscoveryShare.value = defaultDiscoveryShare;
    await store.clear();
  }
}

/// The endless radio's hook (Musify's `getSimilarSong`): [items] ranked by
/// the taste profile, songs set aside, skipped often or by a blocked
/// artist left out. On any trouble, [items] as they came.
List<T> ondeaRankSimilar<T>(List<T> items, Map Function(T item) songOf) {
  try {
    return rankRelated(items, songOf, profile: OndeaReco.profile());
  } catch (_) {
    return items;
  }
}
