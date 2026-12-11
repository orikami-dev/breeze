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
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/invite/guest_mode.dart';

/// Breeze 2.5 « Mode invité »: how long it lasts, what it keeps aside,
/// and how it ends (by itself, or at the next start after its time).

/// How long a guest session lasts.
enum GuestLength {
  twoHours(Duration(hours: 2)),
  sixHours(Duration(hours: 6)),

  /// Until the app is closed: it ends at the next start.
  untilStop(null);

  const GuestLength(this.duration);

  final Duration? duration;

  static GuestLength parse(Object? value) => values.firstWhere(
    (l) => l.name == value,
    orElse: () => GuestLength.sixHours,
  );
}

/// When a session started at [since] for [length] ends (null: at the
/// next start of the app).
DateTime? guestEndsAt(DateTime since, GuestLength length) {
  final duration = length.duration;
  return duration == null ? null : since.add(duration);
}

/// Whether a session stored before the app stopped still runs at this
/// start, at [now]. « Jusqu'à l'arrêt » never does; a timed one does
/// within its time. A clock that went back before its start (more than a
/// minute) ends it: the time it had left cannot be known.
bool guestStillOnAtStart({
  required DateTime since,
  required DateTime? until,
  required DateTime now,
}) {
  if (until == null) return false;
  if (now.isBefore(since.subtract(const Duration(minutes: 1)))) return false;
  return now.isBefore(until);
}

/// Something guest mode puts back as it was at the end: its value is
/// taken at entry ([capture]) and given back at exit ([restore]) when it
/// changed. Values are what Hive stores (lists, maps, strings).
class GuestKeeper {
  const GuestKeeper({
    required this.name,
    required this.capture,
    required this.restore,
  });

  final String name;
  final Object? Function() capture;
  final Future<void> Function(Object? value) restore;
}

class BreezeGuestSession {
  BreezeGuestSession._();

  static const _boxName = 'userNoBackup';
  static const _key = 'breezeGuest';
  static const _lengthKey = 'breezeGuestLength';

  /// When the session ends (null while off, or for « Jusqu'à l'arrêt »).
  static final until = ValueNotifier<DateTime?>(null);

  /// The length chosen last time (« 6 h » at first).
  static final length = ValueNotifier<GuestLength>(GuestLength.sixHours);

  static DateTime Function() clock = DateTime.now;

  /// What is put back at the end (set at start by the app; tests give
  /// their own).
  static List<GuestKeeper> keepers = const [];

  /// Called after a session ended (the page and toasts listen).
  static VoidCallback? onEnded;

  static Map<String, Object?> _snapshot = const {};
  static DateTime? _since;
  static Timer? _timer;
  static AppLifecycleListener? _lifecycle;

  /// Widget tests: nothing written (no file work inside a fake clock).
  @visibleForTesting
  static bool memoryOnly = false;

  static Future<Box?> _box() async {
    if (memoryOnly) return null;
    try {
      return Hive.isBoxOpen(_boxName)
          ? Hive.box(_boxName)
          : await Hive.openBox(_boxName);
    } catch (_) {
      return null;
    }
  }

  /// At app start: the length chosen before, and a session that is still
  /// within its time comes back on. One that ended while the app was
  /// closed puts things back now.
  static Future<void> start() async {
    final box = await _box();
    length.value = GuestLength.parse(box?.get(_lengthKey));
    final raw = box?.get(_key);
    if (raw is! Map) return;
    final since = DateTime.tryParse(raw['since']?.toString() ?? '');
    final end = DateTime.tryParse(raw['until']?.toString() ?? '');
    final snapshot = raw['snapshot'];
    _snapshot = snapshot is Map
        ? {for (final e in snapshot.entries) e.key.toString(): e.value}
        : const {};
    if (since != null &&
        guestStillOnAtStart(since: since, until: end, now: clock())) {
      _since = since;
      until.value = end;
      OndeaGuestMode.active.value = true;
      _arm();
    } else {
      await _finish();
    }
  }

  static Future<void> setLength(GuestLength value) async {
    length.value = value;
    await (await _box())?.put(_lengthKey, value.name);
  }

  /// Starts a session for [chosen] (the last length when not given).
  static Future<void> enter({GuestLength? chosen}) async {
    if (OndeaGuestMode.active.value) return; // Breeze 3.0: not « borrowed »
    final pick = chosen ?? length.value;
    if (chosen != null) await setLength(chosen);
    final now = clock();
    _since = now;
    _snapshot = {
      for (final keeper in keepers) keeper.name: _safeCapture(keeper),
    };
    until.value = guestEndsAt(now, pick);
    // Stored before the switch turns on: a crash right after still ends
    // the session cleanly at the next start.
    await (await _box())?.put(_key, {
      'since': now.toIso8601String(),
      'until': until.value?.toIso8601String(),
      'snapshot': _snapshot,
    });
    OndeaGuestMode.active.value = true;
    _arm();
    logger.log('Guest mode: on');
  }

  /// Ends the session: the music goes on; history, resume point and the
  /// rest go back to what they were at entry.
  static Future<void> exit() async {
    if (!OndeaGuestMode.active.value) return;
    await _finish();
    logger.log('Guest mode: off');
  }

  /// Ends it when its time is over (timer, or the app comes back).
  static Future<void> check() async {
    final end = until.value;
    if (OndeaGuestMode.active.value && end != null && !clock().isBefore(end)) {
      await exit();
    }
  }

  static Future<void> _finish() async {
    _timer?.cancel();
    _timer = null;
    OndeaGuestMode.active.value = false;
    until.value = null;
    _since = null;
    for (final keeper in keepers) {
      if (!_snapshot.containsKey(keeper.name)) continue;
      final before = _snapshot[keeper.name];
      try {
        if ('${_safeCapture(keeper)}' != '$before') {
          await keeper.restore(before);
        }
      } catch (e) {
        logger.log('Guest mode: ${keeper.name} not put back', error: e);
      }
    }
    _snapshot = const {};
    await (await _box())?.delete(_key);
    onEnded?.call();
  }

  static Object? _safeCapture(GuestKeeper keeper) {
    try {
      return keeper.capture();
    } catch (_) {
      return null;
    }
  }

  static void _arm() {
    _timer?.cancel();
    final end = until.value;
    if (end != null) {
      final left = end.difference(clock());
      _timer = Timer(
        left.isNegative ? Duration.zero : left + const Duration(seconds: 1),
        () => unawaited(check()),
      );
    }
    // A phone asleep does not fire timers on time: checked on return.
    try {
      _lifecycle ??= AppLifecycleListener(onResume: () => unawaited(check()));
    } catch (_) {}
  }

  /// When the session started (null when off).
  static DateTime? get since => _since;

  @visibleForTesting
  static Future<void> resetForTests() async {
    _timer?.cancel();
    _timer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    _snapshot = const {};
    _since = null;
    clock = DateTime.now;
    keepers = const [];
    onEnded = null;
    memoryOnly = false;
    until.value = null;
    length.value = GuestLength.sixHours;
    OndeaGuestMode.active.value = false;
  }
}
