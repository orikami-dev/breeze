/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: just enough multicast DNS (RFC 6762/6763) to find Google
/// Cast devices: one question for `_googlecast._tcp.local`, and a careful
/// reader of the answers (PTR, SRV, TXT, A). Packets come from anyone on
/// the network: every length and pointer is checked.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/dlna_protocol.dart' show isLanIPv4;

const mdnsAddress = '224.0.0.251';
const mdnsPort = 5353;
const googleCastService = '_googlecast._tcp.local';

const _typeA = 1;
const _typePtr = 12;
const _typeTxt = 16;
const _typeSrv = 33;

/// The question, asked from an ordinary port: devices then answer the
/// phone directly (RFC 6762 §6.7), no multicast reception needed. The QU
/// bit asks for a unicast answer as well.
Uint8List buildMdnsQuery([String name = googleCastService]) {
  final b = BytesBuilder()
    ..add([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]); // id, flags, 1 question
  for (final label in name.split('.')) {
    final bytes = utf8.encode(label);
    b
      ..addByte(bytes.length)
      ..add(bytes);
  }
  b.add([0, 0, _typePtr, 0x80, 0x01]); // end, PTR, QU + IN
  return b.toBytes();
}

class MdnsRecord {
  MdnsRecord(this.name, this.type, this.data);
  final String name;
  final int type;

  /// PTR: target name. SRV: (port, target). TXT: map. A: dotted address.
  final Object data;
}

class _Reader {
  _Reader(this.bytes);
  final Uint8List bytes;
  int offset = 0;

  int u8() {
    if (offset + 1 > bytes.length) throw const FormatException('short');
    return bytes[offset++];
  }

  int u16() => (u8() << 8) | u8();

  int u32() => (u16() << 16) | u16();

  /// A name at the current offset, following compression pointers (at
  /// most 16, never forward loops, 255 characters).
  String name() {
    final labels = <String>[];
    var pos = offset;
    var jumped = false;
    var jumps = 0;
    var length = 0;
    while (true) {
      if (pos >= bytes.length) throw const FormatException('name');
      final len = bytes[pos];
      if (len == 0) {
        pos++;
        break;
      }
      if (len & 0xC0 == 0xC0) {
        if (pos + 1 >= bytes.length) throw const FormatException('pointer');
        final target = ((len & 0x3F) << 8) | bytes[pos + 1];
        if (++jumps > 16 || target >= pos) {
          throw const FormatException('pointer loop');
        }
        if (!jumped) offset = pos + 2;
        jumped = true;
        pos = target;
        continue;
      }
      if (len & 0xC0 != 0) throw const FormatException('label');
      if (pos + 1 + len > bytes.length) throw const FormatException('label');
      length += len + 1;
      if (length > 255) throw const FormatException('long name');
      labels.add(
        utf8.decode(
          bytes.sublist(pos + 1, pos + 1 + len),
          allowMalformed: true,
        ),
      );
      pos += 1 + len;
    }
    if (!jumped) offset = pos;
    return labels.join('.');
  }
}

/// The records of an mDNS answer, or an empty list when it is not one
/// (a question, a broken or hostile packet).
List<MdnsRecord> parseMdnsPacket(Uint8List bytes) {
  if (bytes.length < 12 || bytes.length > 9000) return const [];
  final r = _Reader(bytes);
  final records = <MdnsRecord>[];
  try {
    r.u16(); // id
    final flags = r.u16();
    if (flags & 0x8000 == 0) return const []; // a question, not an answer
    final questions = r.u16();
    final total = r.u16() + r.u16() + r.u16();
    if (questions > 32 || total > 128) return const [];
    for (var i = 0; i < questions; i++) {
      r
        ..name()
        ..u16()
        ..u16();
    }
    for (var i = 0; i < total; i++) {
      final name = r.name();
      final type = r.u16();
      r
        ..u16() // class
        ..u32(); // ttl
      final length = r.u16();
      final end = r.offset + length;
      if (end > bytes.length) break;
      Object? data;
      switch (type) {
        case _typePtr:
          data = r.name();
        case _typeSrv:
          r
            ..u16()
            ..u16();
          final port = r.u16();
          data = (port: port, target: r.name());
        case _typeTxt:
          final map = <String, String>{};
          var pos = r.offset;
          while (pos < end) {
            final len = bytes[pos];
            if (pos + 1 + len > end) break;
            final entry = utf8.decode(
              bytes.sublist(pos + 1, pos + 1 + len),
              allowMalformed: true,
            );
            final eq = entry.indexOf('=');
            if (eq > 0) {
              map.putIfAbsent(
                entry.substring(0, eq).toLowerCase(),
                () => entry.substring(eq + 1),
              );
            }
            pos += 1 + len;
          }
          data = map;
        case _typeA:
          if (length == 4) {
            data = bytes.sublist(r.offset, end).join('.');
          }
      }
      r.offset = end;
      if (data != null) records.add(MdnsRecord(name, type, data));
    }
  } on FormatException {
    // Keep what was read before the damage.
  } on RangeError {
    // Same.
  }
  return records;
}

String _clean(String value, {int max = 60}) {
  final text = value
      .replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length <= max ? text : '${text.substring(0, max - 1)}…';
}

/// The Google Cast devices of one mDNS answer received from [senderHost].
/// The address is the A record's when it is on the home network, else
/// the sender's.
List<CastDevice> castDevicesFromRecords(
  List<MdnsRecord> records,
  String senderHost,
) {
  final instances = records
      .where(
        (r) =>
            r.type == _typePtr &&
            r.name.toLowerCase() == googleCastService &&
            r.data is String,
      )
      .map((r) => r.data as String)
      .toSet();
  // Some devices answer with SRV/TXT only (no PTR): take those too.
  for (final r in records) {
    if ((r.type == _typeSrv || r.type == _typeTxt) &&
        r.name.toLowerCase().endsWith('.$googleCastService')) {
      instances.add(r.name);
    }
  }
  final devices = <CastDevice>[];
  for (final instance in instances.take(16)) {
    final lower = instance.toLowerCase();
    MdnsRecord? find(int type, String name) => records
        .where((r) => r.type == type && r.name.toLowerCase() == name)
        .firstOrNull;
    final srv = find(_typeSrv, lower)?.data as ({int port, String target})?;
    final txt = (find(_typeTxt, lower)?.data as Map<String, String>?) ?? {};
    final a = srv == null
        ? null
        : find(_typeA, srv.target.toLowerCase())?.data as String?;
    final host = a != null && isLanIPv4(a) ? a : senderHost;
    if (!isLanIPv4(host)) continue;
    final port = srv?.port ?? 8009;
    if (port <= 0 || port > 65535) continue;
    final rawId = (txt['id'] ?? instance).replaceAll(
      RegExp('[^A-Za-z0-9_-]'),
      '',
    );
    if (rawId.isEmpty) continue;
    final model = _clean(txt['md'] ?? '');
    var name = _clean(txt['fn'] ?? '');
    if (name.isEmpty) {
      name = _clean(instance.split('._googlecast').first);
    }
    if (name.isEmpty) continue;
    final caps = int.tryParse(txt['ca'] ?? '');
    final type = model.toLowerCase().contains('group')
        ? CastDeviceType.group
        : (caps != null
              ? caps & 1 == 1
              : RegExp('chromecast|tv', caseSensitive: false).hasMatch(model))
        ? CastDeviceType.tv
        : CastDeviceType.speaker;
    devices.add(
      CastDevice(
        id: 'cc:${rawId.length > 64 ? rawId.substring(0, 64) : rawId}',
        name: name,
        kind: CastKind.chromecast,
        type: type,
        host: host,
        port: port,
        model: model.isEmpty ? null : model,
      ),
    );
  }
  return devices;
}
