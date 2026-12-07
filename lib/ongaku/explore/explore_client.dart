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

import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_parser.dart';
import 'package:musify/ongaku/navigation/ondea_cache.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Where Explore reads its content. Replaced by a fake in tests.
abstract class ExploreSource {
  /// YouTube Music's "Moods & genres" buttons.
  Future<List<ExploreCategory>> moodsAndGenres(String hl);

  /// The playlists of one mood or genre.
  Future<List<ExploreSection>> category(String params, String hl);

  /// Charts of a country (ISO code, `ZZ` for the whole world).
  Future<List<ExploreSection>> charts(String country, String hl);

  /// New albums and singles.
  Future<List<ExploreSection>> newReleases(String hl);

  /// Playlists found by a plain search, for tiles without a category.
  Future<List<ExploreSection>> searchPlaylists(String query);
}

ExploreSource ondeaExploreSource = YoutubeMusicExploreSource();

/// Network timeout of one Explore request.
const exploreRequestTimeout = Duration(seconds: 15);

final _language = RegExp(r'^[a-z]{2,3}$');
final _country = RegExp(r'^[A-Z]{2}$');

/// A language code the requests accept, English otherwise.
String exploreLanguage(String? code) =>
    code != null && _language.hasMatch(code) ? code : 'en';

/// A country code the chart requests accept, the whole world otherwise.
String exploreCountry(String? code) =>
    code != null && _country.hasMatch(code) ? code : 'ZZ';

/// Reads YouTube Music's browse pages (the `WEB_REMIX` client, like Musify's
/// artist pages) and its search.
class YoutubeMusicExploreSource implements ExploreSource {
  YoutubeMusicExploreSource({YoutubeHttpClient? httpClient})
    : _client = httpClient;

  /// Created on first use, so Explore costs nothing until it is opened.
  YoutubeHttpClient? _client;

  YoutubeHttpClient get _http => _client ??= YoutubeHttpClient();

  Future<Map<String, dynamic>> _browse(
    String browseId, {
    required String hl,
    String? gl,
    String? params,
    Map<String, dynamic>? formData,
  }) async {
    final answer = await _http
        .sendPost('browse', {
          'context': {
            'client': {
              'clientName': 'WEB_REMIX',
              'clientVersion': '1.20240101.01.00',
              'hl': exploreLanguage(hl),
              if (gl != null) 'gl': gl,
            },
          },
          'browseId': browseId,
          'params': ?params,
          'formData': ?formData,
        })
        .timeout(exploreRequestTimeout);
    return answer;
  }

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async {
    final root = await _browse('FEmusic_moods_and_genres', hl: hl);
    return parseMoodsAndGenres(root);
  }

  @override
  Future<List<ExploreSection>> category(String params, String hl) async {
    if (!isSafeParams(params)) return const [];
    final root = await _browse(
      'FEmusic_moods_and_genres_category',
      hl: hl,
      params: params,
    );
    return parseExploreSections(root);
  }

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async {
    final code = exploreCountry(country);
    final root = await _browse(
      'FEmusic_charts',
      hl: hl,
      gl: code == 'ZZ' ? null : code,
      formData: {
        'selectedValues': [code],
      },
    );
    return parseExploreSections(root);
  }

  @override
  Future<List<ExploreSection>> newReleases(String hl) async {
    // The "See all" grid first; the explore page holds the same shelf.
    for (final id in ['FEmusic_new_releases_albums', 'FEmusic_explore']) {
      try {
        final sections = parseExploreSections(await _browse(id, hl: hl));
        final releases = [
          for (final section in sections)
            if (section.items.any((i) => i.kind == ExploreKind.album)) section,
        ];
        if (releases.isNotEmpty) return releases;
      } on TimeoutException {
        rethrow;
      } catch (_) {
        continue;
      }
    }
    return const [];
  }

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final results = await ytClient.search
        .searchContent(trimmed, filter: TypeFilters.playlist)
        .timeout(exploreRequestTimeout);
    final items = <ExploreItem>[];
    for (final result in results.whereType<SearchPlaylist>()) {
      final id = result.id.value;
      if (!isSafeBrowseId(id) || result.title.trim().isEmpty) continue;
      final image = result.thumbnails.isEmpty
          ? null
          : result.thumbnails.last.url.toString();
      items.add(
        ExploreItem(
          kind: ExploreKind.playlist,
          id: id,
          title: result.title.trim(),
          image: image != null && isSafeImageUrl(image) ? image : null,
        ),
      );
    }
    return items.isEmpty
        ? const []
        : [ExploreSection(title: trimmed, items: items)];
  }
}

/// How long Explore content is shown before it is fetched again.
const exploreFreshFor = Duration(hours: 6);

/// Sections saved under [key], shown before (or instead of) a fresh load.
List<ExploreSection>? cachedSections(String key) {
  final raw = OndeaCache.read(key);
  if (raw is! List) return null;
  final sections = [for (final s in raw) ?ExploreSection.fromJson(s)];
  return sections.isEmpty ? null : sections;
}

Future<void> saveSections(String key, List<ExploreSection> sections) =>
    OndeaCache.write(key, [for (final s in sections) s.toJson()]);

List<ExploreCategory>? cachedCategories(String key) {
  final raw = OndeaCache.read(key);
  if (raw is! List) return null;
  final categories = [for (final c in raw) ?ExploreCategory.fromJson(c)];
  return categories.isEmpty ? null : categories;
}

Future<void> saveCategories(String key, List<ExploreCategory> categories) =>
    OndeaCache.write(key, [for (final c in categories) c.toJson()]);

/// Cache keys of the Explore screens.
abstract final class ExploreKeys {
  static String moods(String hl) => 'ondea_explore_moods_v1_$hl';
  static String charts(String country, String hl) =>
      'ondea_explore_charts_v1_${hl}_$country';
  static String releases(String hl) => 'ondea_explore_releases_v1_$hl';
  static String category(String params, String hl) =>
      'ondea_explore_category_v1_${hl}_${stableHash(params)}';
  static String search(String query) =>
      'ondea_explore_search_v1_${stableHash(query.toLowerCase())}';
}

/// FNV-1a: the same short key for the same text on every run.
String stableHash(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16);
}
