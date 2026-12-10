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
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/ensemble/clock_sync.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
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

class EnsembleGuestClient {
  EnsembleGuestClient({
    required EnsembleJoinTarget target,
    required this.name,
    required this.device,
    this.connect = _connect,
    this.findAgain,
    this.reconnectFor = const Duration(seconds: 20),
    this.silenceLimit = const Duration(seconds: 12),
    this.pingEvery = const Duration(seconds: 4),
  }) : _target = target; // ignore: prefer_initializing_formals

  EnsembleJoinTarget _target;
  final String name;
  final String device;
  final EnsembleConnect connect;

  /// Looks for the host again (it may have a new address after a Wi-Fi
  /// change); null when it is not found.
  final Future<EnsembleJoinTarget?> Function()? findAgain;
  final Duration reconnectFor;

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
  String? _ticket;
  EnsembleLineChannel? _channel;
  Timer? _pingTimer;
  Timer? _silenceTimer;
  bool _leaving = false;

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
    channel.send(
      HelloMessage(
        name: name,
        device: device,
        key: target.key,
        ticket: _ticket,
      ),
    );
    _watchSilence();
    return true;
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
    switch (message) {
      case WaitMessage():
        _event(GuestEvent.waitForHost);
      case WelcomeMessage():
        _ticket = message.ticket;
        hostName = message.hostName;
        final session = message.sessionId;
        if (session != null && _target.sessionId == null) {
          _target = EnsembleJoinTarget(
            host: _target.host,
            port: _target.port,
            key: _target.key,
            name: _target.name,
            sessionId: session,
          );
        }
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
    if (!wasIn) return;
    await _reconnect();
  }

  Future<void> _reconnect() async {
    final deadline = DateTime.now().add(reconnectFor);
    var round = 0;
    while (!_leaving &&
        state.value.phase == GuestPhase.reconnecting &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(
        Duration(milliseconds: round == 0 ? 500 : 2000),
      );
      if (_leaving || state.value.phase != GuestPhase.reconnecting) return;
      // Every other round, look for the host again: after a Wi-Fi change
      // its address may be new.
      if (round.isOdd && findAgain != null) {
        final found = await findAgain!();
        if (found != null) {
          _target = EnsembleJoinTarget(
            host: found.host,
            port: found.port,
            key: _target.key,
            name: _target.name,
            sessionId: _target.sessionId,
          );
        }
      }
      round++;
      if (await _open()) {
        // The answer decides: welcomed (back in) or closed (try again).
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
