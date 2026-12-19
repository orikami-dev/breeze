/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: one connection between two phones,
/// carrying one message per line.
///
/// Written for an unfriendly network: a line longer than
/// [maxEnsembleLineBytes] or a flood of messages ends the connection at
/// once (nothing large is ever buffered), broken lines are dropped and too
/// many of them end it too.
///
/// Breeze 3.1: once both phones have proved the session's secret
/// (`secure`), every line is signed and a line with a wrong signature ends
/// the connection.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:musify/ongaku/ensemble/handshake.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

class EnsembleLineChannel {
  EnsembleLineChannel(
    this._socket, {
    this.maxLineBytes = maxEnsembleLineBytes,
    this.burst = 40,
    this.perSecond = 20,
    this.maxBadLines = 10,
  }) {
    _bucket = burst.toDouble();
    _watch.start();
    _subscription = _socket.listen(
      _onData,
      onError: (Object _) => close(),
      onDone: close,
      cancelOnError: true,
    );
  }

  final Socket _socket;
  final int maxLineBytes;

  /// Messages accepted at once, then [perSecond] (a token bucket).
  final int burst;
  final int perSecond;
  final int maxBadLines;

  late final StreamSubscription<Uint8List> _subscription;
  final _messages = StreamController<EnsembleMessage>();
  final _buffer = BytesBuilder();
  final _done = Completer<void>();
  final _watch = Stopwatch();
  late double _bucket;
  int _lastRefillUs = 0;
  int _badLines = 0;
  bool _closed = false;
  EnsembleSeal? _seal;

  /// Every line from now on, both ways, is signed with [key]. Called by
  /// each side right after the last unsigned line of the handshake.
  void secure(List<int> key, {required bool host}) =>
      _seal ??= EnsembleSeal(key, host: host);

  bool get secured => _seal != null;

  /// Why the other phone was cut off, for the log (never its data).
  String? closedBecause;

  InternetAddress get remoteAddress => _socket.remoteAddress;

  Stream<EnsembleMessage> get messages => _messages.stream;

  /// Completes once the connection is closed, by either side.
  Future<void> get done => _done.future;

  bool get isClosed => _closed;

  void _onData(Uint8List data) {
    var start = 0;
    for (var i = 0; i < data.length; i++) {
      if (data[i] != 0x0A) continue;
      if (_buffer.length + (i - start) > maxLineBytes) {
        _cut('line too long');
        return;
      }
      _buffer.add(Uint8List.sublistView(data, start, i));
      start = i + 1;
      final line = _buffer.takeBytes();
      if (!_line(line)) return;
    }
    if (start < data.length) {
      if (_buffer.length + (data.length - start) > maxLineBytes) {
        _cut('line too long');
        return;
      }
      _buffer.add(Uint8List.sublistView(data, start));
    }
  }

  bool _take() {
    final now = _watch.elapsedMicroseconds;
    _bucket += (now - _lastRefillUs) / 1e6 * perSecond;
    if (_bucket > burst) _bucket = burst.toDouble();
    _lastRefillUs = now;
    if (_bucket < 1) return false;
    _bucket -= 1;
    return true;
  }

  /// False when the connection was cut.
  bool _line(Uint8List bytes) {
    if (_closed) return false;
    if (bytes.isEmpty) return true;
    if (!_take()) {
      _cut('too many messages');
      return false;
    }
    EnsembleMessage? message;
    try {
      var text = utf8.decode(bytes);
      final seal = _seal;
      if (seal != null) {
        final opened = seal.open(text);
        if (opened == null) {
          _cut('wrong signature');
          return false;
        }
        text = opened;
      }
      message = EnsembleMessage.parse(text);
    } on FormatException {
      message = null;
    }
    if (message == null) {
      if (++_badLines > maxBadLines) {
        _cut('too many broken messages');
        return false;
      }
      return true;
    }
    _messages.add(message);
    return true;
  }

  void _cut(String reason) {
    closedBecause ??= reason;
    unawaited(close());
  }

  /// Sends [message]; false when the connection is gone.
  bool send(EnsembleMessage message) {
    if (_closed) return false;
    try {
      final text = message.encode();
      _socket.add(utf8.encode('${_seal?.seal(text) ?? text}\n'));
      return true;
    } catch (_) {
      unawaited(close());
      return false;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _buffer.clear();
    try {
      await _subscription.cancel();
    } catch (_) {}
    try {
      await _socket.flush().timeout(const Duration(seconds: 1));
    } catch (_) {}
    _socket.destroy();
    // Not awaited: it waits for a listener that may never come.
    unawaited(_messages.close());
    if (!_done.isCompleted) _done.complete();
  }
}
