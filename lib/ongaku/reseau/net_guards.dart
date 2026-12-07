/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Checks for data that comes from the network or from another app, before
/// the app opens, downloads, shows or stores it.
library;

final _whitespace = RegExp(r'\s');

/// Control characters, and the bidirectional overrides that could make a
/// name display as something else.
final _unsafeChars = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);

/// [value] as an https address with a host and no credentials, or null.
/// Anything else (`http:`, `file:`, `content:`, `intent:`, `javascript:`,
/// a local path, a `data:` image) is refused.
Uri? ondeaHttpsUri(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  if (text.isEmpty || text.length > 2048 || text.contains(_whitespace)) {
    return null;
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.scheme.toLowerCase() != 'https') return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  return uri;
}

/// A cover picture read from a music service: kept only when it is an
/// https address. Musify shows `/...` and `file://` pictures from the
/// phone's storage and decodes `data:` pictures in memory, so a cover named
/// by a web page must not be one of those.
String? ondeaSafeCoverUrl(String? value) =>
    ondeaHttpsUri(value) == null ? null : value!.trim();

/// Songs a shared playlist link may bring in at once.
const ondeaSharedPlaylistMaxSongs = 1000;

/// Characters kept of a shared playlist's name.
const ondeaSharedPlaylistMaxTitle = 200;

final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// The playlist of a `musify://playlist/custom/<data>` link (any web page
/// or app can open one), reduced to what Musify's own links hold: a name,
/// an https cover and YouTube video ids. Its id, its source and any other
/// field are left out, so it gets a fresh id of its own. Null when it is
/// not a playlist.
Map<String, dynamic>? ondeaSafeSharedPlaylist(Object? decoded) {
  if (decoded is! Map) return null;
  final rawTitle = decoded['title'];
  if (rawTitle is! String) return null;
  var title = rawTitle.replaceAll(_unsafeChars, '').trim();
  if (title.isEmpty) return null;
  if (title.runes.length > ondeaSharedPlaylistMaxTitle) {
    title = String.fromCharCodes(
      title.runes.take(ondeaSharedPlaylistMaxTitle),
    ).trimRight();
  }
  final list = decoded['list'];
  if (list is! List) return null;
  final ids = <String>[];
  final seen = <String>{};
  for (final id in list) {
    if (ids.length == ondeaSharedPlaylistMaxSongs) break;
    if (id is String && _videoId.hasMatch(id) && seen.add(id)) ids.add(id);
  }
  final image = ondeaSafeCoverUrl(
    decoded['image'] is String ? decoded['image'] as String : null,
  );
  return {
    'title': title,
    'image': ?image,
    'source': 'user-created',
    'list': ids,
  };
}
