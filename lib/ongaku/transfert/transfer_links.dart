/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Recognises playlist and album links of the music services a playlist can
/// be transferred from, in whatever form the services share them: full
/// links with or without a country, short links, app URIs, tracking
/// parameters (`si=`, `utm_*`...) and a sentence around the link.
library;

/// The services Ondéa can transfer playlists from.
enum MusicService {
  spotify('Spotify'),
  deezer('Deezer'),
  appleMusic('Apple Music'),
  youtubeMusic('YouTube Music'),
  youtube('YouTube'),
  soundCloud('SoundCloud'),
  tidal('TIDAL'),
  amazonMusic('Amazon Music'),
  qobuz('Qobuz'),

  /// Breeze 3.2: not a service, a text or CSV list read from the phone.
  file('CSV');

  const MusicService(this.label);

  /// The service's own name (a brand: never translated).
  final String label;
}

enum PlaylistKind { playlist, album }

/// A playlist or album link of a music service, cleaned of its tracking
/// parameters.
class PlaylistLink {
  const PlaylistLink({
    required this.service,
    required this.kind,
    required this.id,
    required this.url,
    this.short = false,
    this.hasSong = false,
  });

  final MusicService service;
  final PlaylistKind kind;

  /// The service's id of the playlist (for a short link: its address).
  final String id;

  /// The link to read: https, canonical, without tracking parameters.
  final String url;

  /// A share link (`spotify.link/...`, `deezer.page.link/...`) that only
  /// tells which playlist it is once followed.
  final bool short;

  /// A YouTube link to a song played from a playlist
  /// (`watch?v=...&list=...`): sharing it usually means the song.
  final bool hasSong;

  /// The same playlist always gives the same key, whatever the form of its
  /// link (country, tracking parameters, YouTube or YouTube Music).
  String get key {
    if (short) return 'short:$url';
    final service = switch (this.service) {
      MusicService.youtubeMusic => MusicService.youtube.name,
      _ => this.service.name,
    };
    return '$service:${kind.name}:$id';
  }

  @override
  bool operator ==(Object other) => other is PlaylistLink && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => 'PlaylistLink($key)';
}

/// Longest text and link looked at: anything longer is not a share.
const _maxText = 8192;
const _maxLink = 2048;

final _schemeLink = RegExp(
  r'''(?:https?://|spotify:)[^\s<>"'«»“”‘’]+''',
  caseSensitive: false,
);

// A link pasted without "https://", as some apps copy it.
final _bareLink = RegExp(
  r'''(?:^|[\s(«“"'])((?:[a-z0-9-]+\.)*(?:spotify\.com|spotify\.link|deezer\.com|deezer\.page\.link|dzr\.page\.link|apple\.com|youtube\.com|youtu\.be|soundcloud\.com|tidal\.com|amazon\.[a-z.]{2,8}|qobuz\.com)/[^\s<>"'«»“”‘’]*)''',
  caseSensitive: false,
);

final _trailing = RegExp(r'''[.,;:!?)\]}>»"'…“”‘’]+$''');

/// Every link in [text], in order of appearance: share texts often wrap the
/// link in a sentence ("Écoute ma playlist sur Spotify : https://...").
List<String> extractLinks(String text) {
  final source = text.length > _maxText ? text.substring(0, _maxText) : text;
  final found = <({int at, String link})>[];
  final taken = <(int, int)>[];
  for (final match in _schemeLink.allMatches(source)) {
    var link = match.group(0)!;
    var at = match.start;
    // "Spotify:https://..." with no space: the link is the https part.
    final http = link.toLowerCase().indexOf('http', 1);
    if (link.toLowerCase().startsWith('spotify:') && http != -1) {
      link = link.substring(http);
      at += http;
    }
    found.add((at: at, link: link));
    taken.add((match.start, match.end));
  }
  for (final match in _bareLink.allMatches(source)) {
    final start = match.start + match.group(0)!.indexOf(match.group(1)!);
    if (taken.any((t) => start >= t.$1 && start < t.$2)) continue;
    found.add((at: start, link: 'https://${match.group(1)!}'));
  }
  found.sort((a, b) => a.at.compareTo(b.at));
  return [
    for (final f in found)
      if (f.link.replaceFirst(_trailing, '') case final link
          when link.length <= _maxLink && link.length > 8)
        link,
  ];
}

/// The first playlist or album link in [text], or null.
PlaylistLink? recognizePlaylistLink(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  for (final link in extractLinks(text)) {
    final parsed = parsePlaylistUrl(link);
    if (parsed != null) return parsed;
  }
  return null;
}

/// Most playlists taken from one pasted text.
const _maxPlaylists = 20;

/// Every playlist or album link in [text], each playlist once, in order
/// (Breeze 3.2: several links pasted at once).
List<PlaylistLink> recognizePlaylistLinks(String? text) {
  if (text == null || text.trim().isEmpty) return const [];
  final found = <PlaylistLink>{};
  for (final link in extractLinks(text)) {
    final parsed = parsePlaylistUrl(link);
    if (parsed != null) found.add(parsed);
    if (found.length == _maxPlaylists) break;
  }
  return found.toList();
}

/// [url] as a playlist link, or null when it is not one (a song, an artist,
/// a profile, another site).
PlaylistLink? parsePlaylistUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty || trimmed.length > _maxLink) return null;
  if (trimmed.toLowerCase().startsWith('spotify:')) {
    return _spotifyUri(trimmed);
  }
  final uri = Uri.tryParse(
    trimmed.contains('://') ? trimmed : 'https://$trimmed',
  );
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
  final segments = [
    for (final s in uri.pathSegments)
      if (s.isNotEmpty) s,
  ];

  if (host == 'open.spotify.com' || host == 'play.spotify.com') {
    return _spotify(segments);
  }
  if (host == 'spotify.link' || host == 'spotify.app.link') {
    return _short(MusicService.spotify, host, segments);
  }
  if (host == 'deezer.com') return _deezer(segments);
  if (host == 'deezer.page.link' ||
      host == 'dzr.page.link' ||
      host == 'link.deezer.com') {
    return _short(MusicService.deezer, host, segments);
  }
  if (host == 'music.apple.com' ||
      host == 'itunes.apple.com' ||
      host == 'geo.music.apple.com' ||
      host == 'embed.music.apple.com') {
    return _apple(segments, uri.queryParameters);
  }
  if (host == 'youtube.com' ||
      host == 'music.youtube.com' ||
      host == 'youtu.be') {
    return _youtube(host, segments, uri.queryParameters);
  }
  if (host == 'soundcloud.com') return _soundCloud(segments);
  if (host == 'on.soundcloud.com' || host == 'soundcloud.app.goo.gl') {
    return _short(MusicService.soundCloud, host, segments);
  }
  if (host == 'tidal.com' ||
      host == 'listen.tidal.com' ||
      host == 'embed.tidal.com') {
    return _tidal(segments);
  }
  if (RegExp(r'^music\.amazon\.[a-z.]{2,8}$').hasMatch(host)) {
    return _amazon(host, segments);
  }
  if (RegExp(r'^amazon\.[a-z.]{2,8}$').hasMatch(host) &&
      segments.length > 2 &&
      segments[0] == 'music' &&
      segments[1] == 'player') {
    return _amazon('music.$host', segments.sublist(2));
  }
  if (host == 'open.qobuz.com' ||
      host == 'play.qobuz.com' ||
      host == 'qobuz.com') {
    return _qobuz(segments);
  }
  return null;
}

PlaylistKind? _kind(String segment) => switch (segment.toLowerCase()) {
  'playlist' || 'playlists' || 'user-playlists' => PlaylistKind.playlist,
  'album' || 'albums' => PlaylistKind.album,
  _ => null,
};

// --- Spotify ---------------------------------------------------------------

final _spotifyId = RegExp(r'^[A-Za-z0-9]{12,40}$');

PlaylistLink? _spotifyLink(PlaylistKind kind, String id) {
  if (!_spotifyId.hasMatch(id)) return null;
  return PlaylistLink(
    service: MusicService.spotify,
    kind: kind,
    id: id,
    url: 'https://open.spotify.com/${kind.name}/$id',
  );
}

PlaylistLink? _spotify(List<String> segments) {
  // intl-fr/playlist/ID, embed/playlist/ID, user/NAME/playlist/ID.
  final parts = segments
      .where((s) => !s.toLowerCase().startsWith('intl-') && s != 'embed')
      .toList();
  for (var i = 0; i + 1 < parts.length; i++) {
    if (parts[i] == 'playlist' || parts[i] == 'album') {
      return _spotifyLink(_kind(parts[i])!, parts[i + 1]);
    }
  }
  return null;
}

PlaylistLink? _spotifyUri(String uri) {
  // spotify:playlist:ID, spotify:album:ID, spotify:user:NAME:playlist:ID.
  final parts = uri.split('?').first.split(':');
  for (var i = 1; i + 1 < parts.length; i++) {
    if (parts[i] == 'playlist' || parts[i] == 'album') {
      return _spotifyLink(_kind(parts[i])!, parts[i + 1]);
    }
  }
  return null;
}

// --- Short links -----------------------------------------------------------

final _shortPath = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

PlaylistLink? _short(MusicService service, String host, List<String> segments) {
  // deezer.page.link/CODE, link.deezer.com/s/CODE.
  if (segments.isEmpty || segments.length > 2) return null;
  if (!segments.every(_shortPath.hasMatch) || segments.last.length < 3) {
    return null;
  }
  final path = segments.join('/');
  return PlaylistLink(
    service: service,
    // Unknown until followed; a playlist is by far the most common.
    kind: PlaylistKind.playlist,
    id: '$host/$path',
    url: 'https://$host/$path',
    short: true,
  );
}

// --- Deezer ----------------------------------------------------------------

final _country = RegExp(r'^[a-z]{2}(-[a-z]{2})?$', caseSensitive: false);
final _digits = RegExp(r'^\d{1,20}$');

PlaylistLink? _deezer(List<String> segments) {
  final parts = segments.isNotEmpty && _country.hasMatch(segments.first)
      ? segments.sublist(1)
      : segments;
  if (parts.length < 2) return null;
  if (parts[0] != 'playlist' && parts[0] != 'album') return null;
  if (!_digits.hasMatch(parts[1])) return null;
  final kind = _kind(parts[0])!;
  return PlaylistLink(
    service: MusicService.deezer,
    kind: kind,
    id: parts[1],
    url: 'https://www.deezer.com/${kind.name}/${parts[1]}',
  );
}

// --- Apple Music -----------------------------------------------------------

final _applePlaylistId = RegExp(r'^pl\.[A-Za-z0-9._-]{4,80}$');
final _appleSlug = RegExp(r'^[^/?#]{1,200}$');

PlaylistLink? _apple(List<String> segments, Map<String, String> query) {
  // A song is shared as its album with ?i=<song id>.
  if (query.containsKey('i')) return null;
  final at = segments.indexWhere((s) => s == 'playlist' || s == 'album');
  if (at == -1 || at + 1 >= segments.length) return null;
  final kind = _kind(segments[at])!;
  final storefront = at > 0 && _country.hasMatch(segments[at - 1])
      ? segments[at - 1].toLowerCase()
      : null;
  // A link without a country is not a library link (library/playlist/p.x).
  if (at > 0 && storefront == null) return null;
  final id = segments.last;
  final valid = kind == PlaylistKind.playlist
      ? _applePlaylistId.hasMatch(id)
      : _digits.hasMatch(id);
  if (!valid) return null;
  final slug = segments.length - at > 2 ? segments[at + 1] : kind.name;
  final safeSlug = _appleSlug.hasMatch(slug)
      ? Uri.encodeComponent(Uri.decodeComponent(slug))
      : kind.name;
  return PlaylistLink(
    service: MusicService.appleMusic,
    kind: kind,
    id: id,
    // The country picks the catalogue; a link without one reads the US one.
    url:
        'https://music.apple.com/${storefront ?? 'us'}/${kind.name}/$safeSlug/$id',
  );
}

// --- YouTube and YouTube Music ---------------------------------------------

final _youtubeListId = RegExp(r'^[A-Za-z0-9_-]{12,64}$');

/// Whether [id] is a playlist anyone can read: not the private Liked / Watch
/// later lists, and not a mix made on the fly for one listener (`RD...`),
/// except YouTube Music's own curated playlists (`RDCLAK5uy_...`).
bool isReadableYoutubeList(String id) {
  if (!_youtubeListId.hasMatch(id)) return false;
  if (id.startsWith('RD')) return id.startsWith('RDCLAK5uy_');
  if (id == 'LL' || id == 'WL' || id == 'LM') return false;
  return true;
}

PlaylistLink? _youtube(
  String host,
  List<String> segments,
  Map<String, String> query,
) {
  var list = query['list'];
  // music.youtube.com/browse/VLPL... is the page of playlist PL...
  if (list == null &&
      segments.length == 2 &&
      segments[0] == 'browse' &&
      segments[1].startsWith('VL')) {
    list = segments[1].substring(2);
  }
  if (list == null || !isReadableYoutubeList(list)) return null;
  final hasSong =
      (host == 'youtu.be' && segments.isNotEmpty) ||
      (segments.isNotEmpty &&
          segments.first == 'watch' &&
          (query['v'] ?? '').isNotEmpty);
  final music = host == 'music.youtube.com';
  return PlaylistLink(
    service: music ? MusicService.youtubeMusic : MusicService.youtube,
    kind: list.startsWith('OLAK5uy_')
        ? PlaylistKind.album
        : PlaylistKind.playlist,
    id: list,
    url: music
        ? 'https://music.youtube.com/playlist?list=$list'
        : 'https://www.youtube.com/playlist?list=$list',
    hasSong: hasSong,
  );
}

// --- SoundCloud ------------------------------------------------------------

final _soundCloudName = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
const _soundCloudReserved = {
  'discover',
  'you',
  'search',
  'charts',
  'stream',
  'upload',
  'settings',
};

PlaylistLink? _soundCloud(List<String> segments) {
  // USER/sets/NAME, and USER/sets/NAME/s-TOKEN for a private share link.
  if (segments.length < 3 || segments[1] != 'sets') return null;
  final user = segments[0];
  final name = segments[2];
  if (_soundCloudReserved.contains(user.toLowerCase())) return null;
  if (!_soundCloudName.hasMatch(user) || !_soundCloudName.hasMatch(name)) {
    return null;
  }
  final secret =
      segments.length > 3 &&
          RegExp(r'^s-[A-Za-z0-9]{3,40}$').hasMatch(segments[3])
      ? '/${segments[3]}'
      : '';
  return PlaylistLink(
    service: MusicService.soundCloud,
    kind: PlaylistKind.playlist,
    id: '${user.toLowerCase()}/${name.toLowerCase()}',
    url: 'https://soundcloud.com/$user/sets/$name$secret',
  );
}

// --- TIDAL -----------------------------------------------------------------

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

PlaylistLink? _tidal(List<String> segments) {
  // browse/playlist/UUID, playlist/UUID, album/ID, embed: playlists/UUID.
  final parts = segments.where((s) => s != 'browse').toList();
  if (parts.length < 2) return null;
  final kind = _kind(parts[0]);
  if (kind == null || parts[0] == 'user-playlists') return null;
  final id = parts[1].toLowerCase();
  final valid = kind == PlaylistKind.playlist
      ? _uuid.hasMatch(id)
      : _digits.hasMatch(id);
  if (!valid) return null;
  return PlaylistLink(
    service: MusicService.tidal,
    kind: kind,
    id: id,
    url: 'https://tidal.com/browse/${kind.name}/$id',
  );
}

// --- Amazon Music ----------------------------------------------------------

final _asin = RegExp(r'^B[0-9A-Z]{9}$');
final _amazonUserList = RegExp(r'^[0-9a-f]{20,64}$', caseSensitive: false);

PlaylistLink? _amazon(String host, List<String> segments) {
  // playlists/ASIN, user-playlists/HEX (a listener's shared playlist),
  // albums/ASIN.
  if (segments.length < 2) return null;
  final kind = _kind(segments[0]);
  if (kind == null || segments[0] == 'playlist' || segments[0] == 'album') {
    return null;
  }
  final id = segments[1];
  final valid = segments[0] == 'user-playlists'
      ? _amazonUserList.hasMatch(id)
      : _asin.hasMatch(id);
  if (!valid) return null;
  return PlaylistLink(
    service: MusicService.amazonMusic,
    kind: kind,
    id: id,
    url: 'https://$host/${segments[0]}/$id',
  );
}

// --- Qobuz -----------------------------------------------------------------

final _qobuzAlbumId = RegExp(r'^[a-z0-9]{6,20}$', caseSensitive: false);

PlaylistLink? _qobuz(List<String> segments) {
  // open/play: playlist/ID, album/ID. Website: fr-fr/playlists/SLUG/ID,
  // fr-fr/album/SLUG/ID.
  final parts = segments.isNotEmpty && _country.hasMatch(segments.first)
      ? segments.sublist(1)
      : segments;
  if (parts.length < 2) return null;
  final kind = _kind(parts[0]);
  if (kind == null || parts[0] == 'user-playlists' || parts[0] == 'albums') {
    return null;
  }
  final id = parts.last;
  final valid = kind == PlaylistKind.playlist
      ? _digits.hasMatch(id)
      : _qobuzAlbumId.hasMatch(id);
  if (!valid) return null;
  return PlaylistLink(
    service: MusicService.qobuz,
    kind: kind,
    id: id,
    url: 'https://open.qobuz.com/${kind.name}/$id',
  );
}
