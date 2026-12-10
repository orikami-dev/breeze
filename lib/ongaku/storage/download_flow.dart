/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.3 « téléchargements fluides »: what keeps the app smooth while
/// many songs download (a playlist, the favourites, the travel mode, the
/// library downloaded again after the app id change).
///
/// - [DownloadSlots]: a few downloads at once for the whole app, the others
///   wait their turn (first asked, first served);
/// - [CoalescedSave]: the list of downloads is written once every few
///   seconds during a batch, not once (or twice) per song;
/// - [CoalescedValueListenable]: pages listing downloads rebuild at most once
///   every couple of seconds, not at every finished song;
/// - [runCancellableDownload]: a song still waiting when its playlist
///   download is cancelled does not start.
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

/// How many songs download at the same time: 1 on mobile data or with the
/// data saver, 2 while a song plays from the network (the stream keeps the
/// bandwidth it needs), 3 otherwise.
int downloadConcurrency({
  required bool metered,
  required bool dataSaver,
  required bool streamingNow,
}) {
  if (metered || dataSaver) return 1;
  if (streamingNow) return 2;
  return 3;
}

/// A first-come first-served limit on downloads running at once, shared by
/// every way to download (song menu, playlist, selection, travel mode,
/// smart downloads, resume after a restart).
class DownloadSlots {
  DownloadSlots({int Function()? capacity}) : _capacity = capacity ?? (() => 3);

  final int Function() _capacity;
  final Queue<Completer<void>> _waiting = Queue();
  int _running = 0;

  /// The most downloads seen running at once (for tests and logs).
  int peak = 0;

  /// Downloads running now and waiting, for the Stockage page.
  final active = ValueNotifier<({int running, int waiting})>((
    running: 0,
    waiting: 0,
  ));

  /// Called each time the last download ends and none waits.
  final _idleListeners = <VoidCallback>[];

  int get running => _running;
  int get waiting => _waiting.length;
  bool get idle => _running == 0 && _waiting.isEmpty;

  int get capacity {
    try {
      final value = _capacity();
      return value < 1 ? 1 : value;
    } catch (_) {
      return 1;
    }
  }

  void addIdleListener(VoidCallback listener) => _idleListeners.add(listener);

  /// Runs [action] when a slot is free. [stillWanted] is asked once the slot
  /// is given: false skips the action (returns null).
  Future<T?> run<T>(
    Future<T> Function() action, {
    bool Function()? stillWanted,
  }) async {
    if (_running >= capacity || _waiting.isNotEmpty) {
      final turn = Completer<void>();
      _waiting.add(turn);
      _publish();
      await turn.future;
    } else {
      _running++;
      _publish();
    }
    // The slot is ours ([_running] counts it).
    try {
      if (stillWanted != null && !stillWanted()) return null;
      return await action();
    } finally {
      _running--;
      _next();
    }
  }

  void _next() {
    while (_waiting.isNotEmpty && _running < capacity) {
      _running++;
      _waiting.removeFirst().complete();
    }
    _publish();
    if (idle) {
      for (final listener in [..._idleListeners]) {
        try {
          listener();
        } catch (_) {}
      }
    }
  }

  /// The capacity went up (Wi-Fi back, playback stopped): starts waiting
  /// downloads now.
  void capacityChanged() => _next();

  void _publish() {
    if (_running > peak) peak = _running;
    active.value = (running: _running, waiting: _waiting.length);
  }
}

/// Puts [entry] at [index] of [list]'s value without notifying its
/// listeners (data no page shows). False when the list cannot be changed.
bool replaceListItemQuietly(ValueNotifier<List> list, int index, Object entry) {
  try {
    list.value[index] = entry;
    return true;
  } catch (_) {
    return false;
  }
}

const _cancelKey = #breezeDownloadCancelled;

/// Runs [action] (a song download) with [cancelled]: when the song is still
/// waiting for its turn and [cancelled] turns true, it does not start.
Future<T> runCancellableDownload<T>(
  bool Function() cancelled,
  Future<T> Function() action,
) => runZoned(action, zoneValues: {_cancelKey: cancelled});

/// The cancel check of the download started in this zone (never cancelled
/// outside [runCancellableDownload]).
bool Function() downloadCancelCheck() {
  final check = Zone.current[_cancelKey];
  if (check is! bool Function()) return () => false;
  return () {
    try {
      return check();
    } catch (_) {
      return false;
    }
  };
}

/// Writes something big (the list of downloads) at most once every
/// [delay], and at the latest [maxDelay] after the first change, instead of
/// at every change. [flush] writes now (end of a batch, app paused).
class CoalescedSave {
  CoalescedSave(
    this._write, {
    this.delay = const Duration(seconds: 2),
    this.maxDelay = const Duration(seconds: 8),
  });

  final Future<void> Function() _write;
  final Duration delay;
  final Duration maxDelay;

  Timer? _timer;
  DateTime? _firstChange;
  bool _dirty = false;
  Future<void>? _writing;

  /// Writes done (for tests).
  int writes = 0;

  final _afterWrite = <VoidCallback>[];

  /// Called after each write, once the data is on disk.
  void addAfterWriteListener(VoidCallback listener) =>
      _afterWrite.add(listener);

  bool get dirty => _dirty;

  /// Something changed: written soon.
  void schedule() {
    _dirty = true;
    final now = DateTime.now();
    _firstChange ??= now;
    final deadline = _firstChange!.add(maxDelay);
    var wait = delay;
    final left = deadline.difference(now);
    if (left < wait) wait = left.isNegative ? Duration.zero : left;
    _timer?.cancel();
    _timer = Timer(wait, () => unawaited(flush()));
  }

  /// Writes now if something changed.
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final previous = _writing;
    if (previous != null) await previous;
    if (!_dirty) return;
    _dirty = false;
    _firstChange = null;
    final write = () async {
      try {
        await _write();
        writes++;
        for (final listener in [..._afterWrite]) {
          try {
            listener();
          } catch (_) {}
        }
      } catch (_) {
        // Tried again at the next change or flush.
        _dirty = true;
      }
    }();
    _writing = write;
    try {
      await write;
    } finally {
      if (identical(_writing, write)) _writing = null;
    }
  }
}

/// Repeats the changes of [source] at most once every [interval]: the
/// first change at once, the ones after grouped into one at the end of the
/// interval. Its [value] is always the source's current one. Pages that
/// list downloads listen to this instead of the list itself, so a batch of
/// downloads rebuilds them every couple of seconds, not at every song.
class CoalescedValueListenable<T> extends ChangeNotifier
    implements ValueListenable<T> {
  CoalescedValueListenable(
    this.source, {
    this.interval = const Duration(seconds: 2),
  }) {
    source.addListener(_onSource);
  }

  final ValueListenable<T> source;
  final Duration interval;

  Timer? _timer;
  DateTime? _last;

  /// Notifications sent (for tests).
  int notifications = 0;

  @override
  T get value => source.value;

  void _onSource() {
    if (_timer != null) return; // Already grouped with the next one.
    final now = DateTime.now();
    final last = _last;
    final since = last == null ? interval : now.difference(last);
    if (since >= interval || since.isNegative) {
      _emit();
      return;
    }
    // Changed again soon after: one notification at the end of the
    // interval for every change until then.
    _timer = Timer(interval - since, () {
      _timer = null;
      _emit();
    });
  }

  void _emit() {
    _last = DateTime.now();
    notifications++;
    notifyListeners();
  }

  @override
  void dispose() {
    source.removeListener(_onSource);
    _timer?.cancel();
    super.dispose();
  }
}
