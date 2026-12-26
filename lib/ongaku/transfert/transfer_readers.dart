/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/utilities/formatter.dart' show returnSongLayout;

/// A playlist read from its service, before its songs are looked up.
class TransferSource {
  const TransferSource({
    required this.link,
    this.name,
    this.image,
    this.tracks = const [],
    this.songs,
  });

  /// The link as read (a short link is followed first).
  final PlaylistLink link;
  final String? name;
  final String? image;

  /// Songs to look up on YouTube Music.
  final List<ImportedTrack> tracks;

  /// Songs that are already YouTube songs (a YouTube playlist): nothing to
  /// look up.
  final List<Map<String, dynamic>>? songs;

  int get total => songs?.length ?? tracks.length;
}

/// Follows short links and reads playlists.
abstract class TransferReader {
  /// [link] itself, or for a short link the playlist it leads to.
  /// Throws [PlaylistImportException] (`invalidLink`) when it leads to
  /// something else.
  Future<PlaylistLink> resolve(PlaylistLink link);

  /// Throws [PlaylistImportException].
  Future<TransferSource> read(PlaylistLink link);
}

const _desktopAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0 Safari/537.36';
const _hopTimeout = Duration(seconds: 12);
const _pageLimit = 4 * 1024 * 1024;

/// Follows a share link (`spotify.link`, `deezer.page.link`,
/// `on.soundcloud.com`...) to the playlist it opens, https only, at most six
/// redirects. Pages that redirect with a script are searched for a link of
/// the same service. Null when it leads to no playlist.
Future<PlaylistLink?> resolveShortLink(
  PlaylistLink link, {
  required http.Client client,
}) async {
  var current = Uri.parse(link.url);
  for (var hop = 0; hop < 6; hop++) {
    if (current.scheme == 'http') current = current.replace(scheme: 'https');
    if (current.scheme != 'https' || !isPublicHost(current.host)) return null;
    final request = http.Request('GET', current)
      ..followRedirects = false
      // A desktop browser is sent to the web page, not to the app store.
      ..headers['User-Agent'] = _desktopAgent
      ..headers['Accept-Language'] = 'en';
    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(_hopTimeout);
    } catch (e) {
      throw PlaylistImportException(ImportError.network, e);
    }
    final location = response.headers['location'];
    if (location != null &&
        response.statusCode >= 300 &&
        response.statusCode < 400) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      current = current.resolve(location);
      final parsed = parsePlaylistUrl(current.toString());
      if (parsed != null && !parsed.short) return parsed;
      continue;
    }
    if (response.statusCode >= 400) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      throw PlaylistImportException(
        response.statusCode == 404 ? ImportError.notFound : ImportError.network,
        response.statusCode,
      );
    }
    final body = await _readLimited(response.stream);
    return linkInPage(body, link.service);
  }
  return null;
}

/// Whether a redirect may lead to [host]: a name on the internet, not an
/// address of the phone's own network.
bool isPublicHost(String host) {
  final h = host.toLowerCase();
  if (h.isEmpty || !h.contains('.')) return false;
  if (h == 'localhost' || h.endsWith('.local') || h.endsWith('.localhost')) {
    return false;
  }
  // IP addresses (v4, and v6 between brackets or with colons).
  if (RegExp(r'^[\d.]+$').hasMatch(h) || h.contains(':')) return false;
  return true;
}

/// The first playlist link of [service] in a web page (a share page that
/// redirects with a script or a meta tag).
PlaylistLink? linkInPage(String page, MusicService service) {
  final text = page.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
  for (final candidate in extractLinks(text)) {
    final parsed = parsePlaylistUrl(candidate);
    if (parsed != null && !parsed.short && parsed.service == service) {
      return parsed;
    }
  }
  return null;
}

Future<String> _readLimited(Stream<List<int>> stream) async {
  final bytes = <int>[];
  try {
    await for (final chunk in stream.timeout(_hopTimeout)) {
      bytes.addAll(chunk);
      if (bytes.length > _pageLimit) break;
    }
  } on TimeoutException {
    // Read what came.
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// Reads playlists with Ondéa's existing import (`playlist_sources.dart`)
/// for Spotify, Deezer, Apple Music and SoundCloud, with YouTube's own
/// client for YouTube playlists, and from the public page's schema.org
/// data for TIDAL, Amazon Music and Qobuz.
class OndeaTransferReader implements TransferReader {
  OndeaTransferReader({http.Client Function()? clientFactory})
    : _newClient = clientFactory ?? http.Client.new;

  final http.Client Function() _newClient;

  /// Longest time a whole playlist may take to read (long playlists are
  /// read a hundred songs at a time).
  static const readTimeout = Duration(minutes: 3);

  @override
  Future<PlaylistLink> resolve(PlaylistLink link) async {
    if (!link.short) return link;
    final client = _newClient();
    try {
      final resolved = await resolveShortLink(link, client: client);
      if (resolved == null) {
        throw const PlaylistImportException(ImportError.invalidLink);
      }
      return resolved;
    } finally {
      client.close();
    }
  }

  @override
  Future<TransferSource> read(PlaylistLink link) async {
    if (link.short) return read(await resolve(link));
    if (link.service == MusicService.youtube ||
        link.service == MusicService.youtubeMusic) {
      return _youtube(link).timeout(
        readTimeout,
        onTimeout: () =>
            throw const PlaylistImportException(ImportError.network, 'timeout'),
      );
    }
    final client = _newClient();
    try {
      final playlist = await _read(link, client).timeout(
        readTimeout,
        onTimeout: () =>
            throw const PlaylistImportException(ImportError.network, 'timeout'),
      );
      return TransferSource(
        link: link,
        name: playlist.name,
        image: playlist.image,
        tracks: playlist.tracks,
      );
    } finally {
      // Also stops the requests still running after a timeout.
      client.close();
    }
  }

  Future<ImportedPlaylist> _read(PlaylistLink link, http.Client client) =>
      switch (link.service) {
        MusicService.spotify => fetchSpotifyPlaylist(link.url, client: client),
        MusicService.deezer => fetchDeezerPlaylist(link.url, client: client),
        MusicService.appleMusic => fetchAppleMusicPlaylist(
          link.url,
          client: client,
        ),
        MusicService.soundCloud => fetchSoundCloudPlaylist(
          link.url,
          client: client,
        ),
        MusicService.tidal ||
        MusicService.amazonMusic ||
        MusicService.qobuz => fetchPublicPlaylistPage(link.url, client: client),
        MusicService.file ||
        MusicService.youtube ||
        MusicService.youtubeMusic => throw StateError(
          'YouTube playlists are read by _youtube',
        ),
      };

  /// A YouTube playlist is already made of YouTube songs: read as it is.
  Future<TransferSource> _youtube(PlaylistLink link) async {
    final String title;
    String? image;
    try {
      final playlist = await ytClient.playlists.get(link.id);
      title = playlist.title;
      try {
        image = playlist.thumbnails.highResUrl;
      } catch (_) {}
    } catch (e) {
      throw PlaylistImportException(ImportError.notFound, e);
    }
    final songs = <Map<String, dynamic>>[];
    try {
      // A safety cap, as for the other services.
      await for (final video
          in ytClient.playlists.getVideos(link.id).take(5000)) {
        songs.add(
          Map<String, dynamic>.from(returnSongLayout(songs.length, video)),
        );
      }
    } catch (e) {
      if (songs.isEmpty) throw PlaylistImportException(ImportError.network, e);
    }
    if (songs.isEmpty) {
      throw const PlaylistImportException(ImportError.privateOrEmpty);
    }
    return TransferSource(
      link: link,
      name: title.trim().isEmpty ? null : title.trim(),
      image: image,
      songs: songs,
    );
  }
}

const _mobileAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36';

/// Reads a playlist from the schema.org data of its public web page
/// (TIDAL, Amazon Music, Qobuz). Services that build their page in the
/// browser give no songs: `privateOrEmpty`, and the message suggests a
/// file export.
Future<ImportedPlaylist> fetchPublicPlaylistPage(
  String link, {
  required http.Client client,
}) async {
  final uri = Uri.tryParse(link);
  if (uri == null || uri.scheme != 'https') {
    throw const PlaylistImportException(ImportError.invalidLink);
  }
  final http.Response response;
  try {
    response = await client
        .get(
          uri,
          headers: {'User-Agent': _mobileAgent, 'Accept-Language': 'en'},
        )
        .timeout(const Duration(seconds: 20));
  } catch (e) {
    throw PlaylistImportException(ImportError.network, e);
  }
  if (response.statusCode == 404) {
    throw const PlaylistImportException(ImportError.notFound);
  }
  if (response.statusCode != 200) {
    throw PlaylistImportException(ImportError.network, response.statusCode);
  }
  if (response.bodyBytes.length > _pageLimit * 2) {
    throw const PlaylistImportException(ImportError.notFound);
  }
  final playlist = parsePublicPlaylistPage(
    utf8.decode(response.bodyBytes, allowMalformed: true),
  );
  if (playlist.tracks.isEmpty) {
    throw const PlaylistImportException(ImportError.privateOrEmpty);
  }
  return playlist;
}

/// Name, cover and songs of a page describing a playlist or an album with
/// schema.org data (`MusicPlaylist` / `MusicAlbum` and their `track`s),
/// with the page's share title and picture as fallbacks.
ImportedPlaylist parsePublicPlaylistPage(String page) {
  final document = html.parse(page);
  String? meta(String property) {
    final value = document
        .querySelector('meta[property="$property"]')
        ?.attributes['content']
        ?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  String? name;
  String? image;
  final tracks = <ImportedTrack>[];

  String? text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  String artistOf(Map node) {
    final by = node['byArtist'] ?? node['artist'];
    if (by is Map) return text(by['name']) ?? '';
    if (by is List) {
      return by
          .whereType<Map>()
          .map((a) => text(a['name']))
          .whereType<String>()
          .join(', ');
    }
    return text(by) ?? '';
  }

  void addTrack(Object? node, String fallbackArtist) {
    if (node is Map && node['item'] is Map) node = node['item'];
    if (node is! Map) return;
    final title = text(node['name']);
    if (title == null) return;
    final artist = artistOf(node);
    tracks.add(ImportedTrack(title, artist.isEmpty ? fallbackArtist : artist));
  }

  void visit(Object? node) {
    if (node is List) {
      node.forEach(visit);
      return;
    }
    if (node is! Map) return;
    final type = node['@type'];
    final types = type is List ? type : [type];
    if (types.contains('MusicPlaylist') || types.contains('MusicAlbum')) {
      name ??= text(node['name']);
      final picture = node['image'];
      image ??= picture is List ? text(picture.firstOrNull) : text(picture);
      final albumArtist = artistOf(node);
      var list = node['track'] ?? node['tracks'];
      if (list is Map) list = list['itemListElement'] ?? list;
      if (list is List && tracks.isEmpty) {
        for (final item in list) {
          addTrack(item, albumArtist);
        }
      }
      return;
    }
    node.values.forEach(visit);
  }

  for (final script in document.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      visit(jsonDecode(script.text));
    } on FormatException {
      continue;
    }
  }
  return ImportedPlaylist(
    name ?? meta('og:title'),
    tracks,
    image: image ?? meta('og:image'),
  );
}
