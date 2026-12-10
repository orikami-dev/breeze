/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: the `breeze://` links that routines, app shortcuts and
/// assistants may open. Pure Dart, so every rule is tested
/// (test/breeze_routines_test.dart).
///
/// Only harmless playback actions: play a mix, a playlist or the
/// favourites, pause, resume, next, previous, a sleep timer. Nothing that
/// deletes, sends, downloads or changes a setting. Anything else, too long
/// or malformed is ignored.
library;

import 'dart:convert';

import 'package:musify/ongaku/android/auto_voice_search.dart'
    show normalizeVoice;

/// Longest link read, in characters (a playlist name fits easily).
const breezeLinkMaxLength = 300;

/// Longest playlist name or id in a link.
const breezeLinkMaxRef = 120;

/// The sleep timer a link may set, in minutes (8 hours at most).
const breezeSleepMaxMinutes = 480;

/// Longest text of a « play from search » request kept.
const breezeSearchMaxLength = 200;

/// The prefixes of the launch actions the native side leaves for the app
/// (`BreezeLinks.kt` in packages/ongaku_android).
const breezeLinkActionPrefix = 'link:';
const breezeSearchActionPrefix = 'search:';

enum BreezePlayTarget {
  favorites('favorites'),
  mix('mix'),
  offline('offline');

  const BreezePlayTarget(this.segment);

  /// The path segment of the link: `breeze://play/<segment>`.
  final String segment;
}

enum BreezeControl {
  play('play'),
  pause('pause'),
  next('next'),
  previous('previous');

  const BreezeControl(this.segment);

  final String segment;
}

/// One link, understood.
sealed class BreezeLink {
  const BreezeLink();

  /// The link as text, ready to copy.
  String get uri;
}

/// `breeze://play/favorites`, `breeze://play/mix`, `breeze://play/offline`.
class BreezePlayLink extends BreezeLink {
  const BreezePlayLink(this.target);

  final BreezePlayTarget target;

  @override
  String get uri => 'breeze://play/${target.segment}';

  @override
  bool operator ==(Object other) =>
      other is BreezePlayLink && other.target == target;

  @override
  int get hashCode => target.hashCode;
}

/// `breeze://play/playlist/<name or id>`.
class BreezePlaylistLink extends BreezeLink {
  const BreezePlaylistLink(this.ref);

  /// The playlist's name or id, as written in the link (decoded).
  final String ref;

  @override
  String get uri => 'breeze://play/playlist/${Uri.encodeComponent(ref)}';

  @override
  bool operator ==(Object other) =>
      other is BreezePlaylistLink && other.ref == ref;

  @override
  int get hashCode => ref.hashCode;
}

/// `breeze://control/pause` and its siblings.
class BreezeControlLink extends BreezeLink {
  const BreezeControlLink(this.command);

  final BreezeControl command;

  @override
  String get uri => 'breeze://control/${command.segment}';

  @override
  bool operator ==(Object other) =>
      other is BreezeControlLink && other.command == command;

  @override
  int get hashCode => command.hashCode;
}

/// `breeze://sleep/<minutes>`.
class BreezeSleepLink extends BreezeLink {
  const BreezeSleepLink(this.minutes);

  /// 1 to [breezeSleepMaxMinutes].
  final int minutes;

  @override
  String get uri => 'breeze://sleep/$minutes';

  @override
  bool operator ==(Object other) =>
      other is BreezeSleepLink && other.minutes == minutes;

  @override
  int get hashCode => minutes.hashCode;
}

final _controlChars = RegExp(r'[\u0000-\u001F\u007F-\u009F  ]');

/// Reads [raw]; null for anything that is not one of the links above.
///
/// The scheme and the action are matched exactly (lower case); a query or a
/// fragment is ignored; a user, a password or a port makes the link
/// invalid. Sleep minutes above [breezeSleepMaxMinutes] are capped.
BreezeLink? parseBreezeLink(String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty || text.length > breezeLinkMaxLength) return null;
  if (_controlChars.hasMatch(text)) return null;
  final Uri uri;
  try {
    uri = Uri.parse(text);
  } on FormatException {
    return null;
  }
  if (uri.scheme != 'breeze') return null;
  if (uri.userInfo.isNotEmpty || uri.hasPort) return null;
  // The raw path, split by hand: Uri.pathSegments throws on a bad escape.
  final segments = uri.path.split('/').where((s) => s.isNotEmpty).toList();
  switch (uri.host) {
    case 'play':
      if (segments.length == 1) {
        for (final target in BreezePlayTarget.values) {
          if (segments.single == target.segment) return BreezePlayLink(target);
        }
        return null;
      }
      if (segments.length == 2 && segments.first == 'playlist') {
        final String ref;
        try {
          ref = Uri.decodeComponent(segments[1]).trim();
        } on ArgumentError {
          return null;
        } on FormatException {
          return null;
        }
        if (ref.isEmpty || ref.length > breezeLinkMaxRef) return null;
        if (_controlChars.hasMatch(ref)) return null;
        return BreezePlaylistLink(ref);
      }
      return null;
    case 'control':
      if (segments.length != 1) return null;
      for (final command in BreezeControl.values) {
        if (segments.single == command.segment) {
          return BreezeControlLink(command);
        }
      }
      return null;
    case 'sleep':
      if (segments.length != 1) return null;
      final digits = segments.single;
      // At most four digits: "99999999999" is not a duration.
      if (!RegExp(r'^[0-9]{1,4}$').hasMatch(digits)) return null;
      final minutes = int.parse(digits);
      if (minutes < 1) return null;
      return BreezeSleepLink(
        minutes > breezeSleepMaxMinutes ? breezeSleepMaxMinutes : minutes,
      );
  }
  return null;
}

/// A « play from search » request (Google Assistant's « Mets ... sur
/// Breeze »): the text and the structured extras the assistant sent.
class BreezeSearchRequest {
  const BreezeSearchRequest(this.query, this.extras);

  final String query;

  /// Only the keys the voice search reads (`VoiceQuery.parse`).
  final Map<String, String> extras;
}

/// The extras kept from the assistant's intent.
const breezeSearchExtraKeys = {
  'android.intent.extra.focus',
  'android.intent.extra.artist',
  'android.intent.extra.album',
  'android.intent.extra.title',
  'android.intent.extra.playlist',
  'android.intent.extra.genre',
};

/// Reads the JSON the native side stored after `search:`; null when it is
/// not an object or has nothing to search for. Unknown keys are dropped,
/// every value is cut to [breezeSearchMaxLength].
BreezeSearchRequest? parseBreezeSearch(String? json) {
  if (json == null || json.length > 4 * 1024) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  String? clean(Object? value) {
    if (value is! String) return null;
    final text = value.replaceAll(_controlChars, ' ').trim();
    if (text.isEmpty) return null;
    return text.length > breezeSearchMaxLength
        ? text.substring(0, breezeSearchMaxLength)
        : text;
  }

  final query = clean(decoded['query']) ?? '';
  final extras = <String, String>{};
  final raw = decoded['extras'];
  if (raw is Map) {
    for (final key in breezeSearchExtraKeys) {
      final value = clean(raw[key]);
      if (value != null) extras[key] = value;
    }
  }
  return BreezeSearchRequest(query, extras);
}

/// The playlist [ref] names: by id first, then by name (case, accents and
/// punctuation ignored). Null when none matches.
Map? breezeFindPlaylist(Iterable<Map> playlists, String ref) {
  final wanted = ref.trim();
  if (wanted.isEmpty) return null;
  for (final playlist in playlists) {
    if (playlist['ytid']?.toString() == wanted) return playlist;
  }
  final name = normalizeVoice(wanted);
  if (name.isEmpty) return null;
  for (final playlist in playlists) {
    if (normalizeVoice(playlist['title']?.toString() ?? '') == name) {
      return playlist;
    }
  }
  return null;
}

/// The links the « Commandes vocales et routines » page lists, in order.
const breezeListedLinks = <BreezeLink>[
  BreezePlayLink(BreezePlayTarget.favorites),
  BreezePlayLink(BreezePlayTarget.mix),
  BreezePlayLink(BreezePlayTarget.offline),
  BreezeControlLink(BreezeControl.play),
  BreezeControlLink(BreezeControl.pause),
  BreezeControlLink(BreezeControl.next),
  BreezeControlLink(BreezeControl.previous),
  BreezeSleepLink(30),
];
