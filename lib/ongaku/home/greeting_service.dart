/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/home/greetings.dart';
import 'package:musify/ongaku/stats/monthly_service.dart';
import 'package:musify/ongaku/stats/monthly_store.dart' show monthKeyOf;
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Breeze 2.3: Home's greeting for now, kept for the whole part of the day
/// (Hive `settings`, key [BreezeGreetings.storageKey]): the same title at
/// each rebuild, tab switch or new start in the same part of the day; a new
/// one when the part of the day changes, never the one shown just before.
abstract final class BreezeGreetings {
  static const storageKey = 'breezeGreeting';
  static const lastOpenKey = 'breezeLastOpen';

  /// Replaced in tests.
  static DateTime Function() clock = DateTime.now;
  static Set<GreetingFlag> Function(DateTime now, DateTime? lastOpen) flags =
      _appFlags;

  static Box? get _box =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  /// The previous opening, read once per run (then this run is saved).
  static DateTime? _lastOpen;
  static bool _opened = false;

  /// What this run chose, by slot and language.
  static final Map<String, Greeting> _chosen = {};

  static void resetForTests() {
    _opened = false;
    _lastOpen = null;
    _chosen.clear();
  }

  static void _open(DateTime now) {
    if (_opened) return;
    _opened = true;
    final box = _box;
    try {
      final raw = box?.get(lastOpenKey);
      _lastOpen = raw is String ? DateTime.tryParse(raw) : null;
      box?.put(lastOpenKey, now.toIso8601String());
    } catch (_) {}
  }

  /// The greeting text for [now] in [language], or null when the language
  /// has no pool (the caller shows its greeting of the hour).
  static String? text(String language, {DateTime? now}) =>
      current(language, now: now)?.text;

  static Greeting? current(String language, {DateTime? now}) {
    final time = now ?? clock();
    final pool = greetingPool(language);
    if (pool == null) return null;
    final slot = greetingSlot(time);
    final memo = _chosen['$slot/$language'];
    if (memo != null) return memo;
    _open(time);

    final box = _box;
    final saved = box?.get(storageKey);
    String? lastId;
    if (saved is Map && saved['lang'] == language) {
      final id = saved['id'];
      if (saved['slot'] == slot) {
        final kept = pool.where((g) => g.id == id).firstOrNull;
        if (kept != null) return _chosen['$slot/$language'] = kept;
      }
      if (id is String) lastId = id;
    }
    final greeting = pickGreeting(
      time: time,
      language: language,
      context: GreetingContext(flags(time, _lastOpen)),
      avoid: lastId,
    );
    if (greeting == null) return null;
    _chosen['$slot/$language'] = greeting;
    try {
      box?.put(storageKey, {'slot': slot, 'lang': language, 'id': greeting.id});
    } catch (_) {}
    return greeting;
  }

  static Set<GreetingFlag> _appFlags(DateTime now, DateTime? lastOpen) {
    var daySeconds = const <int>[];
    var mixReady = false;
    var releases = 0;
    try {
      daySeconds = _daySeconds(now);
    } catch (_) {}
    try {
      mixReady = BreezeDailyMix.kept() != null;
    } catch (_) {}
    try {
      releases = BreezeSorties.state.value.unopened;
    } catch (_) {}
    return greetingFlags(
      now: now,
      lastOpen: lastOpen,
      offline: offlineMode.value,
      daySeconds: daySeconds,
      mixReady: mixReady,
      newReleases: releases,
    );
  }

  /// Seconds heard on each of the last 8 days, today first.
  static List<int> _daySeconds(DateTime now) {
    final months = ondeaMonthlyStats.data.months;
    return [
      for (var i = 0; i < 8; i++)
        () {
          final day = DateTime(now.year, now.month, now.day - i);
          final bucket = months[monthKeyOf(day)];
          return bucket == null ? 0 : bucket.days[day.day - 1];
        }(),
    ];
  }
}
