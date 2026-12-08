/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/ongaku/sources/source_ids.dart';

/// The free and legal music catalogues (Breeze 2.1). [id] is the
/// `<source>` part of their song ids (`src:audius:<id>`).
enum FreeCatalogue {
  audius('audius', 'Audius', 'https://audius.co'),
  jamendo('jamendo', 'Jamendo', 'https://www.jamendo.com');

  const FreeCatalogue(this.id, this.label, this.homepage);

  final String id;

  /// Brand name, shown as is in every language.
  final String label;
  final String homepage;

  static FreeCatalogue? byId(Object? id) {
    for (final c in values) {
      if (c.id == id) return c;
    }
    return null;
  }
}

/// What a collection of a catalogue is.
enum CatalogueCollectionKind { artist, album, playlist }

/// A playable track of a catalogue, already checked (streamable, no
/// purchase or token gate, https artwork).
class CatalogueTrack {
  const CatalogueTrack({
    required this.catalogue,
    required this.id,
    required this.title,
    required this.artist,
    this.artistId,
    this.album,
    this.albumId,
    this.duration,
    this.smallImage,
    this.image,
    this.largeImage,
    this.pageUrl,
    this.license,
    this.position,
  });

  final FreeCatalogue catalogue;
  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final String? album;
  final String? albumId;

  /// Seconds.
  final int? duration;
  final String? smallImage;
  final String? image;
  final String? largeImage;

  /// The track's own page on the catalogue's site (attribution backlink).
  final String? pageUrl;

  /// Creative Commons licence address (Jamendo).
  final String? license;

  /// Track number inside its album (Jamendo).
  final int? position;

  String get songId => ondeaSourceSongId(catalogue.id, id);

  /// Musify's song map: plays, likes and playlists like any song.
  Map<String, dynamic> toSong() {
    final medium = image ?? largeImage ?? smallImage ?? '';
    return {
      'id': songId,
      'ytid': songId,
      'source': catalogue.id,
      'title': title,
      'artist': artist,
      'image': medium,
      'lowResImage': smallImage ?? medium,
      'highResImage': largeImage ?? medium,
      'duration': ?duration,
      'album': ?album,
      'sourceUrl': ?pageUrl,
      'license': ?license,
      'isLive': false,
    };
  }

  Map<String, Object?> toJson() => {
    'c': catalogue.id,
    'id': id,
    'title': title,
    'artist': artist,
    'artistId': artistId,
    'album': album,
    'albumId': albumId,
    'duration': duration,
    'small': smallImage,
    'image': image,
    'large': largeImage,
    'page': pageUrl,
    'license': license,
    'position': position,
  };

  /// Reads back [toJson] (the cache), with the same checks as the network.
  static CatalogueTrack? fromJson(Object? json) {
    if (json is! Map) return null;
    final catalogue = FreeCatalogue.byId(json['c']);
    final id = catalogueId(json['id']);
    final title = catalogueText(json['title']);
    if (catalogue == null || id == null || title == null) return null;
    return CatalogueTrack(
      catalogue: catalogue,
      id: id,
      title: title,
      artist: catalogueText(json['artist']) ?? '',
      artistId: catalogueId(json['artistId']),
      album: catalogueText(json['album']),
      albumId: catalogueId(json['albumId']),
      duration: catalogueSeconds(json['duration']),
      smallImage: catalogueImage(json['small']),
      image: catalogueImage(json['image']),
      largeImage: catalogueImage(json['large']),
      pageUrl: catalogueImage(json['page']),
      license: catalogueImage(json['license']),
      position: json['position'] is int ? json['position'] as int : null,
    );
  }
}

/// An artist, album or playlist of a catalogue.
class CatalogueCollection {
  const CatalogueCollection({
    required this.catalogue,
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle,
    this.image,
    this.pageUrl,
    this.trackCount,
  });

  final FreeCatalogue catalogue;
  final CatalogueCollectionKind kind;
  final String id;
  final String title;

  /// The artist of an album or playlist.
  final String? subtitle;
  final String? image;
  final String? pageUrl;
  final int? trackCount;

  Map<String, Object?> toJson() => {
    'c': catalogue.id,
    'k': kind.name,
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'image': image,
    'page': pageUrl,
    'count': trackCount,
  };

  static CatalogueCollection? fromJson(Object? json) {
    if (json is! Map) return null;
    final catalogue = FreeCatalogue.byId(json['c']);
    final kind = CatalogueCollectionKind.values
        .where((k) => k.name == json['k'])
        .firstOrNull;
    final id = catalogueId(json['id']);
    final title = catalogueText(json['title']);
    if (catalogue == null || kind == null || id == null || title == null) {
      return null;
    }
    return CatalogueCollection(
      catalogue: catalogue,
      kind: kind,
      id: id,
      title: title,
      subtitle: catalogueText(json['subtitle']),
      image: catalogueImage(json['image']),
      pageUrl: catalogueImage(json['page']),
      trackCount: json['count'] is int ? json['count'] as int : null,
    );
  }
}

/// What one catalogue search found.
class CatalogueSearchResult {
  const CatalogueSearchResult({
    this.tracks = const [],
    this.artists = const [],
    this.albums = const [],
    this.playlists = const [],
  });

  static const empty = CatalogueSearchResult();

  final List<CatalogueTrack> tracks;
  final List<CatalogueCollection> artists;
  final List<CatalogueCollection> albums;
  final List<CatalogueCollection> playlists;

  List<CatalogueCollection> get collections => [
    ...artists,
    ...albums,
    ...playlists,
  ];

  bool get isEmpty => tracks.isEmpty && collections.isEmpty;

  /// Several catalogues' results, interleaved so each one shows near the
  /// top.
  static CatalogueSearchResult merge(List<CatalogueSearchResult> results) {
    List<T> mix<T>(List<T> Function(CatalogueSearchResult) of) {
      final lists = results.map(of).toList();
      final out = <T>[];
      for (var i = 0; lists.any((l) => i < l.length); i++) {
        for (final list in lists) {
          if (i < list.length) out.add(list[i]);
        }
      }
      return out;
    }

    return CatalogueSearchResult(
      tracks: mix((r) => r.tracks),
      artists: mix((r) => r.artists),
      albums: mix((r) => r.albums),
      playlists: mix((r) => r.playlists),
    );
  }
}

// Field checks shared by the parsers.

final _unsafeChars = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);
final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// An id made of letters, digits, `_` and `-` (numbers accepted), or null.
String? catalogueId(Object? value) {
  final text = value is int ? '$value' : value;
  return text is String && _idPattern.hasMatch(text) ? text : null;
}

/// Display text: control and direction characters removed, trimmed, cut
/// at [max] characters; null when empty.
String? catalogueText(Object? value, {int max = 200}) {
  if (value is! String) return null;
  var text = value.replaceAll(_unsafeChars, '').trim();
  if (text.isEmpty) return null;
  if (text.runes.length > max) {
    text = String.fromCharCodes(text.runes.take(max)).trimRight();
  }
  return text;
}

/// A duration in seconds, between 1 s and 12 h, or null.
int? catalogueSeconds(Object? value) {
  final n = value is num ? value : num.tryParse('${value ?? ''}');
  if (n == null || !n.isFinite) return null;
  final s = n.round();
  return s > 0 && s <= 12 * 3600 ? s : null;
}

/// An https address (pictures, pages), or null.
String? catalogueImage(Object? value) =>
    ondeaSafeCoverUrl(value is String ? value : null);

/// A whole number ≥ 0, or null.
int? catalogueCount(Object? value) => value is int && value >= 0 ? value : null;
