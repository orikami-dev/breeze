/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/explore/explore_models.dart';

/// Reads YouTube Music browse answers (charts, moods and genres, a mood or
/// genre page, new releases) into [ExploreSection]s. Everything is checked:
/// unknown shapes are skipped, ids must be plain, artwork must be https.

/// Shelves that hold a list of entries, in the order of the page.
const _shelfKeys = [
  'musicCarouselShelfRenderer',
  'gridRenderer',
  'musicShelfRenderer',
  'musicPlaylistShelfRenderer',
];

List<ExploreSection> parseExploreSections(
  Object? root, {
  String fallbackTitle = '',
  int maxItemsPerSection = 60,
}) {
  final sections = <ExploreSection>[];
  void visit(Object? node, int depth) {
    if (depth > 40) return;
    if (node is List) {
      for (final child in node) {
        visit(child, depth + 1);
      }
      return;
    }
    if (node is! Map) return;
    for (final key in _shelfKeys) {
      final shelf = node[key];
      if (shelf is Map) {
        final section = _parseShelf(shelf, fallbackTitle, maxItemsPerSection);
        if (section != null) sections.add(section);
        return;
      }
    }
    for (final value in node.values) {
      visit(value, depth + 1);
    }
  }

  visit(root, 0);
  return sections;
}

ExploreSection? _parseShelf(Map shelf, String fallbackTitle, int max) {
  final title =
      _runsText(
        _path(shelf, [
          'header',
          'musicCarouselShelfBasicHeaderRenderer',
          'title',
        ]),
      ) ??
      _runsText(_path(shelf, ['header', 'gridHeaderRenderer', 'title'])) ??
      _runsText(shelf['title']) ??
      fallbackTitle;
  final raw = shelf['contents'] ?? shelf['items'];
  if (raw is! List) return null;
  final seen = <String>{};
  final items = <ExploreItem>[];
  for (final entry in raw) {
    if (items.length >= max) break;
    final item = parseExploreItem(entry);
    if (item != null && seen.add('${item.kind.name}:${item.id}')) {
      items.add(item);
    }
  }
  if (items.isEmpty) return null;
  return ExploreSection(title: _clean(title, 120), items: items);
}

/// One entry of a shelf: a two-row card or a list row.
ExploreItem? parseExploreItem(Object? entry) {
  if (entry is! Map) return null;
  final twoRow = entry['musicTwoRowItemRenderer'];
  if (twoRow is Map) return _parseTwoRow(twoRow);
  final row = entry['musicResponsiveListItemRenderer'];
  if (row is Map) return _parseListRow(row);
  return null;
}

ExploreItem? _parseTwoRow(Map item) {
  final title = _runsText(item['title']);
  if (title == null || title.isEmpty) return null;
  final target =
      _target(item['navigationEndpoint']) ??
      _target(_path(item, ['title', 'runs', 0, 'navigationEndpoint']));
  if (target == null) return null;
  return ExploreItem(
    kind: target.$1,
    id: target.$2,
    title: _clean(title, 200),
    subtitle: _subtitle(item['subtitle']),
    image: _thumbnail(
      _path(item, ['thumbnailRenderer', 'musicThumbnailRenderer']),
    ),
    explicit: hasExplicitBadge(item),
  );
}

ExploreItem? _parseListRow(Map item) {
  final columns = item['flexColumns'];
  if (columns is! List || columns.isEmpty) return null;
  Object? column(int i) => i < columns.length
      ? _path(columns[i], ['musicResponsiveListItemFlexColumnRenderer', 'text'])
      : null;
  final title = _runsText(column(0));
  if (title == null || title.isEmpty) return null;

  final videoId =
      _path(item, ['playlistItemData', 'videoId']) ??
      _path(column(0), [
        'runs',
        0,
        'navigationEndpoint',
        'watchEndpoint',
        'videoId',
      ]) ??
      _path(item, [
        'overlay',
        'musicItemThumbnailOverlayRenderer',
        'content',
        'musicPlayButtonRenderer',
        'playNavigationEndpoint',
        'watchEndpoint',
        'videoId',
      ]);
  final target = videoId is String && isSafeBrowseId(videoId)
      ? (ExploreKind.song, videoId)
      : _target(item['navigationEndpoint']) ??
            _target(_path(column(0), ['runs', 0, 'navigationEndpoint']));
  if (target == null) return null;
  return ExploreItem(
    kind: target.$1,
    id: target.$2,
    title: _clean(title, 200),
    subtitle: _subtitle(column(1)),
    image: _thumbnail(_path(item, ['thumbnail', 'musicThumbnailRenderer'])),
    explicit: hasExplicitBadge(item),
  );
}

/// Breeze 2.3: YouTube Music's « E » badge on a list row (`badges`) or a
/// card (`subtitleBadges`): a `musicInlineBadgeRenderer` whose icon is
/// `MUSIC_EXPLICIT_BADGE`. The icon type is read, not the label, which is
/// translated.
bool hasExplicitBadge(Object? renderer) {
  if (renderer is! Map) return false;
  for (final key in const ['badges', 'subtitleBadges']) {
    final badges = renderer[key];
    if (badges is! List) continue;
    for (final badge in badges.take(8)) {
      final type = _path(badge, [
        'musicInlineBadgeRenderer',
        'icon',
        'iconType',
      ]);
      if (type == 'MUSIC_EXPLICIT_BADGE') return true;
    }
  }
  return false;
}

/// What a navigation endpoint opens: a release, a playlist, an artist or a
/// song, with its id.
(ExploreKind, String)? _target(Object? endpoint) {
  if (endpoint is! Map) return null;
  final browse = endpoint['browseEndpoint'];
  if (browse is Map) {
    final id = browse['browseId'];
    if (id is! String) return null;
    final pageType = _path(browse, [
      'browseEndpointContextSupportedConfigs',
      'browseEndpointContextMusicConfig',
      'pageType',
    ]);
    if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' || id.startsWith('MPRE')) {
      return isSafeBrowseId(id) ? (ExploreKind.album, id) : null;
    }
    if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
        pageType == 'MUSIC_PAGE_TYPE_USER_CHANNEL' ||
        id.startsWith('UC')) {
      return isSafeBrowseId(id) ? (ExploreKind.artist, id) : null;
    }
    if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' || id.startsWith('VL')) {
      final playlistId = id.startsWith('VL') ? id.substring(2) : id;
      return isSafeBrowseId(playlistId)
          ? (ExploreKind.playlist, playlistId)
          : null;
    }
    return null;
  }
  final watch = endpoint['watchEndpoint'];
  if (watch is Map) {
    final videoId = watch['videoId'];
    if (videoId is String && isSafeBrowseId(videoId)) {
      return (ExploreKind.song, videoId);
    }
    final playlistId = watch['playlistId'];
    if (playlistId is String && isSafeBrowseId(playlistId)) {
      return (ExploreKind.playlist, playlistId);
    }
  }
  final watchPlaylist = endpoint['watchPlaylistEndpoint'];
  if (watchPlaylist is Map) {
    final playlistId = watchPlaylist['playlistId'];
    if (playlistId is String && isSafeBrowseId(playlistId)) {
      return (ExploreKind.playlist, playlistId);
    }
  }
  return null;
}

/// The "Moods & genres" page: one button per category, grouped by grid.
List<ExploreCategory> parseMoodsAndGenres(Object? root) {
  final categories = <ExploreCategory>[];
  final seen = <String>{};

  void addButton(Object? entry, String? group) {
    final button = entry is Map ? entry['musicNavigationButtonRenderer'] : null;
    if (button is! Map) return;
    final title = _runsText(button['buttonText']);
    final params = _path(button, ['clickCommand', 'browseEndpoint', 'params']);
    if (title == null || title.isEmpty || params is! String) return;
    if (!isSafeParams(params) || !seen.add(params)) return;
    final color = _path(button, ['solid', 'leftStripeColor']);
    categories.add(
      ExploreCategory(
        title: _clean(title, 60),
        params: params,
        color: color is int ? color : null,
        group: group,
      ),
    );
  }

  void visit(Object? node, String? group, int depth) {
    if (depth > 40) return;
    if (node is List) {
      for (final child in node) {
        visit(child, group, depth + 1);
      }
      return;
    }
    if (node is! Map) return;
    if (node['musicNavigationButtonRenderer'] is Map) {
      addButton(node, group);
      return;
    }
    final grid = node['gridRenderer'];
    if (grid is Map) {
      final title = _runsText(
        _path(grid, ['header', 'gridHeaderRenderer', 'title']),
      );
      visit(
        grid['items'],
        title == null ? group : _clean(title, 60),
        depth + 1,
      );
      return;
    }
    for (final value in node.values) {
      visit(value, group, depth + 1);
    }
  }

  visit(root, null, 0);
  return categories;
}

// ------------------------------------------------------------------ helpers

Object? _path(Object? node, List<Object> keys) {
  var current = node;
  for (final key in keys) {
    if (key is int) {
      if (current is! List || key >= current.length) return null;
      current = current[key];
    } else {
      if (current is! Map) return null;
      current = current[key];
    }
  }
  return current;
}

String? _runsText(Object? node) {
  if (node is! Map) return null;
  final simple = node['simpleText'];
  if (simple is String) return simple.trim();
  final runs = node['runs'];
  if (runs is! List) return null;
  final text = runs
      .whereType<Map>()
      .map((run) => run['text'])
      .whereType<String>()
      .join();
  return text.trim();
}

String? _subtitle(Object? node) {
  final text = _runsText(node);
  if (text == null || text.isEmpty) return null;
  return _clean(text, 160);
}

String? _thumbnail(Object? musicThumbnailRenderer) {
  final thumbnails = _path(musicThumbnailRenderer, ['thumbnail', 'thumbnails']);
  if (thumbnails is! List) return null;
  for (final thumbnail in thumbnails.reversed) {
    var url = thumbnail is Map ? thumbnail['url'] : null;
    if (url is! String) continue;
    if (url.startsWith('//')) url = 'https:$url';
    if (isSafeImageUrl(url)) return url;
  }
  return null;
}

String _clean(String text, int max) {
  final single = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return single.length <= max ? single : '${single.substring(0, max - 1)}…';
}
