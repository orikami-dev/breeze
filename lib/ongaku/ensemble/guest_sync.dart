/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: a guest's player following the host.
///
/// `onState` follows what the host does (song, play, pause, seek); `tick`,
/// four times a second, compares this phone's position with the host's
/// (through the clock offset) and lets [DriftController] nudge the speed
/// or seek. The listener's own pause on a guest is respected: it stays
/// paused here until the host changes song (or, when the host lets guests
/// control, it pauses everyone).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/ensemble/clock_sync.dart';
import 'package:musify/ongaku/ensemble/drift.dart';
import 'package:musify/ongaku/ensemble/ensemble_player.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

class GuestSync {
  GuestSync({
    required this.player,
    required this.clock,
    int Function()? nowUs,
    this.latencyMs = 0,
  }) : _nowUs = nowUs ?? EnsembleClock.nowUs;

  final EnsemblePlayer player;
  final ClockSync clock;
  final int Function() _nowUs;

  /// How much later this phone's sound comes out (Bluetooth): it plays that
  /// much ahead.
  int latencyMs;

  final drift = DriftController();

  /// The host's song when this phone cannot play it.
  final unplayable = ValueNotifier<EnsembleSong?>(null);

  /// The last measured gap, in ms (positive: ahead); null when not playing.
  final lastDriftMs = ValueNotifier<double?>(null);

  /// The listener paused this phone.
  final heldLocally = ValueNotifier<bool>(false);

  /// When the host lets guests control: a play or pause made on this phone
  /// goes to the host instead.
  void Function(EnsembleCommand command)? forward;
  bool control = false;

  StateMessage? _state;
  String? _songOfHold;
  int _ourChangeAtMs = -1 << 40;
  int? _residualAtMs;
  bool _busy = false;
  double _rate = 1;

  int get _nowMs => _nowUs() ~/ 1000;

  StateMessage? get state => _state;

  String? get _currentId => player.currentSong?['ytid']?.toString();

  Future<void> onState(StateMessage state) async {
    final previous = _state;
    _state = state;
    final song = state.song;
    if (song == null) {
      unplayable.value = null;
      if (player.playing) await _ours(player.pause);
      return;
    }
    if (!song.playable) {
      unplayable.value = song;
      if (player.playing) await _ours(player.pause);
      return;
    }
    unplayable.value = null;
    if (_songOfHold != null && _songOfHold != song.id) resume();
    if (heldLocally.value) return;

    if (_currentId != song.id) {
      if (previous?.song?.id == song.id && _busy) return; // loading it
      await _load(state);
      return;
    }
    if (state.playing && !player.playing) {
      await _ours(player.play);
    } else if (!state.playing && player.playing) {
      await _ours(player.pause);
    }
    if (!state.playing) {
      final gap = (player.position.inMilliseconds - state.positionMs).abs();
      if (gap > 250) {
        await _ours(
          () => player.seek(Duration(milliseconds: state.positionMs)),
        );
      }
    }
  }

  Future<void> _load(StateMessage state) async {
    _busy = true;
    drift.reset();
    try {
      await _ours(
        () => player.playQueue([
          state.song!.toSongMap(),
          for (final next in state.next)
            if (next.playable) next.toSongMap(),
        ]),
      );
      if (!state.playing) await _ours(player.pause);
    } finally {
      _busy = false;
    }
  }

  Future<void> _ours(Future<void> Function() action) async {
    _ourChangeAtMs = _nowMs;
    await action();
    _ourChangeAtMs = _nowMs;
  }

  /// Back in step after a local pause.
  void resume() {
    _songOfHold = null;
    heldLocally.value = false;
    final state = _state;
    if (state != null) unawaited(onState(state));
  }

  /// One look at the gap; called about four times a second.
  Future<void> tick() async {
    final state = _state;
    final song = state?.song;
    if (state == null || song == null || !song.playable || _busy) {
      lastDriftMs.value = null;
      return;
    }
    if (heldLocally.value || _currentId != song.id || !clock.ready) return;
    final now = _nowMs;
    final settled = now - _ourChangeAtMs > 1500;

    // A play or pause the listener made here.
    if (settled && player.ready && player.playing != state.playing) {
      if (control && forward != null) {
        forward!(player.playing ? EnsembleCommand.play : EnsembleCommand.pause);
        _ourChangeAtMs = now;
      } else if (!player.playing) {
        _songOfHold = song.id;
        heldLocally.value = true;
        lastDriftMs.value = null;
        await _setRate(state.rate);
      } else {
        await _ours(player.pause);
      }
      return;
    }
    if (!state.playing || !player.playing || !player.ready) {
      lastDriftMs.value = null;
      return;
    }

    final expected = expectedPositionMs(
      positionMs: state.positionMs,
      atHostUs: state.atUs,
      hostNowUs: clock.toHostUs(_nowUs()),
      playing: true,
      rate: state.rate,
    );
    final target = expected + latencyMs;
    final gap = (player.position.inMilliseconds - target).toDouble();
    lastDriftMs.value = gap;

    final residualAt = _residualAtMs;
    if (residualAt != null && now >= residualAt) {
      _residualAtMs = null;
      drift.noteSeekResidual(gap);
    }

    final action = drift.decide(
      driftMs: gap,
      expectedMs: target,
      nowMs: now,
      hostRate: state.rate,
    );
    switch (action.kind) {
      case DriftKind.seek:
        await _setRate(state.rate);
        await _ours(
          () => player.seek(Duration(milliseconds: action.seekToMs!)),
        );
        _residualAtMs = _nowMs + 1500;
      case DriftKind.rate:
      case DriftKind.none:
        await _setRate(action.rate);
    }
  }

  Future<void> _setRate(double rate) async {
    if ((rate - _rate).abs() < 0.002 && (player.speed - rate).abs() < 0.002) {
      return;
    }
    _rate = rate;
    await player.setSpeed(rate);
  }
}
