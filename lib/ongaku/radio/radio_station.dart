/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/models/radio_model.dart';

/// Prefix of the ids given to Radio Browser stations, so they never clash
/// with the stations built into the app (`r_...`).
const worldStationIdPrefix = 'rb_';

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
final _countryCodePattern = RegExp(r'^[A-Z]{2}$');
final _codecPattern = RegExp(r'^[A-Z0-9+._ -]{1,16}$');

/// Control characters, and the bidirectional overrides that could make a
/// station name display as something else.
final _unsafeChars = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);
final _spaces = RegExp(r'\s+');

/// Playlist files a player cannot open as audio. Radio Browser resolves
/// them in `url_resolved`; the raw `url` may still be one.
const _playlistExtensions = ['.pls', '.m3u', '.asx', '.xspf', '.ram'];

/// A radio station: from the Radio Browser directory, or one of the 20
/// stations built into the app (used when the directory is out of reach).
///
/// Every field read from the network goes through [WorldStation.fromRadioBrowser]
/// or [WorldStation.fromJson], which reject anything malformed.
class WorldStation {
  const WorldStation({
    required this.id,
    required this.name,
    required this.streamUrl,
    this.uuid,
    this.favicon,
    this.country,
    this.countryCode,
    this.language,
    this.tags = const [],
    this.codec,
    this.bitrate = 0,
    this.hls = false,
    this.votes = 0,
    this.clickCount = 0,
  });

  /// One of the stations built into the app.
  factory WorldStation.fromBuiltIn(RadioStation station) => WorldStation(
    id: station.id,
    name: station.name,
    streamUrl: station.streamUrl,
    favicon: station.image.startsWith('https://') ? station.image : null,
    tags: [
      if (station.genre != null && station.genre!.isNotEmpty)
        station.genre!.toLowerCase(),
    ],
  );

  /// Id used by the player and the favourites (`rb_<uuid>` or a built-in id).
  final String id;

  /// Radio Browser's station uuid; null for built-in stations.
  final String? uuid;
  final String name;

  /// The stream to play: HTTPS whenever the directory has one.
  final String streamUrl;

  /// Logo, HTTPS only.
  final String? favicon;
  final String? country;

  /// ISO 3166-1 alpha-2, upper case.
  final String? countryCode;
  final String? language;

  /// Lower case genre tags, most relevant first.
  final List<String> tags;
  final String? codec;

  /// Kbit/s, 0 when unknown.
  final int bitrate;
  final bool hls;
  final int votes;
  final int clickCount;

  bool get isFromDirectory => uuid != null;

  /// True when the stream only exists in plain HTTP (played through the
  /// player's proxy on 127.0.0.1, see `radio_stream.dart`).
  bool get isPlainHttp => streamUrl.startsWith('http://');

  /// First tag, capitalised ("jazz" → "Jazz").
  String? get genre => tags.isEmpty ? null : prettyTag(tags.first);

  /// Converts to the station model used by Musify's player and cards.
  RadioStation toRadioStation() => RadioStation(
    id: id,
    name: name,
    image: favicon ?? '',
    streamUrl: streamUrl,
    genre: genre,
  );

  /// The compact form stored in the cache and in Hive.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'url': streamUrl,
    if (uuid != null) 'uuid': uuid,
    if (favicon != null) 'favicon': favicon,
    if (country != null) 'country': country,
    if (countryCode != null) 'cc': countryCode,
    if (language != null) 'lang': language,
    if (tags.isNotEmpty) 'tags': tags,
    if (codec != null) 'codec': codec,
    if (bitrate > 0) 'bitrate': bitrate,
    if (hls) 'hls': true,
    if (votes > 0) 'votes': votes,
    if (clickCount > 0) 'clicks': clickCount,
  };

  /// Reads [toJson]'s form back, validating it again (the cache lives on
  /// disk and is not trusted more than the network).
  static WorldStation? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = cleanRadioText(json['id'], max: 80);
    final name = cleanRadioText(json['name']);
    final stream = cleanRadioUrl(json['url']);
    if (id == null || name == null || stream == null) return null;
    if (_isPlaylistFile(stream)) return null;

    final uuid = _cleanUuid(json['uuid']);
    if (id.startsWith(worldStationIdPrefix) &&
        (uuid == null || id != '$worldStationIdPrefix$uuid')) {
      return null;
    }

    return WorldStation(
      id: id,
      uuid: uuid,
      name: name,
      streamUrl: stream.toString(),
      favicon: cleanRadioUrl(json['favicon'], httpsOnly: true)?.toString(),
      country: cleanRadioText(json['country'], max: 80),
      countryCode: cleanCountryCode(json['cc']),
      language: cleanRadioText(json['lang'], max: 60),
      tags: _cleanTagList(json['tags']),
      codec: _cleanCodec(json['codec']),
      bitrate: readRadioInt(json['bitrate'], max: 9999),
      hls: json['hls'] == true,
      votes: readRadioInt(json['votes']),
      clickCount: readRadioInt(json['clicks']),
    );
  }

  /// Reads one station of a Radio Browser answer. Returns null for anything
  /// that is not a well formed, playable station.
  static WorldStation? fromRadioBrowser(Object? json) {
    if (json is! Map) return null;
    final uuid = _cleanUuid(json['stationuuid']);
    final name = cleanRadioText(json['name']);
    if (uuid == null || name == null) return null;

    // Stations the directory's own checks found broken.
    final lastCheckOk = json['lastcheckok'];
    if (lastCheckOk == 0 || lastCheckOk == false) return null;

    final stream = pickStreamUrl(
      resolved: json['url_resolved'],
      original: json['url'],
    );
    if (stream == null) return null;

    return WorldStation(
      id: '$worldStationIdPrefix$uuid',
      uuid: uuid,
      name: name,
      streamUrl: stream.toString(),
      favicon: cleanRadioUrl(json['favicon'], httpsOnly: true)?.toString(),
      country: cleanRadioText(json['country'], max: 80),
      countryCode: cleanCountryCode(json['countrycode']),
      language: _firstOf(cleanRadioText(json['language'])),
      tags: _splitTags(json['tags']),
      codec: _cleanCodec(json['codec']),
      bitrate: readRadioInt(json['bitrate'], max: 9999),
      hls: json['hls'] == 1 || json['hls'] == true,
      votes: readRadioInt(json['votes']),
      clickCount: readRadioInt(json['clickcount']),
    );
  }

  @override
  bool operator ==(Object other) => other is WorldStation && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'WorldStation($id)';
}

/// A country of the directory, with how many stations it has.
class RadioCountry {
  const RadioCountry({
    required this.code,
    required this.name,
    this.stationCount = 0,
  });

  final String code;
  final String name;
  final int stationCount;

  String get flag => countryFlag(code);

  Map<String, Object?> toJson() => {
    'code': code,
    'name': name,
    'count': stationCount,
  };

  static RadioCountry? fromJson(Object? json) {
    if (json is! Map) return null;
    final code = cleanCountryCode(json['code']);
    final name = cleanRadioText(json['name'], max: 80);
    if (code == null || name == null) return null;
    return RadioCountry(
      code: code,
      name: name,
      stationCount: readRadioInt(json['count']),
    );
  }

  /// One entry of `/json/countries`.
  static RadioCountry? fromRadioBrowser(Object? json) {
    if (json is! Map) return null;
    final code = cleanCountryCode(json['iso_3166_1']);
    final name = cleanRadioText(json['name'], max: 80);
    if (code == null || name == null) return null;
    final count = readRadioInt(json['stationcount']);
    if (count <= 0) return null;
    return RadioCountry(code: code, name: name, stationCount: count);
  }
}

/// Chooses the stream to play: HTTPS first, the resolved address before the
/// raw one, never a playlist file.
Uri? pickStreamUrl({required Object? resolved, required Object? original}) {
  final candidates = [
    cleanRadioUrl(resolved),
    cleanRadioUrl(original),
  ].whereType<Uri>().where((uri) => !_isPlaylistFile(uri)).toList();
  if (candidates.isEmpty) return null;
  return candidates.firstWhere(
    (uri) => uri.scheme == 'https',
    orElse: () => candidates.first,
  );
}

/// Text from the network: a string, without control or direction override
/// characters, spaces collapsed, at most [max] characters. Null when empty.
String? cleanRadioText(Object? value, {int max = 120}) {
  if (value is! String) return null;
  var text = value.replaceAll(_unsafeChars, '').replaceAll(_spaces, ' ').trim();
  if (text.isEmpty) return null;
  if (text.runes.length > max) {
    text = String.fromCharCodes(text.runes.take(max)).trimRight();
  }
  return text;
}

/// An absolute http(s) address with a host, without credentials, spaces or
/// unusual ports. [httpsOnly] refuses plain HTTP.
Uri? cleanRadioUrl(Object? value, {bool httpsOnly = false}) {
  if (value is! String) return null;
  final text = value.trim();
  if (text.isEmpty || text.length > 2048 || text.contains(_spaces)) {
    return null;
  }
  if (_unsafeChars.hasMatch(text)) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || !uri.hasScheme || !uri.hasAuthority) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'https' && (httpsOnly || scheme != 'http')) return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  if (!RegExp(r'^[A-Za-z0-9.\-\[\]:]+$').hasMatch(uri.host)) return null;
  if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) return null;
  return uri.replace(scheme: scheme);
}

String? cleanCountryCode(Object? value) {
  if (value is! String) return null;
  final code = value.trim().toUpperCase();
  return _countryCodePattern.hasMatch(code) ? code : null;
}

/// A whole number in `[0, max]`, from an int, a double or a numeric string.
int readRadioInt(Object? value, {int max = 1 << 31}) {
  final number = switch (value) {
    final int v => v,
    final double v when v.isFinite => v.round(),
    final String v => int.tryParse(v.trim()),
    _ => null,
  };
  if (number == null || number < 0) return 0;
  return number > max ? max : number;
}

/// Regional-indicator flag of a country code ("FR" → 🇫🇷).
String countryFlag(String code) {
  final cc = cleanCountryCode(code);
  if (cc == null) return '';
  return String.fromCharCodes(cc.codeUnits.map((c) => 0x1F1E6 + c - 0x41));
}

/// "hip hop" → "Hip Hop", "80s" → "80s".
String prettyTag(String tag) => tag
    .split(' ')
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
    .join(' ');

/// A station uuid as the directory writes them (lower case).
bool isRadioBrowserUuid(String value) => _uuidPattern.hasMatch(value);

String? _cleanUuid(Object? value) {
  if (value is! String) return null;
  final uuid = value.trim().toLowerCase();
  return _uuidPattern.hasMatch(uuid) ? uuid : null;
}

String? _cleanCodec(Object? value) {
  final codec = cleanRadioText(value, max: 16)?.toUpperCase();
  if (codec == null || codec == 'UNKNOWN') return null;
  return _codecPattern.hasMatch(codec) ? codec : null;
}

String? _firstOf(String? commaList) {
  final first = commaList?.split(',').first.trim();
  return first == null || first.isEmpty ? null : first;
}

List<String> _splitTags(Object? value) {
  if (value is! String) return const [];
  return _cleanTagList(value.split(','));
}

List<String> _cleanTagList(Object? value) {
  if (value is! List) return const [];
  final tags = <String>[];
  for (final raw in value) {
    final tag = cleanRadioText(raw, max: 40)?.toLowerCase();
    if (tag == null || tags.contains(tag)) continue;
    tags.add(tag);
    if (tags.length == 8) break;
  }
  return List.unmodifiable(tags);
}

bool _isPlaylistFile(Uri uri) {
  final path = uri.path.toLowerCase();
  return _playlistExtensions.any(path.endsWith);
}
