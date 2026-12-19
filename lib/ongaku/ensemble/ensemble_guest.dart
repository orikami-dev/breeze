/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: the guest's side of the connection.
/// Joins, learns the host's clock, hands each state on, and when the
/// connection drops tries again quietly for `reconnectFor` (the same Wi-Fi
/// coming back, or the host found again at a new address) before it ends.
///
/// Breeze 3.1 (protocol 2, `handshake.dart`): with the QR code's key, or
/// the ticket worked out at that first join, the guest proves the secret
/// without sending it and believes nothing from a host that has not proved
/// it too; from there every line is signed. So coming back, it follows the
/// real host only, wherever an answer comes from. Without a secret (the
/// host accepted this phone from the nearby list) it comes back to the
/// same address only, and the host is asked again.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/ensemble/clock_sync.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/handshake.dart';
import 'package:musify/ongaku/ensemble/line_channel.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';

typedef EnsembleConnect = Future<Socket> Function(
  String host,
  int port,
  Duration timeout,
);

Future<Socket> _connect(String host, int port, Duration timeout) =>
    Socket.connect(host, port, timeout: timeout);

/// One handshake in flight: the secret this phone says it holds, and its
/// nonce.
class _Handshake {
  _Handshake(this.kind, this.secret) : nonce = ensembleNonce();

  final EnsembleAuthKind kind;
  final String secret;
  final String nonce;

  /// The host proved the secret too.
  bool done = false;
}

class EnsembleGuestClient {
  EnsembleGuestClient({
    required EnsembleJoinTarget target,
    required this.name,
    required this.device,
    this.connect = _connect,
    this.findAgain,
    this.reconnectFor = const Duration(seconds: 20),
    this.retryEvery = const Duration(seconds: 2),
    this.silenceLimit = const Duration(seconds: 12),
    this.pingEvery = const Duration(seconds: 4),
  }) : _target = target; // ignore: prefer_initializing_formals

  EnsembleJoinTarget _target;
  final String name;
  final String device;
  final EnsembleConnect connect;

  /// Looks for the session again (the host may have a new address after a
  /// Wi-Fi change): every address that claims it. Only asked when this
  /// phone holds a ticket: whoever answers must then prove it is the host.
  final Future<List<EnsembleJoinTarget>> Function(String sessionId)? findAgain;

  static const _maxOtherAddresses = 4;
  final Duration reconnectFor;

  /// The pause between two tries (the first comes sooner).
  final Duration retryEvery;

  /// No answer at all for this long: the connection is taken as lost.
  final Duration silenceLimit;
  final Duration pingEvery;

  final state = ValueNotifier<GuestState>(GuestState.idle);
  final hostState = ValueNotifier<StateMessage?>(null);
  final collab = ValueNotifier<List<CollabSummary>>(const []);
  final control = ValueNotifier<bool>(false);
  final clock = ClockSync();

  EnsembleJoinTarget get target => _target;
  String? hostName;

  /// Worked out at a join with the QR code's key; never received.
  String? _ticket;

  /// The session's id, once a host proved the secret with it.
  String? _sessionId;
  _Handshake? _handshake;
  EnsembleLineChannel? _channel;
  Timer? _pingTimer;
  Timer? _silenceTimer;
  bool _leaving = false;
  bool _retrying = false;

  void _event(GuestEvent event) {
    state.value = nextGuestState(state.value, event);
  }

  /// Joins; completes once in, waiting, refused or unreachable.
  Future<void> join() async {
    _leaving = false;
    _event(GuestEvent.join);
    if (!await _open()) _event(GuestEvent.connectionLost);
  }

  Future<bool> _open() async {
    final target = _target;
    Socket socket;
    try {
      socket = await connect(
        target.host,
        target.port,
        const Duration(seconds: 5),
      );
    } catch (_) {
      return false;
    }
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    final channel = EnsembleLineChannel(socket);
    _channel = channel;
    channel.messages.listen((m) => _onMessage(channel, m));
    unawaited(channel.done.then((_) => _onClosed(channel)));
    // The ticket first: the code may have changed since this phone joined.
    final ticket = _ticket;
    final handshake = _handshake = ticket != null
        ? _Handshake(EnsembleAuthKind.ticket, ticket)
        : target.key != null
        ? _Handshake(EnsembleAuthKind.key, target.key!)
        : null;
    channel.send(
      HelloMessage(
        name: name,
        device: device,
        auth: handshake?.kind,
        nonce: handshake?.nonce,
      ),
    );
    _watchSilence();
    return true;
  }

  /// The host's proof. Right: this phone proves the secret in turn and
  /// every later line is signed. Wrong: this is not the host (or the code
  /// changed), nothing more is said to it.
  void _onChallenge(
    EnsembleLineChannel channel,
    _Handshake handshake,
    ChallengeMessage message,
  ) {
    final known = _sessionId;
    final transcript = EnsembleTranscript(
      kind: handshake.kind,
      sessionId: message.sessionId,
      device: device,
      guestNonce: handshake.nonce,
      hostNonce: message.nonce,
    );
    final secret = handshake.secret;
    if ((known != null && known != message.sessionId) ||
        !ensembleSameProof(message.proof, transcript.hostProof(secret))) {
      return _untrusted(channel);
    }
    channel
      ..send(AuthMessage(transcript.guestProof(secret)))
      ..secure(transcript.sessionKey(secret), host: false);
    handshake.done = true;
    _sessionId = message.sessionId;
    if (handshake.kind == EnsembleAuthKind.key) {
      _ticket = transcript.ticket(secret);
    }
  }

  /// The other end did not prove the secret. At a first join the code is
  /// out of date; coming back, it is another attempt that failed.
  void _untrusted(EnsembleLineChannel channel) {
    if (state.value.phase == GuestPhase.reconnecting) {
      unawaited(channel.close());
      return;
    }
    _event(GuestEvent.codeRejected);
    _finish();
  }

  void _watchSilence() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(silenceLimit, () {
      // Waiting for the host's answer may take long: that is not silence.
      if (state.value.phase == GuestPhase.waiting) return _watchSilence();
      unawaited(_channel?.close());
    });
  }

  void _onMessage(EnsembleLineChannel channel, EnsembleMessage message) {
    if (channel != _channel) return;
    _watchSilence();
    final handshake = _handshake;
    if (handshake != null && !handshake.done) {
      // Nothing is believed before the host has proved the secret.
      if (message is ChallengeMessage) {
        return _onChallenge(channel, handshake, message);
      }
      // At a first join a refusal may come first (a Breeze 3.0 host, a
      // phone refused too often). Coming back, only the real host counts.
      final first = state.value.phase == GuestPhase.connecting;
      if (!first || (message is! EndMessage && message is! RefusedMessage)) {
        return _untrusted(channel);
      }
    }
    switch (message) {
      case WaitMessage():
        _event(GuestEvent.waitForHost);
      case WelcomeMessage():
        hostName = message.hostName;
        control.value = message.control;
        collab.value = message.collab;
        _event(GuestEvent.welcomed);
        _startPings();
      case RefusedMessage():
        _event(GuestEvent.refused);
        _finish();
      case EndMessage(:final reason):
        _event(switch (reason) {
          EndReason.hostEnded => GuestEvent.hostEnded,
          EndReason.removed => GuestEvent.removed,
          EndReason.full => GuestEvent.full,
          EndReason.version => GuestEvent.versionMismatch,
        });
        _finish();
      case StateMessage():
        final last = hostState.value;
        if (last == null || message.seq >= last.seq || message.seq == 0) {
          control.value = message.control;
          hostState.value = message;
        }
      case PongMessage():
        final t3 = EnsembleClock.nowUs();
        clock.add(
          ClockSample(
            message.sentUs,
            message.receivedUs,
            message.answeredUs,
            t3,
          ),
        );
        if (clock.ready) _event(GuestEvent.clockReady);
      case CollabListMessage(:final lists):
        collab.value = lists;
      default:
        break;
    }
  }

  void _startPings() {
    _pingTimer?.cancel();
    var burst = 0;
    void ping() => _channel?.send(PingMessage(EnsembleClock.nowUs()));
    ping();
    // A quick burst to learn the clock, then a ping now and then.
    _pingTimer = Timer.periodic(const Duration(milliseconds: 120), (timer) {
      ping();
      if (++burst >= 7) {
        timer.cancel();
        _pingTimer = Timer.periodic(pingEvery, (_) => ping());
      }
    });
  }

  Future<void> _onClosed(EnsembleLineChannel channel) async {
    if (channel != _channel) return;
    _channel = null;
    _pingTimer?.cancel();
    _silenceTimer?.cancel();
    if (_leaving || !state.value.active) return;
    final wasIn = state.value.inSession;
    _event(GuestEvent.connectionLost);
    // One round of tries at a time: an attempt that closes (a phone that is
    // not the host, a ticket no longer known) is not a new loss.
    if (!wasIn || _retrying) return;
    _retrying = true;
    try {
      await _reconnect();
    } finally {
      _retrying = false;
    }
  }

  Future<void> _reconnect() async {
    final deadline = DateTime.now().add(reconnectFor);
    // Where the host was, and other addresses that claim the session.
    final home = _target;
    final others = <EnsembleJoinTarget>[];
    var round = 0;
    while (!_leaving &&
        state.value.phase == GuestPhase.reconnecting &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(
        round == 0 && retryEvery > const Duration(milliseconds: 500)
            ? const Duration(milliseconds: 500)
            : retryEvery,
      );
      if (_leaving || state.value.phase != GuestPhase.reconnecting) return;
      // Every other round, look for the host elsewhere: after a Wi-Fi
      // change its address may be new. Only with a ticket: an answer is a
      // claim, the proof decides, and a wrong one costs one try.
      var attempt = home;
      final session = _sessionId;
      if (round.isOdd &&
          findAgain != null &&
          _ticket != null &&
          session != null) {
        if (others.isEmpty) {
          final found = await findAgain!(session);
          if (_leaving || state.value.phase != GuestPhase.reconnecting) return;
          others.addAll(
            found
                .where((t) => t.host != home.host || t.port != home.port)
                .take(_maxOtherAddresses),
          );
        }
        if (others.isNotEmpty) {
          final found = others.removeAt(0);
          attempt = EnsembleJoinTarget(
            host: found.host,
            port: found.port,
            key: home.key,
            name: home.name,
            sessionId: home.sessionId,
          );
        }
      }
      round++;
      _target = attempt;
      if (await _open()) {
        // The answer decides: welcomed (back in), asked again (waiting) or
        // closed (try again).
        final channel = _channel;
        final outcome = await Future.any([
          channel!.done.then((_) => false),
          _waitFor((s) => s.phase != GuestPhase.reconnecting).then((_) => true),
        ]).timeout(const Duration(seconds: 6), onTimeout: () => false);
        if (outcome) return;
        if (_channel == channel) {
          await channel.close();
        }
      }
    }
    if (!_leaving && state.value.phase == GuestPhase.reconnecting) {
      _event(GuestEvent.gaveUp);
      _finish();
    }
  }

  Future<void> _waitFor(bool Function(GuestState) test) {
    if (test(state.value)) return Future.value();
    final done = Completer<void>();
    void listener() {
      if (test(state.value) && !done.isCompleted) {
        state.removeListener(listener);
        done.complete();
      }
    }

    state.addListener(listener);
    return done.future;
  }

  void _finish() {
    _pingTimer?.cancel();
    _silenceTimer?.cancel();
    final channel = _channel;
    _channel = null;
    unawaited(channel?.close());
  }

  /// Asks the host to play, pause, seek or skip.
  bool command(EnsembleCommand command, {int? positionMs}) {
    if (!control.value) return false;
    return _channel?.send(CommandMessage(command, positionMs: positionMs)) ??
        false;
  }

  bool addToCollab(String listId, EnsembleSong song) =>
      _channel?.send(CollabAddMessage(listId, song)) ?? false;

  Future<void> leave() async {
    _leaving = true;
    _channel?.send(const ByeMessage());
    _event(GuestEvent.leave);
    _finish();
  }
}
