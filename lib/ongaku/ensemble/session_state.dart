/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: the states of a guest, as a pure
/// function of events, so that every case (refused, host gone, Wi-Fi lost
/// and back) ends somewhere calm and predictable.
library;

enum GuestPhase {
  /// Not in a session.
  idle,

  /// Opening the connection to the host.
  connecting,

  /// The host has to accept.
  waiting,

  /// In, learning the host's clock.
  syncing,

  /// Playing along.
  live,

  /// The connection dropped; trying again for a short while, music paused.
  reconnecting,

  /// Over; [GuestState.ending] says why.
  ended,
}

enum GuestEnding {
  /// This phone left.
  left,

  /// The host ended the session.
  hostEnded,

  /// The host said no.
  refused,

  /// The host took this phone out.
  removed,

  /// The session is full.
  full,

  /// The host could not be reached.
  unreachable,

  /// The connection was lost and did not come back.
  lost,

  /// The other phone runs a version of Breeze that speaks differently.
  version,

  /// Breeze 3.1: the QR code used is no longer the session's.
  code,
}

enum GuestEvent {
  join,
  waitForHost,
  welcomed,
  clockReady,
  connectionLost,
  gaveUp,
  refused,
  removed,
  full,
  versionMismatch,
  codeRejected,
  hostEnded,
  leave,
}

class GuestState {
  const GuestState(this.phase, {this.ending});

  static const idle = GuestState(GuestPhase.idle);

  final GuestPhase phase;
  final GuestEnding? ending;

  bool get inSession =>
      phase == GuestPhase.syncing ||
      phase == GuestPhase.live ||
      phase == GuestPhase.reconnecting;

  bool get active => phase != GuestPhase.idle && phase != GuestPhase.ended;

  @override
  bool operator ==(Object other) =>
      other is GuestState && other.phase == phase && other.ending == ending;

  @override
  int get hashCode => Object.hash(phase, ending);

  @override
  String toString() =>
      ending == null ? phase.name : '${phase.name}(${ending!.name})';
}

GuestState _end(GuestEnding why) => GuestState(GuestPhase.ended, ending: why);

/// The next state; an event that makes no sense in a state changes nothing.
GuestState nextGuestState(GuestState state, GuestEvent event) {
  final phase = state.phase;
  if (event == GuestEvent.join) {
    return phase == GuestPhase.idle || phase == GuestPhase.ended
        ? const GuestState(GuestPhase.connecting)
        : state;
  }
  if (!state.active) return state;
  return switch (event) {
    GuestEvent.join => state,
    GuestEvent.leave => _end(GuestEnding.left),
    GuestEvent.refused => _end(GuestEnding.refused),
    GuestEvent.removed => _end(GuestEnding.removed),
    GuestEvent.full => _end(GuestEnding.full),
    GuestEvent.versionMismatch => _end(GuestEnding.version),
    GuestEvent.codeRejected => _end(GuestEnding.code),
    GuestEvent.hostEnded => _end(GuestEnding.hostEnded),
    // Breeze 3.1: a phone the host accepted without the code asks again
    // when it comes back.
    GuestEvent.waitForHost =>
      phase == GuestPhase.connecting || phase == GuestPhase.reconnecting
          ? const GuestState(GuestPhase.waiting)
          : state,
    GuestEvent.welcomed =>
      phase == GuestPhase.connecting ||
              phase == GuestPhase.waiting ||
              phase == GuestPhase.reconnecting
          ? const GuestState(GuestPhase.syncing)
          : state,
    GuestEvent.clockReady =>
      phase == GuestPhase.syncing ? const GuestState(GuestPhase.live) : state,
    GuestEvent.connectionLost => switch (phase) {
      GuestPhase.connecting ||
      GuestPhase.waiting => _end(GuestEnding.unreachable),
      GuestPhase.syncing ||
      GuestPhase.live => const GuestState(GuestPhase.reconnecting),
      _ => state,
    },
    GuestEvent.gaveUp =>
      phase == GuestPhase.reconnecting ? _end(GuestEnding.lost) : state,
  };
}
