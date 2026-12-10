/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// What an Explore entry opens.
enum ExploreKind { playlist, album, artist, song }

/// A playlist, release, artist or song listed by YouTube Music's browse
/// pages (charts, moods and genres, new releases).
class ExploreItem {
  const ExploreItem({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle,
    this.image,
    this.explicit = false,
  });

  final ExploreKind kind;

  /// Playlist id (without `VL`), release browse id (`MPRE...`), artist
  /// channel id (`UC...`) or video id.
  final String id;
  final String title;
  final String? subtitle;

  /// An https artwork URL, when YouTube Music gives one.
  final String? image;

  /// Breeze 2.3: YouTube Music shows its « E » badge (explicit).
  final bool explicit;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'id': id,
    'title': title,
    'subtitle': ?subtitle,
    'image': ?image,
    if (explicit) 'explicit': true,
  };

  static ExploreItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = ExploreKind.values
        .where((k) => k.name == raw['kind'])
        .firstOrNull;
    final id = raw['id'];
    final title = raw['title'];
    if (kind == null || id is! String || title is! String) return null;
    if (!isSafeBrowseId(id) || title.trim().isEmpty) return null;
    final image = raw['image'];
    final subtitle = raw['subtitle'];
    return ExploreItem(
      kind: kind,
      id: id,
      title: title,
      subtitle: subtitle is String ? subtitle : null,
      image: image is String && isSafeImageUrl(image) ? image : null,
      explicit: raw['explicit'] == true,
    );
  }

  /// The map Musify's pages expect for a playlist or a release.
  Map<String, dynamic> toPlaylistMap() => {
    'ytid': id,
    'title': title,
    'image': ?image,
    if (subtitle != null) 'artist': subtitle,
    'source': kind == ExploreKind.album ? 'youtube-album' : 'youtube',
    if (kind == ExploreKind.album) 'isAlbum': true,
    'list': <Map>[],
  };

  /// The map Musify's player expects for a song.
  Map<String, dynamic> toSongMap() => {
    'ytid': id,
    'title': title,
    'artist': subtitle ?? '',
    'image': image ?? '',
    'lowResImage': image ?? '',
    'highResImage': image ?? '',
    'isLive': false,
    if (explicit) 'explicit': true, // Breeze 2.3
  };
}

/// A titled list of entries ("Top songs", "New albums & singles"...).
class ExploreSection {
  const ExploreSection({required this.title, required this.items});

  final String title;
  final List<ExploreItem> items;

  Map<String, dynamic> toJson() => {
    'title': title,
    'items': [for (final item in items) item.toJson()],
  };

  static ExploreSection? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['title'];
    final items = raw['items'];
    if (title is! String || items is! List) return null;
    final parsed = [for (final item in items) ?ExploreItem.fromJson(item)];
    if (parsed.isEmpty) return null;
    return ExploreSection(title: title, items: parsed);
  }
}

/// A YouTube Music "Moods & genres" button.
class ExploreCategory {
  const ExploreCategory({
    required this.title,
    required this.params,
    this.color,
    this.group,
  });

  final String title;

  /// Opaque browse parameters of the category page.
  final String params;

  /// ARGB stripe colour YouTube Music shows next to the button.
  final int? color;

  /// The grid the button is in ("Moods & moments", "Genres"...).
  final String? group;

  Map<String, dynamic> toJson() => {
    'title': title,
    'params': params,
    'color': ?color,
    'group': ?group,
  };

  static ExploreCategory? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['title'];
    final params = raw['params'];
    if (title is! String || params is! String) return null;
    if (title.trim().isEmpty || !isSafeParams(params)) return null;
    final color = raw['color'];
    final group = raw['group'];
    return ExploreCategory(
      title: title,
      params: params,
      color: color is int ? color : null,
      group: group is String ? group : null,
    );
  }
}

final _browseId = RegExp(r'^[A-Za-z0-9_-]{2,80}$');
final _params = RegExp(r'^[A-Za-z0-9_%=+/-]{4,400}$');

/// Ids that go into routes and requests: letters, digits, `_` and `-`.
bool isSafeBrowseId(String id) => _browseId.hasMatch(id);

/// Opaque browse parameters (base64 with URL-safe characters).
bool isSafeParams(String params) => _params.hasMatch(params);

/// Artwork must come over https from a host with a name.
bool isSafeImageUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}
