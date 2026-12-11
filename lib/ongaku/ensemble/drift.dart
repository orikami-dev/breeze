/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: how a guest stays on the host's beat.
///
/// Small gaps are closed by playing a few per cent faster or slower for a
/// few seconds (nobody hears a 3 % change); large ones by a seek, at most
/// every few seconds, aimed a little ahead to make up for the time the
/// player takes to start again (learnt from the previous seeks).
library;

enum DriftKind { none, rate, seek }

class DriftAction {
  const DriftAction.none(this.rate) : kind = DriftKind.none, seekToMs = null;
  const DriftAction.rate(this.rate) : kind = DriftKind.rate, seekToMs = null;
  const DriftAction.seek(this.seekToMs, this.rate) : kind = DriftKind.seek;

  final DriftKind kind;

  /// The speed to play at from now on.
  final double rate;

  /// Where to seek, for [DriftKind.seek].
  final int? seekToMs;

  @override
  String toString() => switch (kind) {
    DriftKind.none => 'none($rate)',
    DriftKind.rate => 'rate($rate)',
    DriftKind.seek => 'seek($seekToMs)',
  };
}

class DriftController {
  DriftController({
    this.enterNudgeMs = 35,
    this.leaveNudgeMs = 12,
    this.seekBeyondMs = 700,
    this.maxNudge = 0.04,
    this.correctionWindowMs = 4000,
    this.seekCooldownMs = 2500,
  });

  /// A gap above this starts a rate nudge.
  final int enterNudgeMs;

  /// A nudge stops once the gap is below this.
  final int leaveNudgeMs;

  /// A gap above this is closed by a seek.
  final int seekBeyondMs;

  /// At most ±4 % of speed.
  final double maxNudge;

  /// A nudge aims to close the gap in about this long.
  final int correctionWindowMs;

  /// Two seeks are at least this far apart.
  final int seekCooldownMs;

  bool _nudging = false;
  int? _lastSeekAtMs;

  /// How late the player lands after a seek, learnt from the last ones.
  double seekLeadMs = 150;

  bool get nudging => _nudging;

  void reset() {
    _nudging = false;
    _lastSeekAtMs = null;
  }

  /// [driftMs] is this phone's position minus the host's (positive: ahead).
  DriftAction decide({
    required double driftMs,
    required int expectedMs,
    required int nowMs,
    double hostRate = 1,
  }) {
    final gap = driftMs.abs();
    final last = _lastSeekAtMs;
    final cooling = last != null && nowMs - last < seekCooldownMs;
    if (gap > seekBeyondMs && !cooling) {
      _lastSeekAtMs = nowMs;
      _nudging = false;
      final target = expectedMs + seekLeadMs * hostRate;
      return DriftAction.seek(target < 0 ? 0 : target.round(), hostRate);
    }
    if (_nudging ? gap < leaveNudgeMs : gap < enterNudgeMs) {
      _nudging = false;
      return DriftAction.none(hostRate);
    }
    _nudging = true;
    var factor = 1 - driftMs / correctionWindowMs;
    if (factor > 1 + maxNudge) factor = 1 + maxNudge;
    if (factor < 1 - maxNudge) factor = 1 - maxNudge;
    return DriftAction.rate(hostRate * factor);
  }

  /// After a seek has settled, [residualMs] is the drift seen (negative:
  /// still behind): the next seeks aim further ahead, or less far.
  void noteSeekResidual(double residualMs) {
    final next = seekLeadMs - residualMs * 0.6;
    seekLeadMs = next.clamp(0, 1500).toDouble();
  }
}
