/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show Listenable;
import 'package:musify/database/radio_stations.db.dart';
import 'package:musify/main.dart' show audioHandler, isFdroidBuild;
import 'package:musify/models/radio_model.dart';
import 'package:musify/ongaku/android/auto_radios.dart';
import 'package:musify/ongaku/android/auto_voice_search.dart';
import 'package:musify/ongaku/android/car_art.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/android_strings.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/routines/voice_best_result.dart'; // Breeze 2.5
import 'package:musify/ongaku/screens/ongaku_all_songs_page.dart'
    show indexLetter, librarySongs, sortKey;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/services/audio_service_android_auto.dart';
import 'package:musify/services/common_services.dart'
    show
        getRecommendedSongs,
        userLikedRadioStations,
        userLikedSongsList,
        userOfflineSongs;
import 'package:musify/services/playlists_manager.dart'
    show
        getLikedPlaylistItems,
        getUserCustomPlaylists,
        userCustomPlaylists,
        userLikedPlaylists,
        userPlaylistFolders;
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:rxdart/rxdart.dart';

/// Plays a station of the Radios tab.
typedef AutoRadioPlayer = Future<bool> Function(RadioStation station);

/// Android Auto browse tree for Ondéa, layered on upstream's browser.
///
/// Four tabs, each with its icon (Android Auto shows at most four, all
/// browsable): Accueil (shuffle the library, Up Next, For You, your
/// playlists), Bibliothèque (Playlists, Artists, Albums, Liked Songs, All
/// Songs, Local Files, Downloaded), Récents and Radios (favourite stations,
/// then Musify's fixed list). Song lists start with a Shuffle row; lists
/// longer than [pageSize] are split into pages (or sliced when the car asks
/// for a page). Artwork goes through a `content://` provider, the only
/// scheme the car loads. Voice requests ("joue X sur Ondéa") understand
/// playlists, albums, artists, radios and "mes titres aimés".
/// Everything else is served by upstream's [AndroidAutoBrowser].
class OngakuAutoBrowser extends AndroidAutoBrowser {
  OngakuAutoBrowser(
    this._ongakuHost, {
    AutoRadioPlayer? playRadio,
    Future<void> Function(bool enabled)? setShuffle,
    Future<List> Function()? recommendations,
  }) : _playRadioOverride = playRadio,
       _setShuffleOverride = setShuffle,
       _recommendationsOverride = recommendations,
       super(_ongakuHost);

  final AndroidAutoHost _ongakuHost;
  final AutoRadioPlayer? _playRadioOverride;
  final Future<void> Function(bool enabled)? _setShuffleOverride;
  final Future<List> Function()? _recommendationsOverride;

  /// Android Auto shows four tabs at most.
  static const maxTabs = 4;

  /// Longest list shown at once; longer ones are split into pages.
  static const pageSize = 100;

  static const _maxRecents = 100;
  static const _maxForYou = 12;
  static const _maxHomePlaylists = 8;
  static const _maxSearchExtras = 5;

  // Containers served by upstream (ids defined in audio_service_android_auto).
  static const _upstreamQueue = 'current_queue';
  static const _upstreamLiked = 'liked_songs';
  static const _upstreamPlaylists = 'playlists';
  static const _upstreamDownloaded = 'offline_songs';
  static const _upstreamRecent = 'recently_played';

  static const _home = 'ongaku_home';
  static const _library = 'ongaku_library';
  static const _radios = 'ongaku_radios';
  static const _radioPrefix = 'ongaku_radio:';
  static const _artists = 'ongaku_artists';
  static const _artistPrefix = 'ongaku_artist:';
  static const _albums = 'ongaku_albums';
  static const _albumPrefix = 'ongaku_album:';
  static const _allSongs = 'ongaku_all';
  static const _allSongPrefix = 'ongaku_all:';
  static const _forYouPrefix = 'ongaku_for_you:';
  static const _shufflePrefix = 'ongaku_shuffle:';
  static const _local = 'ongaku_local';
  static const _localSongPrefix = 'ongaku_local:';

  /// `ongaku_at:<index>:<container>`: a song of an artist or local album.
  static const _atPrefix = 'ongaku_at:';

  /// `ongaku_page:<n>:<container>`: page n of a long list.
  static const _pagePrefix = 'ongaku_page:';

  static const _groupTitle = 'android.media.browse.CONTENT_STYLE_GROUP_TITLE';
  static const _singleItemHint =
      'android.media.browse.CONTENT_STYLE_SINGLE_ITEM_HINT';
  static const _pageKey = 'android.media.browse.extra.PAGE';
  static const _pageSizeKey = 'android.media.browse.extra.PAGE_SIZE';

  List<Map> _allSongsCache = const [];
  List<Map> _forYouCache = const [];
  final Map<String, RadioStation> _radioCache = {};

  AndroidStrings get _strings =>
      AndroidStrings.forLanguage(languageSetting.languageCode);

  Uri _icon(String name) => androidDrawableUri(name, fdroid: isFdroidBuild);

  // ---------------------------------------------------------------------
  // Items

  MediaItem _folder(
    String id,
    String title,
    String icon, {
    String? subtitle,
    bool gridFolders = false,
    bool gridSongs = false,
  }) => MediaItem(
    id: id,
    title: title,
    displaySubtitle: subtitle,
    playable: false,
    artUri: _icon(icon),
    extras: {
      'isBrowsable': true,
      AndroidContentStyle.browsableHintKey: gridFolders
          ? AndroidContentStyle.gridItemHintValue
          : AndroidContentStyle.listItemHintValue,
      AndroidContentStyle.playableHintKey: gridSongs
          ? AndroidContentStyle.gridItemHintValue
          : AndroidContentStyle.listItemHintValue,
    },
  );

  /// The tabs: Accueil, Bibliothèque, Récents, Radios.
  List<MediaItem> _rootTabs() {
    final s = _strings;
    final tabs = [
      _folder(_home, s.home, 'ic_ongaku_auto_home', gridFolders: true),
      _folder(_library, s.library, 'ic_ongaku_auto_library'),
      _folder(_upstreamRecent, s.recents, 'ic_ongaku_auto_recent'),
      _folder(_radios, s.radios, 'ic_ongaku_auto_radio', gridSongs: true),
    ];
    assert(tabs.length <= maxTabs);
    return tabs;
  }

  List<MediaItem> _libraryFolders() {
    final s = _strings;
    return [
      _folder(
        _upstreamPlaylists,
        s.playlists,
        'ic_ongaku_auto_playlists',
        gridFolders: true,
      ),
      _folder(_artists, s.artists, 'ic_ongaku_auto_artist'),
      _folder(_albums, s.albums, 'ic_ongaku_auto_album', gridFolders: true),
      _folder(_upstreamLiked, s.liked, 'ic_ongaku_auto_liked'),
      _folder(_allSongs, s.allSongs, 'ic_ongaku_auto_all'),
      _folder(_local, s.localFiles, 'ic_ongaku_auto_local'),
      _folder(_upstreamDownloaded, s.downloaded, 'ic_ongaku_auto_downloads'),
    ];
  }

  MediaItem _songItem(Map song, String id) {
    final artist = song['artist']?.toString().trim() ?? '';
    return mapToMediaItem(song).copyWith(
      id: id,
      playable: true,
      displayTitle: song['title']?.toString(),
      displaySubtitle: artist.isEmpty ? appName : artist,
    );
  }

  MediaItem _localItem(Map song) =>
      _songItem(song, '$_localSongPrefix${song['ytid']}');

  List<MediaItem> _localItems(Iterable<Map> songs) => [
    for (final song in songs) _localItem(song),
  ];

  MediaItem _shuffleItem(String parent, {String? title, String? subtitle}) =>
      MediaItem(
        id: '$_shufflePrefix$parent',
        title: title ?? _strings.shuffle,
        displaySubtitle: subtitle,
        artUri: _icon('ic_ongaku_shuffle'),
      );

  MediaItem _grouped(MediaItem item, String group, {bool grid = false}) =>
      item.copyWith(
        extras: {
          ...?item.extras,
          _groupTitle: group,
          if (grid) _singleItemHint: AndroidContentStyle.gridItemHintValue,
        },
      );

  MediaItem _empty(String parent, [String? message]) => MediaItem(
    id: '$parent:__empty__',
    title: message ?? _strings.empty,
    playable: false,
    extras: const {'isBrowsable': false},
  );

  String _playlistMediaId(Map playlist) {
    final source = playlist['source']?.toString() ?? 'user-created';
    final id = (playlist['ytid'] ?? playlist['id'])?.toString() ?? '';
    return 'playlist:$source:$id';
  }

  MediaItem _playlistFolder(Map playlist) {
    final image = playlist['image']?.toString();
    return MediaItem(
      id: _playlistMediaId(playlist),
      title: playlist['title']?.toString() ?? _strings.playlists,
      playable: false,
      artUri: image == null || image.isEmpty ? null : Uri.tryParse(image),
      extras: const {'isBrowsable': true},
    );
  }

  bool _hasPlaylistId(Map playlist) =>
      ((playlist['ytid'] ?? playlist['id'])?.toString() ?? '').isNotEmpty;

  /// Car-visible artwork: the car only loads content:// and resource URIs.
  MediaItem _forCar(MediaItem item) {
    final art = item.artUri;
    if (art == null || art.scheme == 'android.resource') return item;
    return item.copyWith(artUri: carArtUri(art, fdroid: isFdroidBuild));
  }

  // ---------------------------------------------------------------------
  // Tabs

  /// Accueil: shuffle the library, Up Next, For You, your playlists.
  Future<List<MediaItem>> _homeItems() async {
    final s = _strings;
    final items = <MediaItem>[];
    if (_computeAllSongs().isNotEmpty) {
      items.add(
        _shuffleItem(
          _allSongs,
          title: s.shuffleLibrary,
          subtitle: s.shuffleLibraryHint,
        ),
      );
    }
    if (_ongakuHost.browserQueue.isNotEmpty) {
      items.add(_folder(_upstreamQueue, s.upNext, 'ic_ongaku_auto_queue'));
    }

    if (!offlineMode.value) {
      try {
        final fetch =
            _recommendationsOverride ??
            () => getRecommendedSongs().timeout(const Duration(seconds: 12));
        _forYouCache = List<Map>.from(
          (await fetch()).whereType<Map>().take(_maxForYou),
        );
      } catch (_) {
        // Offline or slow: the tab keeps what it already had.
      }
    }
    for (var i = 0; i < _forYouCache.length; i++) {
      items.add(
        _grouped(_songItem(_forYouCache[i], '$_forYouPrefix$i'), s.forYou),
      );
    }

    final playlists = _browsablePlaylists()
        .where(_hasPlaylistId)
        .take(_maxHomePlaylists);
    for (final playlist in playlists) {
      items.add(
        _grouped(_playlistFolder(playlist), s.yourPlaylists, grid: true),
      );
    }
    return items.isEmpty ? [_empty(_home)] : items;
  }

  List<Map> _browsablePlaylists() => [
    ...getUserCustomPlaylists(),
    ...getLikedPlaylistItems(),
  ];

  MediaItem _radioItem(RadioStation station, String group) {
    final image = Uri.tryParse(station.image);
    return _grouped(
      MediaItem(
        id: '$_radioPrefix${station.id}',
        title: station.name,
        displayTitle: station.name,
        displaySubtitle: station.genre ?? _strings.radioStation,
        artist: station.genre ?? _strings.radioStation,
        artUri: image != null && image.hasScheme ? image : null,
        extras: {'isLive': true},
      ),
      group,
      grid: true,
    );
  }

  /// Radios: the user's favourites, then Musify's fixed stations.
  Future<List<MediaItem>> _radioItems() async {
    final s = _strings;
    final radios = await loadAutoRadioStations(
      onError: (error) => _ongakuHost.logBrowserError(
        'Radio stations provider failed',
        error: error,
      ),
    );
    _radioCache
      ..clear()
      ..addEntries(
        [
          ...radios.favourites,
          ...radios.stations,
        ].map((station) => MapEntry(station.id, station)),
      );
    final items = [
      for (final station in radios.favourites)
        _radioItem(station, s.favouriteStations),
      for (final station in radios.stations) _radioItem(station, s.stations),
    ];
    return items.isEmpty ? [_empty(_radios, s.noRadios)] : items;
  }

  // ---------------------------------------------------------------------
  // Library

  List<Map> _computeAllSongs() => _allSongsCache = librarySongs(
    liked: userLikedSongsList.value,
    offline: userOfflineSongs.value,
    playlists: userCustomPlaylists.value,
    local: localSongs.value,
  );

  /// All Songs, A to Z with the letter as the group title.
  List<MediaItem> _allSongItems() {
    final songs = _computeAllSongs();
    return [
      for (var i = 0; i < songs.length; i++)
        _grouped(
          _songItem(songs[i], '$_allSongPrefix$i'),
          indexLetter(songs[i]['title']),
        ),
    ];
  }

  String _artistOf(Map song) => song['artist']?.toString().trim() ?? '';

  /// Artists of the library, A to Z.
  List<MediaItem> _artistItems() {
    final byKey = <String, ({String name, int count, Uri? art})>{};
    for (final song in _computeAllSongs()) {
      final name = _artistOf(song);
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      final known = byKey[key];
      byKey[key] = (
        name: known?.name ?? name,
        count: (known?.count ?? 0) + 1,
        art: known?.art ?? mapToMediaItem(song).artUri,
      );
    }
    final artists = byKey.values.toList()
      ..sort((a, b) => sortKey(a.name).compareTo(sortKey(b.name)));
    return [
      for (final artist in artists)
        _grouped(
          MediaItem(
            id: '$_artistPrefix${artist.name}',
            title: artist.name,
            displaySubtitle: _strings.songCount(artist.count),
            playable: false,
            artUri: artist.art,
            extras: const {'isBrowsable': true},
          ),
          indexLetter(artist.name),
        ),
    ];
  }

  Map<String, List<Map>> _localAlbums() {
    final albums = <String, List<Map>>{};
    for (final song in localSongs.value) {
      final album = song['album']?.toString().trim() ?? '';
      if (album.isEmpty) continue;
      albums.putIfAbsent(album, () => []).add(song);
    }
    for (final songs in albums.values) {
      songs.sort(
        (a, b) => (a['audioPath']?.toString() ?? '').compareTo(
          b['audioPath']?.toString() ?? '',
        ),
      );
    }
    return albums;
  }

  /// Albums: liked albums, then the albums of local files.
  List<MediaItem> _albumItems() {
    final liked = userLikedPlaylists.value
        .whereType<Map>()
        .where((p) => p['isAlbum'] == true && _hasPlaylistId(p))
        .map(_playlistFolder);
    final local = _localAlbums().entries.toList()
      ..sort((a, b) => sortKey(a.key).compareTo(sortKey(b.key)));
    return [
      ...liked,
      for (final album in local)
        MediaItem(
          id: '$_albumPrefix${album.key}',
          title: album.key,
          displaySubtitle: _artistOf(album.value.first).isEmpty
              ? _strings.songCount(album.value.length)
              : _artistOf(album.value.first),
          playable: false,
          artUri: mapToMediaItem(album.value.first).artUri,
          extras: const {'isBrowsable': true},
        ),
    ];
  }

  /// Songs behind an artist, a local album, All Songs or For You.
  List<Map> _containerSongs(String container) {
    if (container == _allSongs) {
      return _allSongsCache.isEmpty ? _computeAllSongs() : _allSongsCache;
    }
    if (container == 'ongaku_for_you') return _forYouCache;
    if (container.startsWith(_artistPrefix)) {
      final name = container.substring(_artistPrefix.length).toLowerCase();
      final library = _allSongsCache.isEmpty
          ? _computeAllSongs()
          : _allSongsCache;
      return [
        for (final song in library)
          if (_artistOf(song).toLowerCase() == name) song,
      ];
    }
    if (container.startsWith(_albumPrefix)) {
      return _localAlbums()[container.substring(_albumPrefix.length)] ??
          const [];
    }
    return const [];
  }

  List<MediaItem> _containerItems(String container) {
    final songs = _containerSongs(container);
    return [
      for (var i = 0; i < songs.length; i++)
        _songItem(songs[i], '$_atPrefix$i:$container'),
    ];
  }

  // ---------------------------------------------------------------------
  // Song lists, shuffle row and pages

  /// Song lists that get a Shuffle row on top.
  static bool _shufflable(String id) =>
      id == _allSongs ||
      id == _local ||
      id == _upstreamLiked ||
      id == _upstreamDownloaded ||
      id.startsWith(_artistPrefix) ||
      id.startsWith(_albumPrefix) ||
      id.startsWith('playlist:');

  /// Every item of a list (songs, or folders for Playlists, Artists and
  /// Albums), before the Shuffle row and pages.
  Future<List<MediaItem>> _listItems(String parent) async {
    if (parent == _local) return _localItems(localSongs.value);
    if (parent == _allSongs) return _allSongItems();
    if (parent == _artists) return _artistItems();
    if (parent == _albums) return _albumItems();
    if (parent.startsWith(_artistPrefix) || parent.startsWith(_albumPrefix)) {
      return _containerItems(parent);
    }
    final items = await super.children(parent);
    // Upstream's "nothing here" row is replaced by Ondéa's own.
    final real = items.where((item) => !item.id.endsWith(':__empty__'));
    return parent == _upstreamRecent
        ? real.take(_maxRecents).toList()
        : real.toList();
  }

  ({int page, int size})? _requestedPage(Map<String, dynamic>? options) {
    final page = options?[_pageKey];
    final size = options?[_pageSizeKey];
    if (page is int && size is int && page >= 0 && size > 0) {
      return (page: page, size: min(size, pageSize));
    }
    return null;
  }

  String _pageLabel(List<MediaItem> items, int start, int end) {
    String? group(MediaItem item) => item.extras?[_groupTitle]?.toString();
    final first = group(items[start]);
    final last = group(items[end - 1]);
    if (first != null && last != null) {
      return first == last ? first : _strings.page(first, last);
    }
    return _strings.page('${start + 1}', '$end');
  }

  /// A list as the car gets it: Shuffle row, then the items, or pages of
  /// [pageSize] items when it is longer; the slice when the car asks for
  /// a page itself.
  List<MediaItem> _present(
    String parent,
    List<MediaItem> items,
    Map<String, dynamic>? options,
  ) {
    final requested = _requestedPage(options);
    if (requested != null) {
      final start = requested.page * requested.size;
      if (start >= items.length) return const [];
      return items.sublist(start, min(start + requested.size, items.length));
    }
    if (items.isEmpty) {
      final message = parent == _upstreamRecent ? _strings.noRecents : null;
      return [_empty(parent, message)];
    }
    final shuffle =
        _shufflable(parent) && items.any((item) => item.playable ?? false);
    final head = [if (shuffle) _shuffleItem(parent)];
    if (items.length <= pageSize) return [...head, ...items];
    final pages = (items.length / pageSize).ceil();
    return [
      ...head,
      for (var page = 0; page < pages; page++)
        MediaItem(
          id: '$_pagePrefix$page:$parent',
          title: _pageLabel(
            items,
            page * pageSize,
            min((page + 1) * pageSize, items.length),
          ),
          playable: false,
          extras: const {'isBrowsable': true},
        ),
    ];
  }

  ({int page, String container})? _parsePage(String id) {
    if (!id.startsWith(_pagePrefix)) return null;
    final rest = id.substring(_pagePrefix.length);
    final separator = rest.indexOf(':');
    if (separator <= 0) return null;
    final page = int.tryParse(rest.substring(0, separator));
    final container = rest.substring(separator + 1);
    if (page == null || page < 0 || container.isEmpty) return null;
    return (page: page, container: container);
  }

  // ---------------------------------------------------------------------
  // Browsing

  @override
  Future<List<MediaItem>> children(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    try {
      final items = await _children(parentMediaId, options);
      return [for (final item in items) _forCar(item)];
    } catch (error, stackTrace) {
      _ongakuHost.logBrowserError(
        'Error building car children for $parentMediaId',
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  Future<List<MediaItem>> _children(
    String parent,
    Map<String, dynamic>? options,
  ) async {
    if (parent == AudioService.browsableRootId) return _rootTabs();
    if (parent == AudioService.recentRootId) return super.children(parent);
    if (parent == _library) return _libraryFolders();
    if (parent == _home) return _homeItems();
    if (parent == _radios) return _radioItems();
    final page = _parsePage(parent);
    if (page != null) {
      final items = await _listItems(page.container);
      final start = page.page * pageSize;
      if (start >= items.length) return const [];
      return items.sublist(start, min(start + pageSize, items.length));
    }
    return _present(parent, await _listItems(parent), options);
  }

  /// Shuffle row: a random song of the list first, the rest shuffled.
  Future<bool> _playShuffled(String parent) async {
    final songs = (await _listItems(parent))
        .where((item) => item.playable ?? false)
        .toList();
    if (songs.isEmpty) return true;
    final pick = songs[Random().nextInt(songs.length)];
    await playFromMediaId(pick.id);
    await (_setShuffleOverride?.call(true) ??
        audioHandler.setShuffleMode(AudioServiceShuffleMode.all));
    return true;
  }

  @override
  void setupMediaBrowserSubscriptions() {
    super.setupMediaBrowserSubscriptions();
    void refresh(List<String> parents) {
      for (final parent in parents) {
        final subject = subscribeToChildren(parent);
        if (subject is BehaviorSubject<Map<String, dynamic>> &&
            !subject.isClosed) {
          subject.add(<String, dynamic>{});
        }
      }
    }

    localSongs.addListener(() => refresh([_local, _albums]));
    Listenable.merge([
      userLikedSongsList,
      ondeaOfflineSongsView,
      userCustomPlaylists,
      localSongs,
    ]).addListener(() => refresh([_allSongs, _artists, _home]));
    Listenable.merge([
      userLikedPlaylists,
      userCustomPlaylists,
      userPlaylistFolders,
    ]).addListener(() => refresh([_albums, _home]));
    Listenable.merge([userLikedRadioStations, radioStationsRevision])
        .addListener(() => refresh([_radios]));
  }

  // ---------------------------------------------------------------------
  // Search and voice

  @override
  Future<List<MediaItem>> search(String query) async {
    final needle = normalizeVoice(query);
    final results = <MediaItem>[];
    if (needle.isNotEmpty) {
      bool matches(String name) => normalizeVoice(name).contains(needle);
      results
        ..addAll(
          _browsablePlaylists()
              .where(
                (p) =>
                    _hasPlaylistId(p) && matches(p['title']?.toString() ?? ''),
              )
              .take(_maxSearchExtras)
              .map(_playlistFolder),
        )
        ..addAll(
          [...likedFixedStations(), ...radioStationsDB]
              .where((station) => matches(station.name))
              .toSet()
              .take(_maxSearchExtras)
              .map((station) {
                _radioCache[station.id] = station;
                return _radioItem(station, _strings.radios);
              }),
        )
        ..addAll(
          _localItems(
            localSongs.value
                .where(
                  (song) =>
                      matches(song['title']?.toString() ?? '') ||
                      matches(song['artist']?.toString() ?? ''),
                )
                .take(15),
          ),
        );
    }
    results.addAll(await super.search(query));
    return [for (final item in results) _forCar(item)];
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    try {
      final radios = await loadAutoRadioStations();
      final plan = resolveVoicePlan(
        VoiceQuery.parse(query, extras),
        playlists: _browsablePlaylists(),
        library: _computeAllSongs(),
        radios: [...radios.favourites, ...radios.stations],
      );
      switch (plan) {
        case null:
          await super.playFromSearch('', extras);
        case VoiceLikedSongs():
          final liked = userLikedSongsList.value.whereType<Map>().toList();
          if (liked.isEmpty) {
            await super.playFromSearch(query, extras);
          } else {
            await _ongakuHost.playBrowserPlaylist(liked, songIndex: 0);
          }
        case VoicePlaylist(:final playlist):
          final items = await super.children(_playlistMediaId(playlist));
          final first = items.where((item) => item.playable ?? false);
          if (first.isNotEmpty && await playFromMediaId(first.first.id)) return;
          await super.playFromSearch(
            playlist['title']?.toString() ?? query,
            extras,
          );
        case VoiceSongs(:final songs, :final shuffle):
          final list = List<Map>.of(songs);
          if (shuffle) list.shuffle();
          await _ongakuHost.playBrowserPlaylist(list, songIndex: 0);
        case VoiceRadio(:final station):
          await _playRadio(station);
        case VoiceSearch(query: final wanted):
          // Breeze 2.5: the unified search's best songs (routines/).
          final songs = await breezeVoiceSongs(
            wanted,
            library: _computeAllSongs(),
            online: !offlineMode.value,
          );
          if (songs.isNotEmpty) {
            await _ongakuHost.playBrowserPlaylist(songs, songIndex: 0);
            return;
          }
          await super.playFromSearch(wanted, extras);
      }
    } catch (error, stackTrace) {
      _ongakuHost.logBrowserError(
        'Error in car voice search',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  // ---------------------------------------------------------------------
  // Playback

  Future<bool> _playRadio(RadioStation station) =>
      _playRadioOverride?.call(station) ??
      audioHandler.playRadioStream(
        id: station.id,
        name: station.name,
        streamUrl: station.streamUrl,
        image: station.image,
        genre: station.genre,
      );

  Future<RadioStation?> _findRadio(String id) async {
    final cached =
        _radioCache[id] ??
        radioStationsDB.where((station) => station.id == id).firstOrNull;
    if (cached != null) return cached;
    await _radioItems();
    return _radioCache[id];
  }

  @override
  Future<MediaItem?> mediaItemForId(String mediaId) async {
    final list = _listFor(mediaId);
    if (list != null) return mapToMediaItem(list.songs[list.index]);
    final index = _localIndex(mediaId);
    if (index != null) return _localItem(localSongs.value[index]);
    if (mediaId.startsWith(_radioPrefix)) {
      final station = await _findRadio(mediaId.substring(_radioPrefix.length));
      return station == null ? null : _radioItem(station, _strings.radios);
    }
    return super.mediaItemForId(mediaId);
  }

  @override
  Future<void> prepareFromId(String mediaId) async {
    final list = _listFor(mediaId);
    if (list != null) {
      _ongakuHost.publishPreparedBrowserItem(
        mapToMediaItem(list.songs[list.index]),
      );
      return;
    }
    final index = _localIndex(mediaId);
    if (index != null) {
      _ongakuHost.publishPreparedBrowserItem(
        _localItem(localSongs.value[index]),
      );
      return;
    }
    if (mediaId.startsWith(_radioPrefix)) return;
    return super.prepareFromId(mediaId);
  }

  @override
  Future<bool> playFromMediaId(String mediaId) async {
    if (mediaId.startsWith(_shufflePrefix)) {
      return _playShuffled(mediaId.substring(_shufflePrefix.length));
    }
    if (mediaId.startsWith(_radioPrefix)) {
      final station = await _findRadio(mediaId.substring(_radioPrefix.length));
      if (station == null) return false;
      return _playRadio(station);
    }
    final list = _listFor(mediaId);
    if (list != null) {
      await _ongakuHost.playBrowserPlaylist(
        List<Map>.of(list.songs),
        songIndex: list.index,
      );
      return true;
    }
    final index = _localIndex(mediaId);
    if (index != null) {
      // Play the whole local library from the chosen song, like the app does.
      await _ongakuHost.playBrowserPlaylist(
        List<Map>.of(localSongs.value),
        songIndex: index,
      );
      return true;
    }
    return super.playFromMediaId(mediaId);
  }

  /// The song list and position behind an All Songs, For You, artist or
  /// album item.
  ({List<Map> songs, int index})? _listFor(String mediaId) {
    final List<Map> songs;
    final String rest;
    if (mediaId.startsWith(_allSongPrefix)) {
      songs = _containerSongs(_allSongs);
      rest = mediaId.substring(_allSongPrefix.length);
    } else if (mediaId.startsWith(_forYouPrefix)) {
      songs = _forYouCache;
      rest = mediaId.substring(_forYouPrefix.length);
    } else if (mediaId.startsWith(_atPrefix)) {
      final body = mediaId.substring(_atPrefix.length);
      final separator = body.indexOf(':');
      if (separator <= 0) return null;
      songs = _containerSongs(body.substring(separator + 1));
      rest = body.substring(0, separator);
    } else {
      return null;
    }
    final index = int.tryParse(rest);
    if (index == null || index < 0 || index >= songs.length) return null;
    return (songs: songs, index: index);
  }

  int? _localIndex(String mediaId) {
    if (!mediaId.startsWith(_localSongPrefix)) return null;
    final ytid = mediaId.substring(_localSongPrefix.length);
    final index = localSongs.value.indexWhere(
      (song) => song['ytid']?.toString() == ytid,
    );
    return index < 0 ? null : index;
  }
}
