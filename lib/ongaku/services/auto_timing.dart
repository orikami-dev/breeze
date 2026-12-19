/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: how long the car's requests take, in the app's journal.
///
/// Orikami's car "sometimes lags for no apparent reason": each list the
/// car opens, each search and each tap on a row is timed and noted as
///
///     Car timing: children album rows=12 ms=85
///     Car timing: play song:liked rows=1 ms=1430 slow (+3 more, max 120 ms)
///
/// with the KIND of list only (never a title, a search, nor an id that
/// says what is listened to), the number of rows and the time. A scroll
/// asks for many pages: one line per request kind every 10 s at most,
/// the others folded into the next line ("+3 more"); a slow request is
/// noted at once, six per minute at most.
library;

import 'dart:async';

class AutoTiming {
  AutoTiming({
    required void Function(String line) log,
    int Function()? now,
    this.slowMs = 800,
    this.quietMs = 10000,
    this.slowPerMinute = 6,
  }) : _write = log,
       _now = now ?? _monotonic;

  final void Function(String line) _write;
  final int Function() _now;

  /// A request that takes this long or more is "slow".
  final int slowMs;

  /// Least time between two ordinary lines of one request kind.
  final int quietMs;

  /// Most slow lines written in a minute.
  final int slowPerMinute;

  static final Stopwatch _clock = Stopwatch()..start();
  static int _monotonic() => _clock.elapsedMilliseconds;

  final Map<String, _Folded> _byKey = {};
  final List<int> _slowAt = [];

  /// Runs [body] and notes how long it took; [rows] counts what it gave.
  /// A failure is noted with no rows, then thrown again.
  Future<T> measure<T>(
    String request,
    String kind,
    Future<T> Function() body, {
    int? Function(T result)? rows,
  }) async {
    final started = _now();
    try {
      final result = await body();
      int? count;
      try {
        count = rows?.call(result);
      } catch (_) {}
      record(request, kind, rows: count, ms: _now() - started);
      return result;
    } catch (_) {
      record(request, kind, ms: _now() - started, failed: true);
      rethrow;
    }
  }

  /// Notes one request: [request] (children, search, play...) and the
  /// [kind] of what was asked.
  void record(
    String request,
    String kind, {
    int? rows,
    required int ms,
    bool failed = false,
  }) {
    final now = _now();
    final key = '$request $kind';
    final state = _byKey.putIfAbsent(key, _Folded.new);
    final slow = ms >= slowMs;
    var write = state.lastAt == null || now - state.lastAt! >= quietMs;
    if (slow) {
      _slowAt.removeWhere((at) => now - at >= 60000);
      write = _slowAt.length < slowPerMinute;
      if (write) _slowAt.add(now);
    }
    if (!write) {
      state
        ..count += 1
        ..maxMs = ms > state.maxMs ? ms : state.maxMs;
      return;
    }
    final line = StringBuffer('Car timing: $request $kind')
      ..write(rows == null ? '' : ' rows=$rows')
      ..write(' ms=$ms')
      ..write(slow ? ' slow' : '')
      ..write(failed ? ' failed' : '');
    if (state.count > 0) {
      line.write(' (+${state.count} more, max ${state.maxMs} ms)');
    }
    state
      ..lastAt = now
      ..count = 0
      ..maxMs = 0;
    try {
      _write(line.toString());
    } catch (_) {
      // The journal never breaks the car.
    }
  }
}

class _Folded {
  int? lastAt;
  int count = 0;
  int maxMs = 0;
}
