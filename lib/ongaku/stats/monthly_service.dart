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
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener;
import 'package:musify/ongaku/stats/monthly_store.dart';

/// Breeze 2.3: the month by month store ([MonthlyStats]) of the app, fed by
/// Musify's listening statistics (`// Breeze 2.3:` hooks in
/// `listening_stats_service.dart`): the same switch, the same plays, the
/// same checkpoints to write to disk. Hive box `user`, key
/// [OndeaMonthlyStats.storageKey] (in backups).
class OndeaMonthlyStats extends ChangeNotifier {
  OndeaMonthlyStats({DateTime Function()? clock, this.useHive = true})
    : _clock = clock ?? DateTime.now;

  static const storageKey = 'ondeaMonthlyStats';

  final DateTime Function() _clock;

  /// False in tests: everything stays in memory.
  final bool useHive;

  MonthlyStats? _data;
  bool _dirty = false;
  bool _listening = false;
  int _version = 0;

  /// Changes each time the data changes (aggregates are cached on it).
  int get version => _version;

  /// The data now.
  MonthlyStats get data => _data ??= _load();

  MonthlyStats _load() {
    if (!_listening) {
      _listening = true;
      try {
        addOndeaRestoreListener(reload);
      } catch (_) {}
    }
    if (!useHive) return MonthlyStats();
    try {
      final stats = MonthlyStats.fromJson(Hive.box('user').get(storageKey))
        ..prune(_clock());
      return stats;
    } catch (_) {
      return MonthlyStats();
    }
  }

  /// Musify counted [seconds] of listening at [at].
  void recordTime(int seconds, DateTime at) {
    if (seconds <= 0) return;
    data.addTime(seconds, at);
    _changed();
  }

  /// Musify counted [seconds] more of [song] at [at] ([play]: it just
  /// became a play).
  void recordSong(Map song, int seconds, DateTime at, {required bool play}) {
    if (seconds <= 0 && !play) return;
    try {
      data.addSong(song, seconds, at, play: play);
      _changed();
    } catch (e) {
      logger.log('Monthly stats: song not recorded', error: e);
    }
  }

  void _changed() {
    _dirty = true;
    _version++;
    // Listeners only care about whole plays, not each second: pages read
    // [data] when they are built.
  }

  /// Writes to disk if something changed (Musify's checkpoints).
  Future<void> flush() async {
    final stats = _data;
    if (!_dirty || stats == null) return;
    _dirty = false;
    if (!useHive) return;
    try {
      stats.prune(_clock());
      await Hive.box('user').put(storageKey, stats.toJson());
    } catch (e) {
      _dirty = true;
      logger.log('Monthly stats: not saved', error: e);
    }
  }

  /// "Effacer les statistiques": forgets everything.
  Future<void> clear() async {
    _data = MonthlyStats();
    _dirty = false;
    _version++;
    notifyListeners();
    if (!useHive) return;
    try {
      await Hive.box('user').delete(storageKey);
    } catch (_) {}
  }

  /// Reads the box again (after a backup was restored).
  void reload() {
    _data = null;
    _dirty = false;
    _version++;
    notifyListeners();
  }

  /// Replaces the data (tests).
  @visibleForTesting
  set dataForTests(MonthlyStats value) {
    _data = value;
    _version++;
    notifyListeners();
  }
}

/// The app's month by month store.
final ondeaMonthlyStats = OndeaMonthlyStats();
