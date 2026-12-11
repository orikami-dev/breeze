/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: the open Google Cast (CASTV2) protocol, written by hand:
/// a `CastMessage` protocol buffer in a frame of 4 bytes of length, over
/// TLS on port 8009, with JSON payloads. No Google SDK, no Play services:
/// works in both flavours and weighs a few kilobytes.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:musify/ongaku/cast/cast_models.dart';

const nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
const nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
const nsReceiver = 'urn:x-cast:com.google.cast.receiver';
const nsMedia = 'urn:x-cast:com.google.cast.media';

/// Google's Default Media Receiver: plays an audio address with its title
/// and cover, nothing to register.
const defaultMediaReceiverId = 'CC1AD845';

/// Cast messages are 64 KiB at most.
const maxCastMessageBytes = 65536;

class CastMessage {
  const CastMessage({
    required this.sourceId,
    required this.destinationId,
    required this.namespace,
    this.payloadUtf8,
    this.payloadBinary,
  });

  final String sourceId;
  final String destinationId;
  final String namespace;
  final String? payloadUtf8;
  final Uint8List? payloadBinary;

  /// The JSON payload as a map, or null.
  Map<String, dynamic>? get json {
    final text = payloadUtf8;
    if (text == null || text.length > maxCastMessageBytes) return null;
    try {
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value : null;
    } catch (_) {
      return null;
    }
  }
}

void _varint(BytesBuilder b, int value) {
  var v = value;
  while (v >= 0x80) {
    b.addByte((v & 0x7F) | 0x80);
    v >>= 7;
  }
  b.addByte(v);
}

void _string(BytesBuilder b, int field, List<int> bytes) {
  _varint(b, (field << 3) | 2);
  _varint(b, bytes.length);
  b.add(bytes);
}

/// The protocol buffer of [m] (without the frame).
Uint8List encodeCastMessage(CastMessage m) {
  final b = BytesBuilder();
  _varint(b, 1 << 3); // protocol_version = CASTV2_1_0 (0)
  _varint(b, 0);
  _string(b, 2, utf8.encode(m.sourceId));
  _string(b, 3, utf8.encode(m.destinationId));
  _string(b, 4, utf8.encode(m.namespace));
  final binary = m.payloadBinary;
  _varint(b, 5 << 3);
  _varint(b, binary == null ? 0 : 1);
  if (binary == null) {
    _string(b, 6, utf8.encode(m.payloadUtf8 ?? ''));
  } else {
    _string(b, 7, binary);
  }
  return b.toBytes();
}

/// [m] with its 4-byte big-endian length in front.
Uint8List frameCastMessage(CastMessage m) {
  final body = encodeCastMessage(m);
  final out = Uint8List(4 + body.length);
  ByteData.sublistView(out).setUint32(0, body.length);
  out.setRange(4, out.length, body);
  return out;
}

/// Reads one protocol buffer. Null when broken (unknown fields are
/// skipped, as protocol buffers allow).
CastMessage? decodeCastMessage(Uint8List bytes) {
  var pos = 0;
  int varint() {
    var result = 0;
    var shift = 0;
    while (true) {
      if (pos >= bytes.length || shift > 35) {
        throw const FormatException('varint');
      }
      final byte = bytes[pos++];
      result |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) return result;
      shift += 7;
    }
  }

  String? source;
  String? destination;
  String? namespace;
  String? text;
  Uint8List? binary;
  try {
    while (pos < bytes.length) {
      final key = varint();
      final field = key >> 3;
      final wire = key & 7;
      switch (wire) {
        case 0:
          varint();
        case 1:
          pos += 8;
        case 5:
          pos += 4;
        case 2:
          final length = varint();
          if (length < 0 || pos + length > bytes.length) return null;
          final chunk = Uint8List.sublistView(bytes, pos, pos + length);
          pos += length;
          String str() => utf8.decode(chunk, allowMalformed: true);
          switch (field) {
            case 2:
              source = str();
            case 3:
              destination = str();
            case 4:
              namespace = str();
            case 6:
              text = str();
            case 7:
              binary = Uint8List.fromList(chunk);
          }
        default:
          return null;
      }
      if (pos > bytes.length) return null;
    }
  } on FormatException {
    return null;
  }
  if (source == null || destination == null || namespace == null) return null;
  return CastMessage(
    sourceId: source,
    destinationId: destination,
    namespace: namespace,
    payloadUtf8: text,
    payloadBinary: binary,
  );
}

/// Cuts a byte stream into messages. A frame larger than
/// [maxCastMessageBytes] means the stream is not Cast (or hostile):
/// [add] then throws and the connection must close.
class CastFrameReader {
  Uint8List _pending = Uint8List(0);

  List<CastMessage> add(List<int> chunk) {
    _pending = Uint8List(_pending.length + chunk.length)
      ..setAll(0, _pending)
      ..setAll(_pending.length, chunk);
    final out = <CastMessage>[];
    var pos = 0;
    while (_pending.length - pos >= 4) {
      final length = ByteData.sublistView(_pending, pos, pos + 4).getUint32(0);
      if (length > maxCastMessageBytes) {
        throw const FormatException('frame too large');
      }
      if (_pending.length - pos - 4 < length) break;
      final message = decodeCastMessage(
        Uint8List.sublistView(_pending, pos + 4, pos + 4 + length),
      );
      if (message != null) out.add(message);
      pos += 4 + length;
    }
    _pending = pos == 0 ? _pending : Uint8List.fromList(_pending.sublist(pos));
    return out;
  }
}

/// The LOAD payload of the Default Media Receiver.
Map<String, Object?> castLoadPayload(
  CastMedia media, {
  required int requestId,
  Duration startAt = Duration.zero,
  bool autoplay = true,
}) {
  final metadata = <String, Object?>{
    'metadataType': 3, // MusicTrackMediaMetadata
    'title': media.title,
    if (media.artist != null && media.artist!.isNotEmpty)
      'artist': media.artist,
    if (media.album != null && media.album!.isNotEmpty)
      'albumName': media.album,
    if (media.artUrl != null)
      'images': [
        {'url': media.artUrl},
      ],
  };
  return {
    'type': 'LOAD',
    'requestId': requestId,
    'autoplay': autoplay,
    'currentTime': startAt.inMilliseconds / 1000,
    'media': {
      'contentId': media.url,
      'contentUrl': media.url,
      'streamType': media.live ? 'LIVE' : 'BUFFERED',
      'contentType': media.contentType,
      if (media.duration != null && !media.live)
        'duration': media.duration!.inMilliseconds / 1000,
      'metadata': metadata,
    },
  };
}

Duration? _seconds(Object? value) {
  if (value is! num || !value.isFinite || value < 0 || value > 1e7) {
    return null;
  }
  return Duration(milliseconds: (value * 1000).round());
}

double? _level(Object? value) {
  if (value is! num || !value.isFinite) return null;
  return value.toDouble().clamp(0.0, 1.0);
}

/// One entry of a MEDIA_STATUS: the session id and what it means for us.
class CastMediaStatus {
  const CastMediaStatus({required this.mediaSessionId, required this.status});
  final int? mediaSessionId;
  final CastStatus status;
}

/// Reads a MEDIA_STATUS payload. Null when it has no entry (nothing
/// loaded).
CastMediaStatus? parseCastMediaStatus(Map<String, dynamic> json) {
  final list = json['status'];
  if (list is! List || list.isEmpty) return null;
  final entry = list.first;
  if (entry is! Map) return null;
  final player = entry['playerState'];
  final idleReason = entry['idleReason'];
  final state = switch (player) {
    'PLAYING' => CastPlayerState.playing,
    'PAUSED' => CastPlayerState.paused,
    'BUFFERING' => CastPlayerState.buffering,
    'LOADING' => CastPlayerState.loading,
    'IDLE' => switch (idleReason) {
      'FINISHED' => CastPlayerState.finished,
      'ERROR' => CastPlayerState.failed,
      _ => CastPlayerState.idle,
    },
    _ => CastPlayerState.idle,
  };
  final media = entry['media'];
  final volume = entry['volume'];
  final sessionId = entry['mediaSessionId'];
  return CastMediaStatus(
    mediaSessionId: sessionId is int ? sessionId : null,
    status: CastStatus(
      state: state,
      position: _seconds(entry['currentTime']) ?? Duration.zero,
      duration: media is Map ? _seconds(media['duration']) : null,
      volume: volume is Map ? _level(volume['level']) : null,
      muted: volume is Map && volume['muted'] == true,
    ),
  );
}

/// What a RECEIVER_STATUS says: the volume, and the Default Media
/// Receiver's session when it runs.
class CastReceiverStatus {
  const CastReceiverStatus({
    this.volume,
    this.transportId,
    this.sessionId,
    this.otherApp = false,
  });
  final double? volume;
  final String? transportId;
  final String? sessionId;

  /// Another app (YouTube, Netflix...) now runs on the device.
  final bool otherApp;
}

CastReceiverStatus parseCastReceiverStatus(Map<String, dynamic> json) {
  final status = json['status'];
  if (status is! Map) return const CastReceiverStatus();
  final volume = status['volume'];
  final apps = status['applications'];
  String? transport;
  String? session;
  var other = false;
  if (apps is List) {
    for (final app in apps.take(8)) {
      if (app is! Map) continue;
      final id = app['appId'];
      if (id == defaultMediaReceiverId) {
        final t = app['transportId'];
        final s = app['sessionId'];
        if (t is String && t.length <= 128 && s is String && s.length <= 128) {
          transport = t;
          session = s;
        }
      } else if (id is String && app['isIdleScreen'] != true) {
        other = true;
      }
    }
  }
  return CastReceiverStatus(
    volume: volume is Map ? _level(volume['level']) : null,
    transportId: transport,
    sessionId: session,
    otherApp: other,
  );
}
