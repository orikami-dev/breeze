/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: the host's side. Its queue is the
/// session; guests connect over the local network, ask to join (the host
/// accepts or refuses, or they bring the QR code's key), then get what
/// plays and where, and answer clock pings.
///
/// Limits, as for local sync: local network addresses only, a few
/// connections per address, a few waiting requests, a hello within a few
/// seconds, a phone refused three times is not asked about again (nor an
/// address refused six times, under whatever names).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/ensemble/clock_sync.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/line_channel.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

/// A phone in the session, or asking to be.
class EnsembleGuestInfo {
  EnsembleGuestInfo._(this.id, this.name, this.device, this.address);

  /// Local id, for the host's buttons.
  final int id;
  final String name;
  final String device;
  final String address;
}

class EnsembleHost {
  EnsembleHost({
    required this.hostName,
    this.sessionId,
    this.allowLoopback = false,
    this.maxGuests = 10,
    this.maxPending = 3,
    this.helloTimeout = const Duration(seconds: 5),
    this.approvalTimeout = const Duration(seconds: 90),
    bool guestControl = false,
  }) : _guestControl = guestControl; // ignore: prefer_initializing_formals

  String hostName;

  /// Sent in the welcome, so a guest can find this host again.
  final String? sessionId;
  final bool allowLoopback;
  final int maxGuests;
  final int maxPending;
  final Duration helloTimeout;
  final Duration approvalTimeout;

  static const int _maxConnectionsPerAddress = 3;
  static const int _maxRefusals = 3;

  /// Breeze 3.0.3: refusals per address, whatever name the phone gives
  /// itself. The count per phone alone was no limit: a phone that changes
  /// its id at each try asked the host again for ever.
  static const int _maxRefusalsPerAddress = 6;

  ServerSocket? _server;
  String _key = ensembleRandomToken();

  /// The QR code's key: a phone that brings it joins without asking.
  String get key => _key;

  int? get port => _server?.port;

  bool get running => _server != null;

  /// Phones in the session.
  final guests = ValueNotifier<List<EnsembleGuestInfo>>(const []);

  /// Phones waiting for the host's answer.
  final pending = ValueNotifier<List<EnsembleGuestInfo>>(const []);

  bool _guestControl;
  bool get guestControl => _guestControl;
  set guestControl(bool value) {
    if (_guestControl == value) return;
    _guestControl = value;
    final last = _lastState;
    if (last != null) broadcast(_withControl(last));
  }

  /// A guest asked to play, pause, seek or skip (only when allowed).
  void Function(CommandMessage command, EnsembleGuestInfo guest)? onCommand;

  /// A guest adds a song to a collaborative playlist; true when added.
  bool Function(CollabAddMessage add, EnsembleGuestInfo guest)? onCollabAdd;

  /// The collaborative playlists to list to guests.
  List<CollabSummary> Function()? collabLists;

  final Map<int, EnsembleLineChannel> _live = {};
  final Map<int, EnsembleLineChannel> _waiting = {};
  final Map<int, Completer<bool>> _answers = {};
  final Map<int, EnsembleGuestInfo> _infos = {};
  final Map<String, String> _tickets = {}; // device → ticket
  final Map<String, int> _refusals = {}; // device → times refused
  final Map<String, int> _addressRefusals = {}; // address → times refused
  final Set<EnsembleLineChannel> _open = {};
  int _nextId = 1;
  StateMessage? _lastState;

  Future<void> start() async {
    if (_server != null) return;
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    server.listen(
      (socket) => unawaited(_accept(socket)),
      onError: (Object _) {},
    );
  }

  /// Ends the session: every guest is told, then cut off.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close();
    for (final answer in _answers.values) {
      if (!answer.isCompleted) answer.complete(false);
    }
    for (final channel in [..._open]) {
      channel.send(const EndMessage(EndReason.hostEnded));
      await channel.close();
    }
    _open.clear();
    _live.clear();
    _waiting.clear();
    _infos.clear();
    _tickets.clear();
    _refusals.clear();
    _addressRefusals.clear();
    guests.value = const [];
    pending.value = const [];
  }

  /// A new QR code key; the old one stops working (phones already in stay).
  void renewKey() => _key = ensembleRandomToken();

  Future<void> _accept(Socket socket) async {
    final address = socket.remoteAddress;
    if (!isEnsemblePeerAddress(address, loopback: allowLoopback) ||
        _open.length >= maxGuests + maxPending + 2 ||
        _open.where((c) => c.remoteAddress == address).length >=
            _maxConnectionsPerAddress) {
      socket.destroy();
      return;
    }
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    final channel = EnsembleLineChannel(socket);
    _open.add(channel);
    final first = Completer<HelloMessage?>();
    int? id;
    final subscription = channel.messages.listen((message) {
      if (!first.isCompleted) {
        first.complete(message is HelloMessage ? message : null);
        return;
      }
      final guestId = id;
      if (guestId != null && _live.containsKey(guestId)) {
        _onMessage(guestId, channel, message);
      }
    });
    unawaited(
      channel.done.then((_) {
        if (!first.isCompleted) first.complete(null);
        unawaited(subscription.cancel());
        _open.remove(channel);
        final guestId = id;
        if (guestId != null) _drop(guestId);
      }),
    );

    final hello = await first.future.timeout(
      helloTimeout,
      onTimeout: () => null,
    );
    if (hello == null || _server == null) {
      await channel.close();
      return;
    }
    if (hello.version != ensembleProtocolVersion) {
      channel.send(const EndMessage(EndReason.version));
      await channel.close();
      return;
    }
    if ((_refusals[hello.device] ?? 0) >= _maxRefusals) {
      channel.send(const RefusedMessage());
      await channel.close();
      return;
    }

    final guestId = _nextId++;
    id = guestId;
    final info = EnsembleGuestInfo._(
      guestId,
      hello.name,
      hello.device,
      address.address,
    );
    _infos[guestId] = info;

    final known =
        hello.ticket != null && _tickets[hello.device] == hello.ticket;
    final keyed = hello.key != null && hello.key == _key;
    if (!known && !keyed) {
      if ((_addressRefusals[address.address] ?? 0) >= _maxRefusalsPerAddress) {
        channel.send(const RefusedMessage());
        await channel.close();
        return;
      }
      if (_waiting.length >= maxPending) {
        channel.send(const EndMessage(EndReason.full));
        await channel.close();
        return;
      }
      _waiting[guestId] = channel;
      final answer = Completer<bool>();
      _answers[guestId] = answer;
      _publish();
      channel.send(const WaitMessage());
      final accepted = await Future.any([
        answer.future,
        channel.done.then((_) => false),
      ]).timeout(approvalTimeout, onTimeout: () => false);
      _answers.remove(guestId);
      _waiting.remove(guestId);
      _publish();
      if (!accepted || channel.isClosed || _server == null) {
        if (!channel.isClosed) {
          _refusals[hello.device] = (_refusals[hello.device] ?? 0) + 1;
          _addressRefusals[address.address] =
              (_addressRefusals[address.address] ?? 0) + 1;
          channel.send(const RefusedMessage());
          await channel.close();
        }
        return;
      }
    }
    if (_live.length >= maxGuests) {
      channel.send(const EndMessage(EndReason.full));
      await channel.close();
      return;
    }
    // The same phone coming back replaces its old connection.
    for (final entry in [..._live.entries]) {
      if (_infos[entry.key]?.device == hello.device) {
        _live.remove(entry.key);
        unawaited(entry.value.close());
      }
    }
    final ticket = _tickets[hello.device] ??= ensembleRandomToken();
    _live[guestId] = channel;
    _publish();
    channel.send(
      WelcomeMessage(
        ticket: ticket,
        hostName: hostName,
        control: _guestControl,
        collab: collabLists?.call() ?? const [],
        sessionId: sessionId,
      ),
    );
    final last = _lastState;
    if (last != null) channel.send(_withControl(last));
  }

  void _onMessage(
    int guestId,
    EnsembleLineChannel channel,
    EnsembleMessage message,
  ) {
    final info = _infos[guestId];
    if (info == null) return;
    switch (message) {
      case PingMessage(:final sentUs):
        final received = EnsembleClock.nowUs();
        channel.send(PongMessage(sentUs, received, EnsembleClock.nowUs()));
      case CommandMessage():
        if (_guestControl) onCommand?.call(message, info);
      case CollabAddMessage():
        final added = onCollabAdd?.call(message, info) ?? false;
        if (added) broadcastCollab();
      case ByeMessage():
        unawaited(channel.close());
      default:
        break;
    }
  }

  void _drop(int guestId) {
    final wasLive = _live.remove(guestId) != null;
    _waiting.remove(guestId);
    final answer = _answers.remove(guestId);
    if (answer != null && !answer.isCompleted) answer.complete(false);
    _infos.remove(guestId);
    if (wasLive || answer != null) _publish();
  }

  void _publish() {
    guests.value = [for (final id in _live.keys) ?_infos[id]];
    pending.value = [for (final id in _waiting.keys) ?_infos[id]];
  }

  /// The host's answer to a waiting phone.
  void answer(int guestId, {required bool accept}) {
    final completer = _answers[guestId];
    if (completer != null && !completer.isCompleted) {
      completer.complete(accept);
    }
  }

  /// Takes a phone out of the session; it may not come back with its
  /// ticket (it can still ask again).
  Future<void> remove(int guestId) async {
    final channel = _live[guestId];
    final info = _infos[guestId];
    if (info != null) _tickets.remove(info.device);
    if (channel == null) return;
    channel.send(const EndMessage(EndReason.removed));
    await channel.close();
  }

  StateMessage _withControl(StateMessage state) => StateMessage(
    seq: state.seq,
    song: state.song,
    playing: state.playing,
    positionMs: state.positionMs,
    atUs: state.atUs,
    rate: state.rate,
    next: state.next,
    control: _guestControl,
  );

  /// Sends what plays to every guest (and to the ones that join later).
  void broadcast(StateMessage state) {
    final message = _withControl(state);
    _lastState = message;
    for (final channel in _live.values) {
      channel.send(message);
    }
  }

  void broadcastCollab() {
    final lists = collabLists?.call() ?? const [];
    for (final channel in _live.values) {
      channel.send(CollabListMessage(lists));
    }
  }
}
