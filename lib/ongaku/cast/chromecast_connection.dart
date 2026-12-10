/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: one Google Cast device driven over CASTV2 (TLS, port 8009).
///
/// The phone opens the Default Media Receiver on the device, sends it the
/// song's address on the phone's relay, and follows its MEDIA_STATUS. A
/// Cast device shows a certificate of its own, not one of a public
/// authority, so it cannot be checked like a website's: the phone sends
/// it nothing secret (addresses on the home network, a title, a cover).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/castv2_protocol.dart';

/// The byte pipe to a device, a TLS socket in the app, a fake in tests.
abstract class CastSocket {
  Stream<List<int>> get input;
  void add(List<int> bytes);
  Future<void> close();
}

class _TlsCastSocket implements CastSocket {
  _TlsCastSocket(this._socket);
  final SecureSocket _socket;
  @override
  Stream<List<int>> get input => _socket;
  @override
  void add(List<int> bytes) => _socket.add(bytes);
  @override
  Future<void> close() async {
    try {
      await _socket.close();
    } catch (_) {}
    _socket.destroy();
  }
}

Future<CastSocket> connectCastTls(String host, int port) async {
  final socket = await SecureSocket.connect(
    host,
    port,
    timeout: const Duration(seconds: 8),
    // Cast devices present their own device certificate (see above).
    onBadCertificate: (_) => true,
  );
  return _TlsCastSocket(socket);
}

class CastLoadException implements Exception {
  const CastLoadException(this.reason);
  final String reason;
  @override
  String toString() => 'Cast load failed: $reason';
}

class ChromecastConnection implements CastConnection {
  ChromecastConnection(
    this.device, {
    Future<CastSocket> Function(String host, int port)? connector,
    this.heartbeatEvery = const Duration(seconds: 5),
    this.silenceLimit = const Duration(seconds: 16),
    this.replyTimeout = const Duration(seconds: 12),
  }) : _connector = connector ?? connectCastTls;

  @override
  final CastDevice device;
  final Future<CastSocket> Function(String host, int port) _connector;
  final Duration heartbeatEvery;
  final Duration silenceLimit;
  final Duration replyTimeout;

  final String _senderId = 'sender-breeze-${Random().nextInt(1 << 30)}';
  static const _platform = 'receiver-0';

  CastSocket? _socket;
  StreamSubscription<List<int>>? _input;
  final _reader = CastFrameReader();
  final _statuses = StreamController<CastStatus>.broadcast();
  final _lost = LostSignal();
  Timer? _heartbeat;
  DateTime _lastHeard = DateTime.now();
  int _requestId = 0;
  final _waiting = <int, Completer<Map<String, dynamic>>>{};
  Completer<CastReceiverStatus>? _receiverWaiter;

  String? _transportId;
  String? _sessionId;
  int? _mediaSessionId;
  double? _volume;
  bool _closed = false;

  @override
  Stream<CastStatus> get statuses => _statuses.stream;

  @override
  Future<void> get lost => _lost.future;

  @override
  bool get canSetVolume => true;

  int _nextId() => ++_requestId;

  void _send(String namespace, String destination, Map<String, Object?> body) {
    final socket = _socket;
    if (socket == null || _closed) return;
    try {
      socket.add(
        frameCastMessage(
          CastMessage(
            sourceId: _senderId,
            destinationId: destination,
            namespace: namespace,
            payloadUtf8: jsonEncode(body),
          ),
        ),
      );
    } catch (_) {
      _goneAway();
    }
  }

  @override
  Future<void> connect() async {
    final socket = await _connector(device.host, device.port);
    _socket = socket;
    _input = socket.input.listen(
      _onBytes,
      onError: (Object _) => _goneAway(),
      onDone: _goneAway,
      cancelOnError: true,
    );
    _send(nsConnection, _platform, {
      'type': 'CONNECT',
      'origin': <String, Object?>{},
    });
    _lastHeard = DateTime.now();
    _heartbeat = Timer.periodic(heartbeatEvery, (_) {
      if (DateTime.now().difference(_lastHeard) > silenceLimit) {
        _goneAway();
        return;
      }
      _send(nsHeartbeat, _platform, {'type': 'PING'});
    });
    var status = await _receiverStatus();
    if (status.transportId == null) {
      _send(nsReceiver, _platform, {
        'type': 'LAUNCH',
        'appId': defaultMediaReceiverId,
        'requestId': _nextId(),
      });
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (status.transportId == null) {
        final left = deadline.difference(DateTime.now());
        if (left.isNegative) throw TimeoutException('receiver did not start');
        status = await _receiverStatus(wait: left, ask: false);
      }
    }
    _transportId = status.transportId;
    _sessionId = status.sessionId;
    _volume = status.volume ?? _volume;
    _send(nsConnection, _transportId!, {
      'type': 'CONNECT',
      'origin': <String, Object?>{},
    });
    _send(nsMedia, _transportId!, {
      'type': 'GET_STATUS',
      'requestId': _nextId(),
    });
  }

  /// Waits for the next RECEIVER_STATUS (asking for one when [ask]).
  Future<CastReceiverStatus> _receiverStatus({
    Duration? wait,
    bool ask = true,
  }) {
    final completer = _receiverWaiter = Completer<CastReceiverStatus>();
    if (ask) {
      _send(nsReceiver, _platform, {
        'type': 'GET_STATUS',
        'requestId': _nextId(),
      });
    }
    return completer.future.timeout(wait ?? replyTimeout);
  }

  void _onBytes(List<int> bytes) {
    _lastHeard = DateTime.now();
    final List<CastMessage> messages;
    try {
      messages = _reader.add(bytes);
    } on FormatException {
      _goneAway();
      return;
    }
    for (final message in messages) {
      _onMessage(message);
    }
  }

  void _onMessage(CastMessage message) {
    final json = message.json;
    if (json == null) return;
    final type = json['type'];
    final requestId = json['requestId'];
    switch (message.namespace) {
      case nsHeartbeat:
        if (type == 'PING')
          _send(nsHeartbeat, message.sourceId, {'type': 'PONG'});
      case nsConnection:
        if (type == 'CLOSE' &&
            (message.sourceId == _transportId ||
                message.sourceId == _platform)) {
          _goneAway();
        }
      case nsReceiver:
        if (type != 'RECEIVER_STATUS') return;
        final status = parseCastReceiverStatus(json);
        if (status.volume != null) _volume = status.volume;
        final waiter = _receiverWaiter;
        if (waiter != null && !waiter.isCompleted) {
          _receiverWaiter = null;
          waiter.complete(status);
        }
        if (_transportId != null && status.transportId != _transportId) {
          // Our player was closed on the TV, or another app took over.
          _goneAway();
          return;
        }
        if (status.volume != null && _last != null) {
          _emit(_last!.copyWith(volume: status.volume));
        }
      case nsMedia:
        if (type == 'MEDIA_STATUS') {
          final parsed = parseCastMediaStatus(json);
          if (parsed != null) {
            _mediaSessionId = parsed.mediaSessionId ?? _mediaSessionId;
            final status = parsed.status;
            _emit(
              status.volume == null ? status.copyWith(volume: _volume) : status,
            );
          }
        }
        if (requestId is int) {
          final waiter = _waiting.remove(requestId);
          if (waiter != null && !waiter.isCompleted) waiter.complete(json);
        }
    }
  }

  CastStatus? _last;

  void _emit(CastStatus status) {
    _last = status;
    if (!_statuses.isClosed) _statuses.add(status);
  }

  void _goneAway() {
    if (_lost.fired) return;
    _lost.fire();
    unawaited(_shutdown());
  }

  @override
  Future<void> load(
    CastMedia media, {
    Duration startAt = Duration.zero,
    bool autoplay = true,
  }) async {
    final transport = _transportId;
    if (transport == null) throw const CastLoadException('not connected');
    final id = _nextId();
    final completer = Completer<Map<String, dynamic>>();
    _waiting[id] = completer;
    _send(
      nsMedia,
      transport,
      castLoadPayload(
        media,
        requestId: id,
        startAt: startAt,
        autoplay: autoplay,
      ),
    );
    final Map<String, dynamic> answer;
    try {
      answer = await completer.future.timeout(const Duration(seconds: 25));
    } on TimeoutException {
      _waiting.remove(id);
      throw const CastLoadException('timeout');
    }
    final type = answer['type'];
    if (type != 'MEDIA_STATUS') {
      throw CastLoadException('$type');
    }
  }

  void _media(String type, [Map<String, Object?> extra = const {}]) {
    final transport = _transportId;
    final session = _mediaSessionId;
    if (transport == null || session == null) return;
    _send(nsMedia, transport, {
      'type': type,
      'mediaSessionId': session,
      'requestId': _nextId(),
      ...extra,
    });
  }

  @override
  Future<void> play() async => _media('PLAY');

  @override
  Future<void> pause() async => _media('PAUSE');

  @override
  Future<void> seek(Duration position) async =>
      _media('SEEK', {'currentTime': position.inMilliseconds / 1000});

  @override
  Future<void> setVolume(double level) async {
    _volume = level.clamp(0.0, 1.0);
    _send(nsReceiver, _platform, {
      'type': 'SET_VOLUME',
      'volume': {'level': _volume},
      'requestId': _nextId(),
    });
  }

  @override
  Future<void> close({bool stopReceiver = true}) async {
    if (_closed) return;
    if (stopReceiver && _sessionId != null) {
      _send(nsReceiver, _platform, {
        'type': 'STOP',
        'sessionId': _sessionId,
        'requestId': _nextId(),
      });
    }
    if (_transportId != null) {
      _send(nsConnection, _transportId!, {'type': 'CLOSE'});
    }
    _send(nsConnection, _platform, {'type': 'CLOSE'});
    _lost.fire(); // closing on purpose ends the link too
    await _shutdown();
  }

  Future<void> _shutdown() async {
    if (_closed) return;
    _closed = true;
    _heartbeat?.cancel();
    for (final waiter in _waiting.values) {
      if (!waiter.isCompleted) {
        waiter.completeError(const CastLoadException('closed'));
      }
    }
    _waiting.clear();
    final receiverWaiter = _receiverWaiter;
    if (receiverWaiter != null && !receiverWaiter.isCompleted) {
      receiverWaiter.completeError(const CastLoadException('closed'));
    }
    await _input?.cancel();
    await _socket?.close();
    await _statuses.close();
  }
}
