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

import 'package:flutter/foundation.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/decouverte_store.dart';
import 'package:musify/ongaku/decouverte/sorties_checker.dart';
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/ongaku/decouverte/sorties_notifications.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/playlists_manager.dart' show userLikedPlaylists;
import 'package:musify/services/settings_manager.dart'
    show languageSetting, offlineMode;
import 'package:ondea_storage/ondea_storage.dart' show NetworkKind;

/// « Notifier les sorties »: off until the user turns it on (the
/// notification permission is asked then).
final breezeNotifySorties = StoredSetting<bool>('breezeNotifySorties', false);

/// Breeze 2.3 « Sorties »: checks the followed artists' pages at app start
/// (at most every 12 hours, online, never while « Économiser les
/// données » saves data on a metered network), keeps what is new for the
/// Home shelf and the « Sorties » page, and notifies when the user asked.
/// No background work: the check runs only while the app is open.
abstract final class BreezeSorties {
  static const _key = 'sorties';

  /// The saved state; the page and the shelf listen to it.
  static final state = ValueNotifier<SortiesState>(const SortiesState());

  /// A check is running.
  static final checking = ValueNotifier<bool>(false);

  // Replaced in tests.
  static DecouverteStore store = HiveDecouverteStore.instance;
  static SortiesFetcher fetcher = const YoutubeSortiesFetcher();
  static SortiesNotifier? notifier;
  static DateTime Function() clock = DateTime.now;
  static List Function() likedPlaylists = () => userLikedPlaylists.value;
  static bool Function() mayUseNetwork = _mayUseNetwork;
  static bool Function() notificationsOn = () => breezeNotifySorties.value;

  /// Opens the release a notification was tapped for ('' opens the page).
  static void Function(String releaseId)? openRelease;

  static bool _loaded = false;

  /// Reads the saved state (once).
  static Future<void> load() async {
    if (_loaded) return;
    final hive = store;
    if (hive is HiveDecouverteStore) await hive.open();
    state.value = SortiesState.fromJson(store.read(_key));
    _loaded = true;
  }

  /// Forgets what was loaded (tests).
  @visibleForTesting
  static void reset() {
    _loaded = false;
    state.value = const SortiesState();
    checking.value = false;
  }

  static bool _mayUseNetwork() {
    if (offlineMode.value) return false;
    if (ondeaNetwork.value?.kind == NetworkKind.none) return false;
    return !ondeaDataMode.saving;
  }

  static SortiesNotifier _notifier() => notifier ??= AndroidSortiesNotifier(
    channelName: () => _strings.channelName,
    channelDescription: () => _strings.channelDescription,
  );

  static DecouverteStrings get _strings =>
      DecouverteStrings.forLanguage(languageSetting.languageCode);

  /// At app start: wires the notification taps, then checks after a short
  /// wait when 12 hours have passed.
  static Future<void> start({
    Duration delay = const Duration(seconds: 25),
    VoidCallback? onLoaded,
  }) async {
    await load();
    onLoaded?.call();
    try {
      AndroidSortiesNotifier.onTap = (payload) => openRelease?.call(payload);
      final launched = await AndroidSortiesNotifier.launchPayload();
      if (launched != null) {
        // Let the router settle before opening the release.
        Timer(const Duration(milliseconds: 600), () {
          openRelease?.call(launched);
        });
      }
    } catch (_) {}
    Timer(delay, () => unawaited(check()));
  }

  /// Checks now when allowed ([force]: even within 12 hours, from the
  /// page). Returns how many new releases were found, or null when it
  /// could not run.
  static Future<int?> check({bool force = false}) async {
    if (checking.value) return null;
    await load();
    final now = clock();
    if (!force &&
        !shouldCheckSorties(lastCheck: state.value.lastCheck, now: now)) {
      return null;
    }
    if (!mayUseNetwork()) return null;
    final followed = followedArtistsFrom(likedPlaylists());
    if (followed.isEmpty) return 0;
    checking.value = true;
    try {
      final result = await checkSorties(
        followed: followed,
        state: state.value,
        fetcher: fetcher,
        now: now,
        canContinue: mayUseNetwork,
      );
      state.value = result.state;
      await store.write(_key, result.state.toJson());
      logger.log(
        'Breeze sorties: ${result.checked} artists checked, '
        '${result.fresh.length} new',
      );
      if (result.fresh.isNotEmpty && notificationsOn()) {
        await _notify(result.fresh);
      }
      return result.fresh.length;
    } catch (e) {
      logger.log('Breeze sorties: check failed', error: e);
      return null;
    } finally {
      checking.value = false;
    }
  }

  static Future<void> _notify(List<SortieRelease> fresh) async {
    final strings = _strings;
    final plan = planSortieNotices(
      fresh,
      single: strings.newRelease,
      several: strings.severalReleases,
      detail: (release) =>
          [release.type, release.year?.toString()].nonNulls.join(' · '),
    );
    await _notifier().show(plan.items, plan.summary);
  }

  /// The user opened [id]: its dot goes.
  static Future<void> markOpened(String id) async {
    final current = state.value;
    if (!current.releases.any((r) => r.id == id && !r.opened)) return;
    state.value = current.opened(id);
    await store.write(_key, state.value.toJson());
  }

  static Future<void> markAllOpened() async {
    if (state.value.unopened == 0) return;
    state.value = state.value.allOpened();
    await store.write(_key, state.value.toJson());
  }

  /// The release [id] among those kept, if any.
  static SortieRelease? release(String id) =>
      state.value.releases.where((r) => r.id == id).firstOrNull;

  /// The switch « Notifier les sorties »: turning it on asks the
  /// permission first and stays off when it is refused.
  static Future<bool> setNotify(bool on) async {
    if (!on) {
      breezeNotifySorties.value = false;
      return true;
    }
    final granted = await _notifier().requestPermission();
    breezeNotifySorties.value = granted;
    return granted;
  }
}
