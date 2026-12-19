/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: finding sessions nearby.
///
/// A guest broadcasts a short question on the local network; each host
/// answers with its name, port and session id. As for local sync
/// (test/local_sync/discovery_spoofing_test.dart), answers are read as
/// hostile: size, address (local network only), every field checked, at
/// most a few per address and `maxSessions` in all. An answer only shows a
/// session in the list: joining still needs the host's approval, and a
/// guest that comes back only follows a host that proves the ticket.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

const ensembleDiscoveryPort = 53532;
const _question = 'BREEZE_ENSEMBLE_FIND_1';
const _answer = 'BREEZE_ENSEMBLE_1';
const _maxDatagram = 512;

/// A session found nearby.
class NearbySession {
  const NearbySession({
    required this.host,
    required this.port,
    required this.name,
    required this.sessionId,
    required this.guests,
  });

  final String host;
  final int port;
  final String name;
  final String sessionId;
  final int guests;

  EnsembleJoinTarget get target => EnsembleJoinTarget(
    host: host,
    port: port,
    name: name,
    sessionId: sessionId,
  );
}

/// The host's answer, with `;` taken out of the name.
String ensembleDiscoveryAnswer({
  required String name,
  required int port,
  required String sessionId,
  required int guests,
}) {
  final safe = ensembleText(name.replaceAll(';', ' '), max: 40) ?? '';
  return '$_answer;$safe;$port;$sessionId;$guests';
}

/// Reads an answer; null unless every field is what a host sends.
NearbySession? parseEnsembleAnswer(String host, List<int> data) {
  if (data.length > _maxDatagram) return null;
  String text;
  try {
    text = utf8.decode(data);
  } on FormatException {
    return null;
  }
  final parts = text.split(';');
  if (parts.length != 5 || parts[0] != _answer) return null;
  final port = int.tryParse(parts[2]);
  final guests = int.tryParse(parts[4]);
  if (port == null || port < 1024 || port > 65535) return null;
  if (guests == null || guests < 0 || guests > 100) return null;
  if (!isEnsembleToken(parts[3])) return null;
  final name = ensembleText(parts[1], max: 40);
  if (name == null) return null;
  return NearbySession(
    host: host,
    port: port,
    name: name,
    sessionId: parts[3],
    guests: guests,
  );
}

/// The host's answering side, on [ensembleDiscoveryPort].
class EnsembleResponder {
  EnsembleResponder({
    required this.answer,
    this.port = ensembleDiscoveryPort,
    this.allowLoopback = false,
  });

  /// The current answer (name and guest count change).
  final String Function() answer;
  final int port;
  final bool allowLoopback;

  RawDatagramSocket? _socket;
  int _windowStartMs = 0;
  int _answersInWindow = 0;
  final Stopwatch _watch = Stopwatch()..start();

  /// Answers at most this many questions a second, in all.
  static const int maxAnswersPerSecond = 20;

  bool get listening => _socket != null;

  /// The port really bound (tests bind port 0).
  int? get boundPort => _socket?.port;

  Future<void> start() async {
    if (_socket != null) return;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
      );
      _socket = socket;
      socket.listen(_onEvent);
    } on SocketException catch (e) {
      // Another app holds the port: the QR code still works.
      logger.log('Ensemble: discovery port $port unavailable: $e');
    }
  }

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = _socket?.receive();
    if (datagram == null) return;
    if (datagram.data.length > 64) return;
    if (!isEnsemblePeerAddress(datagram.address, loopback: allowLoopback)) {
      return;
    }
    if (ascii.decode(datagram.data, allowInvalid: true) != _question) return;
    final now = _watch.elapsedMilliseconds;
    if (now - _windowStartMs >= 1000) {
      _windowStartMs = now;
      _answersInWindow = 0;
    }
    if (++_answersInWindow > maxAnswersPerSecond) return;
    try {
      _socket?.send(utf8.encode(answer()), datagram.address, datagram.port);
    } catch (_) {}
  }

  void stop() {
    _socket?.close();
    _socket = null;
  }
}

/// Asks the local network for sessions for [duration].
Future<List<NearbySession>> findNearbySessions({
  Duration duration = const Duration(seconds: 2),
  void Function(List<NearbySession> found)? onFound,
  List<InternetAddress>? targets,
  int port = ensembleDiscoveryPort,
  bool allowLoopback = false,
  int maxSessions = 24,
}) async {
  final found = <NearbySession>[];
  RawDatagramSocket? socket;
  StreamSubscription<RawSocketEvent>? subscription;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)
      ..broadcastEnabled = true;
    subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket?.receive();
      if (datagram == null) return;
      if (!isEnsemblePeerAddress(datagram.address, loopback: allowLoopback)) {
        return;
      }
      final session = parseEnsembleAnswer(
        datagram.address.address,
        datagram.data,
      );
      if (session == null) return;
      // Breeze 3.1: one answer per address and session. The session's id
      // is public: another phone may claim it, and must not hide the host.
      if (found.any(
        (s) => s.sessionId == session.sessionId && s.host == session.host,
      )) {
        return;
      }
      if (found.length >= maxSessions) return;
      if (found.where((s) => s.host == session.host).length >= 2) return;
      found.add(session);
      onFound?.call(List.unmodifiable(found));
    });
    final payload = ascii.encode(_question);
    for (final address in targets ?? await _broadcastAddresses()) {
      try {
        socket.send(payload, address, port);
      } catch (_) {}
    }
    await Future<void>.delayed(duration ~/ 2);
    // Once more: a broadcast may be lost on Wi-Fi.
    for (final address in targets ?? await _broadcastAddresses()) {
      try {
        socket.send(payload, address, port);
      } catch (_) {}
    }
    await Future<void>.delayed(duration ~/ 2);
  } catch (e) {
    logger.log('Ensemble: discovery failed: $e');
  } finally {
    await subscription?.cancel();
    socket?.close();
  }
  return found;
}

/// The limited broadcast plus each interface's /24 broadcast.
Future<List<InternetAddress>> _broadcastAddresses() async {
  final addresses = <String>{'255.255.255.255'};
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.isLoopback) continue;
        final parts = address.address.split('.');
        if (parts.length == 4) {
          addresses.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
    }
  } catch (_) {}
  return addresses.map(InternetAddress.new).toList();
}
