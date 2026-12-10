/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: the messages two phones exchange.
///
/// One JSON object per line over a TCP connection on the local network.
/// Every message from the other phone is read as hostile: one line is at
/// most [maxEnsembleLineBytes], every field is checked and cut, an unknown
/// or broken message is dropped. Only what a guest needs travels: a song's
/// id, name, artist and https cover, and positions. Never a file, a path,
/// the library or an account.
library;

import 'dart:convert';

import 'package:musify/ongaku/reseau/net_guards.dart';

const ensembleProtocolVersion = 1;

/// The longest line either side accepts.
const maxEnsembleLineBytes = 16 * 1024;

/// Songs of the host's queue sent ahead (so the guest can prepare them).
const maxEnsembleNextSongs = 5;

/// Collaborative playlists listed to a guest.
const maxEnsembleCollabLists = 20;

final _youtubeId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _token = RegExp(r'^[A-Za-z0-9_-]{16,64}$');
final _deviceId = RegExp(r'^[^\x00-\x20:|;\x7f]{1,128}$');
final _listId = RegExp(r'^[A-Za-z0-9_.-]{1,80}$');
final _unsafe = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);

bool isYoutubeVideoId(Object? id) => id is String && _youtubeId.hasMatch(id);

bool isEnsembleToken(Object? value) =>
    value is String && _token.hasMatch(value);

bool isEnsembleDeviceId(Object? value) =>
    value is String && _deviceId.hasMatch(value);

bool isEnsembleListId(Object? value) =>
    value is String && _listId.hasMatch(value);

/// Text from the other phone made safe to show: no control or direction
/// characters, at most [max] characters. Null when nothing is left.
String? ensembleText(Object? raw, {int max = 120}) {
  if (raw is! String) return null;
  final cleaned = raw.replaceAll(_unsafe, '').trim();
  if (cleaned.isEmpty) return null;
  final runes = cleaned.runes;
  if (runes.length <= max) return cleaned;
  return String.fromCharCodes(runes.take(max)).trimRight();
}

int? _int(Object? raw, {required int min, required int max}) {
  if (raw is! num || !raw.isFinite) return null;
  final value = raw.round();
  if (value < min || value > max) return null;
  return value;
}

/// A song as the session knows it.
class EnsembleSong {
  const EnsembleSong({
    required this.id,
    required this.title,
    this.artist = '',
    this.image,
    this.durationSec,
  });

  /// Musify's `ytid`. A guest can only play YouTube songs; a phone file, a
  /// server's or another source's song (`local:`, `src:`) is only shown.
  final String id;
  final String title;
  final String artist;
  final String? image;
  final int? durationSec;

  bool get playable => isYoutubeVideoId(id);

  static const _maxIdLength = 200;

  /// From Musify's song map, on the host. Null when it has no id.
  static EnsembleSong? fromSongMap(Map song) {
    final id = song['ytid'];
    if (id is! String || id.isEmpty || id.length > _maxIdLength) return null;
    return EnsembleSong(
      id: id,
      title: ensembleText(song['title'], max: 200) ?? '',
      artist: ensembleText(song['artist']) ?? '',
      image: ondeaSafeCoverUrl(
        (song['image'] ?? song['highResImage'] ?? song['lowResImage'])
            ?.toString(),
      ),
      durationSec: _int(song['duration'], min: 0, max: 86400),
    );
  }

  /// From the other phone; null when it is not a song.
  static EnsembleSong? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || id.isEmpty || id.length > _maxIdLength) return null;
    if (_unsafe.hasMatch(id)) return null;
    return EnsembleSong(
      id: id,
      title: ensembleText(raw['title'], max: 200) ?? '',
      artist: ensembleText(raw['artist']) ?? '',
      image: ondeaSafeCoverUrl(raw['image'] is String ? raw['image'] : null),
      durationSec: _int(raw['dur'], min: 0, max: 86400),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    if (artist.isNotEmpty) 'artist': artist,
    'image': ?image,
    'dur': ?durationSec,
  };

  /// Musify's song map, to play it on the guest.
  Map<String, dynamic> toSongMap() => {
    'ytid': id,
    'title': title,
    'artist': artist,
    'image': image ?? '',
    'lowResImage': image ?? '',
    'highResImage': image ?? '',
    'duration': durationSec,
    'isLive': false,
  };

  @override
  bool operator ==(Object other) =>
      other is EnsembleSong && other.id == id && other.title == title;

  @override
  int get hashCode => Object.hash(id, title);
}

/// A collaborative playlist as a guest sees it.
class CollabSummary {
  const CollabSummary({
    required this.id,
    required this.title,
    required this.count,
  });

  final String id;
  final String title;
  final int count;

  static CollabSummary? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = ensembleText(raw['title'], max: 200);
    final count = _int(raw['count'], min: 0, max: 100000);
    if (!isEnsembleListId(id) || title == null || count == null) return null;
    return CollabSummary(id: id as String, title: title, count: count);
  }

  Map<String, Object?> toJson() => {'id': id, 'title': title, 'count': count};
}

enum EnsembleCommand { play, pause, next, previous, seek }

sealed class EnsembleMessage {
  const EnsembleMessage();

  String get type;

  Map<String, Object?> fields();

  Map<String, Object?> toJson() => {'t': type, ...fields()};

  String encode() => jsonEncode(toJson());

  /// Reads one line from the other phone; null when it is not a message.
  static EnsembleMessage? parse(String line) {
    if (line.length > maxEnsembleLineBytes) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(line);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    try {
      return switch (decoded['t']) {
        'hello' => HelloMessage._read(decoded),
        'welcome' => WelcomeMessage._read(decoded),
        'wait' => const WaitMessage(),
        'refused' => const RefusedMessage(),
        'end' => EndMessage._read(decoded),
        'state' => StateMessage._read(decoded),
        'ping' => PingMessage._read(decoded),
        'pong' => PongMessage._read(decoded),
        'cmd' => CommandMessage._read(decoded),
        'collabAdd' => CollabAddMessage._read(decoded),
        'collab' => CollabListMessage._read(decoded),
        'bye' => const ByeMessage(),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }
}

/// Guest → host, first line: who asks to join, with the QR code's key or
/// the ticket of an earlier welcome when it comes back.
class HelloMessage extends EnsembleMessage {
  const HelloMessage({
    required this.name,
    required this.device,
    this.key,
    this.ticket,
    this.version = ensembleProtocolVersion,
  });

  final String name;
  final String device;
  final String? key;
  final String? ticket;
  final int version;

  @override
  String get type => 'hello';

  static HelloMessage? _read(Map raw) {
    final version = _int(raw['v'], min: 0, max: 1000);
    final name = ensembleText(raw['name'], max: 60);
    final device = raw['device'];
    if (version == null || name == null || !isEnsembleDeviceId(device)) {
      return null;
    }
    final key = raw['key'];
    final ticket = raw['ticket'];
    return HelloMessage(
      name: name,
      device: device as String,
      key: isEnsembleToken(key) ? key as String : null,
      ticket: isEnsembleToken(ticket) ? ticket as String : null,
      version: version,
    );
  }

  @override
  Map<String, Object?> fields() => {
    'v': version,
    'name': name,
    'device': device,
    'key': ?key,
    'ticket': ?ticket,
  };
}

/// Host → guest: you are in.
class WelcomeMessage extends EnsembleMessage {
  const WelcomeMessage({
    required this.ticket,
    required this.hostName,
    required this.control,
    this.collab = const [],
    this.sessionId,
  });

  /// The session's id, to find the host again at a new address.
  final String? sessionId;

  /// Lets the same phone come back without asking again (Wi-Fi blip).
  final String ticket;
  final String hostName;

  /// Guests may play, pause, seek and skip.
  final bool control;
  final List<CollabSummary> collab;

  @override
  String get type => 'welcome';

  static WelcomeMessage? _read(Map raw) {
    final ticket = raw['ticket'];
    final host = ensembleText(raw['host'], max: 60);
    if (!isEnsembleToken(ticket) || host == null) return null;
    final session = raw['session'];
    return WelcomeMessage(
      ticket: ticket as String,
      hostName: host,
      control: raw['control'] == true,
      collab: _collab(raw['collab']),
      sessionId: isEnsembleToken(session) ? session as String : null,
    );
  }

  @override
  Map<String, Object?> fields() => {
    'ticket': ticket,
    'host': hostName,
    'control': control,
    'collab': [for (final c in collab) c.toJson()],
    'session': ?sessionId,
  };
}

List<CollabSummary> _collab(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .take(maxEnsembleCollabLists)
      .map(CollabSummary.fromJson)
      .whereType<CollabSummary>()
      .toList();
}

/// Host → guest: the host has to accept you first.
class WaitMessage extends EnsembleMessage {
  const WaitMessage();

  @override
  String get type => 'wait';

  @override
  Map<String, Object?> fields() => const {};
}

/// Host → guest: the host said no.
class RefusedMessage extends EnsembleMessage {
  const RefusedMessage();

  @override
  String get type => 'refused';

  @override
  Map<String, Object?> fields() => const {};
}

enum EndReason { hostEnded, removed, full, version }

/// Host → guest: the session is over for you.
class EndMessage extends EnsembleMessage {
  const EndMessage(this.reason);

  final EndReason reason;

  @override
  String get type => 'end';

  static EndMessage _read(Map raw) => EndMessage(
    EndReason.values.firstWhere(
      (r) => r.name == raw['why'],
      orElse: () => EndReason.hostEnded,
    ),
  );

  @override
  Map<String, Object?> fields() => {'why': reason.name};
}

/// Host → guest: what plays, where it was at [atUs] on the host's clock.
class StateMessage extends EnsembleMessage {
  const StateMessage({
    required this.seq,
    required this.song,
    required this.playing,
    required this.positionMs,
    required this.atUs,
    this.rate = 1,
    this.next = const [],
    this.control = false,
  });

  final int seq;
  final EnsembleSong? song;
  final bool playing;
  final int positionMs;
  final int atUs;
  final double rate;
  final List<EnsembleSong> next;
  final bool control;

  @override
  String get type => 'state';

  static StateMessage? _read(Map raw) {
    final seq = _int(raw['seq'], min: 0, max: 1 << 52);
    final position = _int(raw['pos'], min: 0, max: 86400000);
    final at = _int(raw['at'], min: -(1 << 52), max: 1 << 52);
    final rate = raw['rate'];
    if (seq == null || position == null || at == null) return null;
    final speed = rate is num && rate.isFinite ? rate.toDouble() : 1.0;
    final next = raw['next'];
    return StateMessage(
      seq: seq,
      song: raw['song'] == null ? null : EnsembleSong.fromJson(raw['song']),
      playing: raw['playing'] == true,
      positionMs: position,
      atUs: at,
      rate: speed.clamp(0.5, 2.0),
      next: next is List
          ? next
                .take(maxEnsembleNextSongs)
                .map(EnsembleSong.fromJson)
                .whereType<EnsembleSong>()
                .toList()
          : const [],
      control: raw['control'] == true,
    );
  }

  @override
  Map<String, Object?> fields() => {
    'seq': seq,
    'song': song?.toJson(),
    'playing': playing,
    'pos': positionMs,
    'at': atUs,
    'rate': rate,
    'next': [for (final s in next.take(maxEnsembleNextSongs)) s.toJson()],
    'control': control,
  };
}

/// Guest → host: a clock ping, stamped with the guest's clock.
class PingMessage extends EnsembleMessage {
  const PingMessage(this.sentUs);

  final int sentUs;

  @override
  String get type => 'ping';

  static PingMessage? _read(Map raw) {
    final a = _int(raw['a'], min: -(1 << 52), max: 1 << 52);
    return a == null ? null : PingMessage(a);
  }

  @override
  Map<String, Object?> fields() => {'a': sentUs};
}

/// Host → guest: the ping's stamp back, with the host's two stamps.
class PongMessage extends EnsembleMessage {
  const PongMessage(this.sentUs, this.receivedUs, this.answeredUs);

  final int sentUs;
  final int receivedUs;
  final int answeredUs;

  @override
  String get type => 'pong';

  static PongMessage? _read(Map raw) {
    const limit = 1 << 52;
    final a = _int(raw['a'], min: -limit, max: limit);
    final b = _int(raw['b'], min: -limit, max: limit);
    final c = _int(raw['c'], min: -limit, max: limit);
    if (a == null || b == null || c == null) return null;
    return PongMessage(a, b, c);
  }

  @override
  Map<String, Object?> fields() => {
    'a': sentUs,
    'b': receivedUs,
    'c': answeredUs,
  };
}

/// Guest → host: play, pause, next, previous or seek (when the host lets
/// guests control).
class CommandMessage extends EnsembleMessage {
  const CommandMessage(this.command, {this.positionMs});

  final EnsembleCommand command;
  final int? positionMs;

  @override
  String get type => 'cmd';

  static CommandMessage? _read(Map raw) {
    final command = EnsembleCommand.values
        .where((c) => c.name == raw['do'])
        .firstOrNull;
    if (command == null) return null;
    final position = _int(raw['pos'], min: 0, max: 86400000);
    if (command == EnsembleCommand.seek && position == null) return null;
    return CommandMessage(command, positionMs: position);
  }

  @override
  Map<String, Object?> fields() => {'do': command.name, 'pos': ?positionMs};
}

/// Guest → host: add a YouTube song to a collaborative playlist.
class CollabAddMessage extends EnsembleMessage {
  const CollabAddMessage(this.listId, this.song);

  final String listId;
  final EnsembleSong song;

  @override
  String get type => 'collabAdd';

  static CollabAddMessage? _read(Map raw) {
    final list = raw['list'];
    final song = EnsembleSong.fromJson(raw['song']);
    if (!isEnsembleListId(list) || song == null || !song.playable) return null;
    if (song.title.isEmpty) return null;
    return CollabAddMessage(list as String, song);
  }

  @override
  Map<String, Object?> fields() => {'list': listId, 'song': song.toJson()};
}

/// Host → guest: the collaborative playlists changed.
class CollabListMessage extends EnsembleMessage {
  const CollabListMessage(this.lists);

  final List<CollabSummary> lists;

  @override
  String get type => 'collab';

  static CollabListMessage _read(Map raw) =>
      CollabListMessage(_collab(raw['lists']));

  @override
  Map<String, Object?> fields() => {
    'lists': [for (final c in lists.take(maxEnsembleCollabLists)) c.toJson()],
  };
}

/// Guest → host: I leave.
class ByeMessage extends EnsembleMessage {
  const ByeMessage();

  @override
  String get type => 'bye';

  @override
  Map<String, Object?> fields() => const {};
}
