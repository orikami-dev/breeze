/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show Listenable, ValueListenable;
import 'package:musify/database/radio_stations.db.dart';
import 'package:musify/main.dart' show audioHandler, isFdroidBuild;
import 'package:musify/models/radio_model.dart';
import 'package:musify/ongaku/android/auto_ids.dart';
import 'package:musify/ongaku/android/auto_radios.dart';
import 'package:musify/ongaku/android/auto_sources.dart';
import 'package:musify/ongaku/android/auto_voice_search.dart';
import 'package:musify/ongaku/android/car_art.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/home/big_screen_home.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/l10n/auto_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/reco/reco_home.dart' show ondeaVisibleMixes;
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/routines/voice_best_result.dart'; // Breeze 2.5
import 'package:musify/ongaku/screens/ongaku_all_songs_page.dart'
    show indexLetter, librarySongs, sortKey;
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/services/auto_timing.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/services/audio_service_android_auto.dart';
import 'package:musify/services/common_services.dart'
    show
        fetchSongsList,
        getOfflineSongByYtid,
        userLikedRadioStations,
        userLikedSongsList,
        userOfflineSongs,
        userRecentlyPlayed;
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

/// Android Auto as the phone (Breeze 3.0.1).
///
/// Four tabs, the phone's dock: Accueil, Explorer, Bibliothèque, then
/// Radios (Recherche is the car's own search button). Accueil has the rows
/// of the TV's in the same order (Breeze 3.3, big_screen_home.dart): Mixes
/// pour vous and Reprendre, then the sections of the phone in the user's
/// order (« Personnaliser l'accueil »), then Vos playlists. Explorer has Musique libre (when switched on) and the mood
/// and genre tiles of the phone in their colours. Bibliothèque has the
/// phone's rows (Playlists, Artistes, Albums, Titres, Titres favoris,
/// Téléchargés, Fichiers locaux, Écoutés récemment, Podcasts, Serveurs)
/// with the app's icons. Every item has a
/// picture: its cover through the artwork provider (the car only loads
/// `content://` and resource URIs), else a tile or the app's placeholder.
///
/// A song row names its list and its song ([autoSongId]), never a
/// position: a tap plays that song even if the list changed since, then
/// the rest of the list. Lists follow the library (favourites, downloads,
/// playlists, profile switch...) through [setupMediaBrowserSubscriptions].
/// The network is waited for at most [autoNetworkTimeout]; what was loaded
/// is kept and refreshed behind. Nothing shows a raw error: an empty or
/// failed list says why in a short sentence, and a song that cannot play
/// puts a short message on the car's player (`onPlaybackError`).
class OngakuAutoBrowser extends AndroidAutoBrowser {
  OngakuAutoBrowser(
    this._host, {
    AutoRadioPlayer? playRadio,
    Future<void> Function(bool enabled)? setShuffle,
    Future<List> Function()? recommendations,
    AutoSources? sources,
    void Function(String message)? onPlaybackError,
    DateTime Function()? clock,
    Duration networkTimeout = autoNetworkTimeout,
    int? Function()? queueIndex,
    void Function(String line)? timingLog,
  }) : _playRadioOverride = playRadio,
       _timingSink = timingLog,
       _queueIndex = queueIndex ?? _playingQueueIndex,
       _setShuffleOverride = setShuffle,
       _sources = sources ?? AutoSources(recommendations: recommendations),
       _onError = onPlaybackError ?? _showOnCarPlayer,
       _clock = clock ?? DateTime.now,
       _timeout = networkTimeout,
       _net = AutoNetCache(timeout: networkTimeout),
       _netServers = AutoNetCache(timeout: networkTimeout),
       super(_host);

  final AndroidAutoHost _host;
  final AutoRadioPlayer? _playRadioOverride;
  final Future<void> Function(bool enabled)? _setShuffleOverride;
  final AutoSources _sources;
  final void Function(String message) _onError;
  final DateTime Function() _clock;

  /// Breeze 3.0.2: where the song playing is in the queue.
  final int? Function() _queueIndex;

  /// Breeze 3.1: the time of the car's requests, in the journal
  /// (auto_timing.dart).
  final void Function(String line)? _timingSink;
  late final AutoTiming _timing = AutoTiming(
    log: _timingSink ?? _host.logBrowserError,
  );

  /// Longest wait for the network while the car shows its spinner.
  final Duration _timeout;

  /// Android Auto shows four tabs at most.
  static const maxTabs = 4;

  /// Longest list shown at once; longer ones are split into pages.
  static const pageSize = 100;

  static const _maxRecents = 100;
  static const _maxForYou = 12;
  static const _maxHomeRows = 8;
  static const _maxFeedRows = 6;
  static const _maxSearch = 30;

  // Tabs (ids kept from 2.0: the car remembers the last one opened).
  static const _home = 'ongaku_home';
  static const _explore = 'bz_explore';
  static const _library = 'ongaku_library';
  static const _radios = 'ongaku_radios';

  // Lists of the library (upstream's ids for the first five).
  static const _queue = 'current_queue';
  static const _liked = 'liked_songs';
  static const _playlists = 'playlists';
  static const _downloads = 'offline_songs';
  static const _recents = 'recently_played';
  static const _search = 'search_results';
  static const _allSongs = 'ongaku_all';
  static const _local = 'ongaku_local';
  static const _forYou = 'ongaku_for_you';
  static const _artists = 'ongaku_artists';
  static const _artistPrefix = 'ongaku_artist:';
  static const _albums = 'ongaku_albums';
  static const _albumPrefix = 'ongaku_album:';
  static const _userPlaylistPrefix = 'playlist:';
  static const _netPlaylistPrefix = 'bz_pl:';
  static const _moodPrefix = 'bz_mood:';
  static const _genrePrefix = 'bz_genre:';
  static const _releases = 'bz_releases';
  static const _mix = 'bz_mix';
  static const _homeMixPrefix = 'bz_hmix:';
  static const _discoveries = 'bz_discoveries';
  static const _because = 'bz_because';
  static const _podcasts = 'bz_podcasts';
  static const _newEpisodes = 'bz_newep';
  static const _showPrefix = 'bz_pod:';
  static const _servers = 'bz_servers';
  static const _serverPrefix = 'bz_srv:';
  static const _serverListPrefix = 'bz_srvl:';
  static const _freeMusic = 'bz_free';
  static const _freePrefix = 'bz_free:';

  // Rows that play something else than a song.
  static const _radioPrefix = 'ongaku_radio:';
  static const _shufflePrefix = 'ongaku_shuffle:';
  static const _playMix = 'bz_play:mix';
  static const _playOfflineRadio = 'bz_play:offline_radio';
  static const _playAllPrefix = 'bz_playall:';
  static const _maxSuggested = 10;
  static const _maxSuggestedQueue = 5;

  /// `ongaku_page:<n>:<container>`: page n of a long list.
  static const _pagePrefix = 'ongaku_page:';
  static const _messageSuffix = ':__empty__';

  static const _groupTitle = 'android.media.browse.CONTENT_STYLE_GROUP_TITLE';
  static const _singleItemHint =
      'android.media.browse.CONTENT_STYLE_SINGLE_ITEM_HINT';
  static const _pageKey = 'android.media.browse.extra.PAGE';
  static const _pageSizeKey = 'android.media.browse.extra.PAGE_SIZE';
  static const _explicitKey = 'android.media.IS_EXPLICIT';
  static const _downloadKey = 'android.media.extra.DOWNLOAD_STATUS';
  static const _completionKey = 'android.media.extra.PLAYBACK_STATUS';
  static const _percentKey =
      'androidx.media.MediaItem.Extras.COMPLETION_PERCENTAGE';

  List<Map> _forYouCache = const [];
  DateTime? _forYouAt;
  Future<void>? _forYouLoading;

  /// Counts profile switches: a load started before one is dropped.
  int _profileGeneration = 0;
  List<Map> _searchResults = const [];
  final Map<String, RadioStation> _radioCache = {};
  final AutoNetCache<List<Map>> _net;
  final AutoNetCache<List<AutoServerItem>> _netServers;

  /// What each list showed last, so that a tap on a row of a list that
  /// changed since still plays that song.
  final Map<String, List<Map>> _shown = {};

  /// Lists the car opened, redrawn when the library changes.
  final Set<String> _opened = {};

  AutoStrings get _s => AutoStrings.forLanguage(languageSetting.languageCode);
  NavigationStrings get _nav =>
      NavigationStrings.forLanguage(languageSetting.languageCode);

  Uri _drawable(String name) => androidDrawableUri(name, fdroid: isFdroidBuild);

  static const _kinds = {
    AudioService.browsableRootId: 'root',
    AudioService.recentRootId: 'recent',
    AudioService.suggestedRootId: 'suggested',
    _home: 'home',
    _explore: 'explore',
    _library: 'library',
    _radios: 'radios',
    _queue: 'queue',
    _liked: 'liked',
    _playlists: 'playlists',
    _downloads: 'downloads',
    _recents: 'recents',
    _search: 'search',
    _allSongs: 'songs',
    _local: 'local',
    _forYou: 'for_you',
    _artists: 'artists',
    _albums: 'albums',
    _releases: 'releases',
    _mix: 'mix',
    _discoveries: 'discoveries',
    _because: 'because',
    _podcasts: 'podcasts',
    _newEpisodes: 'new_episodes',
    _servers: 'servers',
    _freeMusic: 'free_music',
    _playMix: 'play_mix',
    _playOfflineRadio: 'offline_radio',
  };

  // Longest first where one starts like another.
  static const _prefixKinds = {
    _artistPrefix: 'artist',
    _albumPrefix: 'album',
    _userPlaylistPrefix: 'playlist',
    _netPlaylistPrefix: 'net_playlist',
    _homeMixPrefix: 'mix',
    _moodPrefix: 'mood',
    _genrePrefix: 'genre',
    _showPrefix: 'podcast',
    _serverListPrefix: 'server_list',
    _serverPrefix: 'server',
    _freePrefix: 'free_music_list',
    _radioPrefix: 'radio',
    _shufflePrefix: 'shuffle',
    _playAllPrefix: 'play_all',
  };

  static String _kindOf(String id, [int depth = 0]) {
    final fixed = _kinds[id];
    if (fixed != null) return fixed;
    if (id.endsWith(_messageSuffix)) return 'message';
    if (depth < 2 && id.startsWith(_pagePrefix)) {
      final rest = id.substring(_pagePrefix.length);
      final separator = rest.indexOf(':');
      return separator < 0
          ? 'page'
          : 'page:${_kindOf(rest.substring(separator + 1), depth + 1)}';
    }
    if (depth < 2) {
      final row = parseAutoSongId(id);
      if (row != null) return 'song:${_kindOf(row.container, depth + 1)}';
    }
    for (final entry in _prefixKinds.entries) {
      if (id.startsWith(entry.key)) return entry.value;
    }
    if (id.startsWith('song:') || id.startsWith('recent:')) return 'song_old';
    return 'other';
  }

  // ---------------------------------------------------------------------
  // Pictures

  /// The car's picture for [art], else the drawable [fallback]: never
  /// blank. Breeze 3.1: a small one, every picture here is a row.
  Uri _art(Object? art, String fallback) {
    final uri = art is Uri ? art : Uri.tryParse(art?.toString() ?? '');
    final car = uri == null
        ? null
        : carArtUri(uri, fdroid: isFdroidBuild, thumb: breezeCarRowArtPixels);
    return car ?? _drawable(fallback);
  }

  // ---------------------------------------------------------------------
  // Items

  Map<String, dynamic> _style({int? single, int? browsable, int? playable}) => {
    if (single != null) _singleItemHint: single,
    AndroidContentStyle.browsableHintKey: ?browsable,
    AndroidContentStyle.playableHintKey: ?playable,
  };

  static const _list = AndroidContentStyle.listItemHintValue;
  static const _grid = AndroidContentStyle.gridItemHintValue;
  static const _categoryList = AndroidContentStyle.categoryListItemHintValue;

  MediaItem _folder(
    String id,
    String title, {
    required Uri art,
    String? subtitle,
    String? group,
    int? single,
    int browsable = _list,
    int playable = _list,
  }) => MediaItem(
    id: id,
    title: title,
    displaySubtitle: subtitle,
    playable: false,
    artUri: art,
    extras: {
      'isBrowsable': true,
      ..._style(single: single, browsable: browsable, playable: playable),
      _groupTitle: ?group,
    },
  );

  /// A tab: a white icon the car tints.
  MediaItem _tab(
    String id,
    String title,
    String icon, {
    int browsable = _list,
  }) => _folder(
    id,
    title,
    art: _drawable('ic_breeze_auto_$icon'),
    browsable: browsable,
  );

  /// A row of Bibliothèque: the app's icon, tinted, as on the phone.
  MediaItem _category(
    String id,
    String title,
    String icon, {
    int browsable = _list,
    String? subtitle,
  }) => _folder(
    id,
    title,
    art: _drawable('ic_breeze_auto_$icon'),
    subtitle: subtitle,
    single: _categoryList,
    browsable: browsable,
  );

  /// A coloured tile (Accueil's shortcuts, moods and genres).
  MediaItem _tile(
    String id,
    String title,
    String tile, {
    bool playable = false,
    String? subtitle,
    String? group,
    int browsable = _list,
  }) => MediaItem(
    id: id,
    title: title,
    displaySubtitle: subtitle,
    playable: playable,
    artUri: _drawable(tile),
    extras: {
      if (!playable) 'isBrowsable': true,
      ..._style(single: _grid, browsable: browsable),
      _groupTitle: ?group,
    },
  );

  MediaItem _songItem(Map song, String container, {String? group}) {
    final media = mapToMediaItem(song);
    final artist = media.artist?.trim() ?? '';
    final ytid = song['ytid']?.toString() ?? '';
    final token = container == _queue
        ? _host.ensureBrowserQueueEntryId(song)
        : ytid;
    final progress = song['breezeProgress'];
    final downloaded =
        song['isLocal'] == true ||
        (song['audioPath']?.toString().isNotEmpty ?? false) ||
        (ytid.isNotEmpty && getOfflineSongByYtid(ytid).isNotEmpty);
    return media.copyWith(
      id: autoSongId(container, token),
      playable: true,
      displayTitle: media.title,
      displaySubtitle: artist.isEmpty ? appName : artist,
      artUri: _art(media.artUri, 'breeze_auto_cover_song'),
      extras: {
        ...?media.extras,
        _groupTitle: ?group,
        if (song['explicit'] == true) _explicitKey: 1,
        if (downloaded) _downloadKey: 2,
        if (progress is double) ...{
          _completionKey: progress >= 1 ? 2 : (progress > 0 ? 1 : 0),
          _percentKey: progress.clamp(0.0, 1.0),
        },
      },
    );
  }

  /// The rows of [songs], made when asked for ([_Rows]).
  _Rows _songRows(
    List<Map> songs,
    String container, {
    String? Function(Map song)? group,
  }) {
    _shown[container] = songs;
    final rows = [
      for (final song in songs)
        if ((song['ytid']?.toString() ?? '').isNotEmpty) song,
    ];
    return _Rows(
      rows.length,
      (start, end) => [
        for (final song in rows.getRange(start, end))
          _songItem(song, container, group: group?.call(song)),
      ],
      groupOf: group == null ? null : (index) => group(rows[index]),
      playable: rows.length,
    );
  }

  MediaItem _shuffleItem(String parent) => MediaItem(
    id: '$_shufflePrefix$parent',
    title: _s.shuffle,
    artUri: _drawable('ic_breeze_auto_shuffle'),
    extras: _style(single: _categoryList),
  );

  /// A short sentence instead of a list (empty, offline, failed). The car
  /// can open it (an item is a folder when it does not play): it opens on
  /// itself.
  MediaItem _message(String parent, String text) {
    final id = '$parent$_messageSuffix';
    _messages[id] = text;
    return MediaItem(
      id: id,
      title: text,
      playable: false,
      extras: const {'isBrowsable': false},
    );
  }

  final Map<String, String> _messages = {};

  String _playlistId(Map playlist) =>
      (playlist['ytid'] ?? playlist['id'])?.toString() ?? '';

  String _userPlaylistMediaId(Map playlist) {
    final source = playlist['source']?.toString() ?? 'user-created';
    return '$_userPlaylistPrefix$source:${_playlistId(playlist)}';
  }

  MediaItem _playlistFolder(Map playlist, {String? group, String? id}) =>
      _folder(
        id ?? _userPlaylistMediaId(playlist),
        playlist['title']?.toString() ?? _s.playlists,
        subtitle: playlist['artist']?.toString(),
        art: _art(
          playlist['image'],
          playlist['isAlbum'] == true
              ? 'breeze_auto_cover_album'
              : 'breeze_auto_cover_playlist',
        ),
        group: group,
        single: _grid,
      );

  /// Car-visible artwork for items made elsewhere (upstream, search).
  MediaItem _forCar(MediaItem item) {
    final art = item.artUri;
    // A message is a line of text, without a picture.
    if (item.id.endsWith(_messageSuffix)) return item;
    if (art != null &&
        (art.scheme == 'android.resource' || art.scheme == 'content')) {
      return item;
    }
    return item.copyWith(
      artUri: _art(
        art,
        item.playable ?? false
            ? 'breeze_auto_cover_song'
            : 'breeze_auto_cover_playlist',
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tabs

  List<MediaItem> _rootTabs() {
    final s = _s;
    final tabs = [
      _tab(_home, s.home, 'home'),
      _tab(_explore, s.explore, 'explore', browsable: _grid),
      _tab(_library, s.library, 'library'),
      _tab(_radios, s.radios, 'radio'),
    ];
    assert(tabs.length <= maxTabs);
    return tabs;
  }

  /// Accueil: the rows of the TV's, in the same order (Breeze 3.3,
  /// big_screen_home.dart). The network is never waited for: the feed is
  /// the one saved last, and Accueil is redrawn when a newer one is there.
  Future<List<MediaItem>> _homeItems() async {
    var layout = HomeLayout.standard;
    try {
      layout = OndeaHomeLayout.layout.value;
    } catch (_) {}
    final sections = bigScreenHome(
      layout,
      resumeFirst: _host.browserQueue.isNotEmpty,
      offline: offlineMode.value,
    );
    final feed = _feed;
    _refreshFeed(feed);
    final resume = sections.contains(HomeSection.resume)
        ? _safe(bigScreenResume, const <ResumeShortcut>[])
        : const <ResumeShortcut>[];
    // Before the first feed: Musify's suggestions, once, instead.
    var suggest = feed?.discoveries == null && feed?.because == null;

    final items = <MediaItem>[];
    for (final section in sections) {
      final title = bigScreenTitle(section, languageSetting.languageCode);
      switch (section) {
        case HomeSection.mixes:
          items.addAll(_mixRows(title, feed));
        case HomeSection.resume:
          items.addAll(_resumeRows(title, resume));
        case HomeSection.moods:
          items.addAll(_moodTiles(title));
        case HomeSection.discoveries || HomeSection.because when suggest:
          suggest = false;
          items.addAll(await _forYouRows());
        case HomeSection.discoveries:
          items.addAll(_feedRows(_discoveries, title));
        case HomeSection.because:
          final seed = feed?.because?.seed['title']?.toString() ?? '';
          items.addAll(_feedRows(_because, _nav.becauseYouListened(seed)));
        case HomeSection.releases:
          items.addAll(_releaseRows(title).take(_maxHomeRows));
        case HomeSection.recent:
          items.addAll(_recentRows(title));
        case HomeSection.radios:
          items.addAll(await _favouriteRadioRows(title));
        case HomeSection.podcasts:
          items.addAll(_newEpisodeRows(title));
        case HomeSection.recap || HomeSection.replay:
          break;
      }
    }
    items.addAll([
      for (final playlist in _safe(
        () => bigScreenPlaylists(resume),
        const <Map>[],
      ).take(_maxHomeRows))
        _playlistFolder(playlist, group: _s.yourPlaylists),
    ]);
    return items.isEmpty ? [_message(_home, _s.empty)] : items;
  }

  /// Breeze 3.0.2: suggestions (root hint EXTRA_SUGGESTED), best first,
  /// all playable: the queue from the song playing when there is one, then
  /// Mix du jour, the library shuffle, Titres favoris and the playlists.
  /// Never the radios.
  Future<List<MediaItem>> _suggestedItems() async {
    final s = _s;
    final nav = _nav;
    final items = <MediaItem>[];
    final queue = List<Map>.of(_host.browserQueue);
    if (queue.isNotEmpty) {
      _shown[_queue] = queue;
      final start = (_safe(_queueIndex, null) ?? 0).clamp(0, queue.length - 1);
      items.addAll([
        for (final song in queue.skip(start).take(_maxSuggestedQueue))
          if ((song['ytid']?.toString() ?? '').isNotEmpty)
            _songItem(song, _queue, group: s.upNext),
      ]);
    }
    items.addAll(_mixRows(nav.mixesForYou, _feed));
    if (userLikedSongsList.value.isNotEmpty) {
      items.add(
        _tile(
          '$_playAllPrefix$_liked',
          s.liked,
          'breeze_auto_tile_liked',
          playable: true,
          group: nav.mixesForYou,
        ),
      );
    }
    for (final playlist in _browsablePlaylists()) {
      if (items.length >= _maxSuggested) break;
      if (_playlistId(playlist).isEmpty) continue;
      items.add(
        MediaItem(
          id: '$_playAllPrefix${_userPlaylistMediaId(playlist)}',
          title: playlist['title']?.toString() ?? s.playlists,
          displaySubtitle: playlist['artist']?.toString(),
          artUri: _art(playlist['image'], 'breeze_auto_cover_playlist'),
          extras: {_groupTitle: s.yourPlaylists},
        ),
      );
    }
    return items.take(_maxSuggested).toList();
  }

  /// Reprendre: À suivre when something is queued, the shortcuts of the
  /// phone and the TV, then Radio hors ligne.
  List<MediaItem> _resumeRows(String group, List<ResumeShortcut> shortcuts) {
    final s = _s;
    return [
      if (_host.browserQueue.isNotEmpty)
        _tile(_queue, s.upNext, 'breeze_auto_tile_queue', group: group),
      for (final shortcut in shortcuts)
        if (shortcut.kind == ResumeKind.liked)
          _tile(_liked, s.liked, 'breeze_auto_tile_liked', group: group)
        else if (shortcut.data case final playlist?)
          _playlistFolder(playlist, group: group),
      if (_safe(_sources.offlineRadioReady, false))
        _tile(
          _playOfflineRadio,
          s.offlineRadio,
          'breeze_auto_tile_offline_radio',
          playable: true,
          group: group,
        ),
    ];
  }

  /// Mixes pour vous: Mix du jour, Lecture aléatoire, then the numbered
  /// mixes of Home's [feed]; each plays at once.
  List<MediaItem> _mixRows(String group, HomeFeed? feed) {
    final s = _s;
    final hasLibrary = _hasLibrarySongs();
    final hasMix =
        _safe(_sources.keptMix, const <Map>[]).isNotEmpty ||
        (hasLibrary && !offlineMode.value);
    return [
      if (hasMix)
        _tile(
          _playMix,
          s.dailyMix,
          'breeze_auto_tile_mix',
          playable: true,
          group: group,
        ),
      if (hasLibrary)
        _tile(
          '$_shufflePrefix$_allSongs',
          s.shuffle,
          'breeze_auto_tile_shuffle',
          playable: true,
          subtitle: s.shuffleHint,
          group: group,
        ),
      for (final mix in _feedMixes(feed))
        if (mix.songs.isNotEmpty)
          MediaItem(
            id: '$_playAllPrefix$_homeMixPrefix${mix.id}',
            title: _nav.dailyMix(mix.number),
            displaySubtitle: mix.artists.isEmpty
                ? null
                : _nav.mixArtists(mix.artists.join(', ')),
            artUri: _art(mix.songs.first['image'], 'breeze_auto_tile_mix'),
            extras: {
              ..._style(single: _grid),
              _groupTitle: group,
            },
          ),
    ];
  }

  // ---------------------------------------------------------------------
  // Home's feed (Breeze 3.3): what the phone and the TV show

  HomeFeed? get _feed => _safe(_sources.homeFeed, null);

  /// The numbered mixes, not offline (as on the phone and the TV).
  List<HomeMix> _feedMixes(HomeFeed? feed) => offlineMode.value
      ? const []
      : _safe(
          () => ondeaVisibleMixes(feed?.mixes ?? const []),
          feed?.mixes ?? const [],
        );

  /// The songs of one of the feed's lists; null: no such list.
  List<Map>? _feedSongs(String container) {
    final feed = _feed;
    if (container == _discoveries || container == _because) {
      final songs = container == _discoveries
          ? feed?.discoveries?.songs ?? const <Map<String, dynamic>>[]
          : feed?.because?.songs ?? const <Map<String, dynamic>>[];
      return _safe(() => OndeaReco.visible(songs), songs);
    }
    final mix = autoIdAfter(container, _homeMixPrefix);
    if (mix == null) return null;
    return _feedMixes(feed).where((m) => m.id == mix).firstOrNull?.songs ??
        const [];
  }

  List<MediaItem> _feedRows(String container, String group) {
    final songs = _feedSongs(container) ?? const <Map>[];
    _shown[container] = songs;
    return [
      for (final song in songs.take(_maxFeedRows))
        if ((song['ytid']?.toString() ?? '').isNotEmpty)
          _songItem(song, container, group: group),
    ];
  }

  DateTime? _feedAskedAt;

  /// Asks for a newer feed behind (at most every 30 minutes; the feed
  /// itself decides whether it is old), then redraws Accueil when it is
  /// not the one [shown] any more.
  void _refreshFeed(HomeFeed? shown) {
    if (offlineMode.value) return;
    final at = _feedAskedAt;
    if (at != null && _clock().difference(at) < const Duration(minutes: 30)) {
      return;
    }
    _feedAskedAt = _clock();
    final generation = _profileGeneration;
    unawaited(() async {
      try {
        await _sources.refreshHomeFeed();
      } catch (_) {
        // Offline or slow: Accueil keeps what it had.
      }
      if (generation == _profileGeneration && !identical(_feed, shown)) {
        _notify([_home]);
      }
    }());
  }

  /// « Pour vous »: Musify's suggestions, until Home has a feed.
  Future<List<MediaItem>> _forYouRows() async {
    await _loadForYou();
    _shown[_forYou] = _forYouCache;
    return [
      for (final song in _forYouCache)
        _songItem(song, _forYou, group: _s.forYou),
    ];
  }

  /// « Pour vous »: shown at once from what was loaded, loaded again
  /// behind when older than 30 minutes. Breeze 3.0.2: the first time too,
  /// Accueil is redrawn when it comes (the car's dashboard does not wait
  /// for Accueil: it went to the Radios tab).
  Future<void> _loadForYou() async {
    if (offlineMode.value) return;
    final at = _forYouAt;
    final stale =
        at == null || _clock().difference(at) > const Duration(minutes: 30);
    if (!stale || _forYouLoading != null) return;
    final generation = _profileGeneration;
    Future<void> fetch() async {
      try {
        final list = await _sources.recommendations().timeout(_timeout);
        if (generation != _profileGeneration) return;
        _forYouCache = List<Map>.from(list.whereType<Map>().take(_maxForYou));
        _forYouAt = _clock();
      } catch (_) {
        // Offline or slow: the section keeps what it had.
      }
    }

    final loading = _forYouLoading = fetch().whenComplete(
      () => _forYouLoading = null,
    );
    unawaited(
      loading.then((_) {
        if (generation == _profileGeneration && _forYouCache.isNotEmpty) {
          _notify([_home]);
        }
      }),
    );
  }

  List<MediaItem> _releaseRows(String group) => [
    for (final release in _safe(_sources.releases, const <Map>[]))
      if ((release['id']?.toString() ?? '').isNotEmpty)
        _folder(
          '$_netPlaylistPrefix${release['id']}',
          release['title']?.toString() ?? '',
          subtitle: release['artist']?.toString(),
          art: _art(release['image'], 'breeze_auto_cover_album'),
          group: group,
          single: _grid,
        ),
  ];

  List<MediaItem> _recentRows(String group) {
    final recents = userRecentlyPlayed.value.whereType<Map>().toList();
    _shown[_recents] = recents;
    return [
      for (final song in recents.take(_maxHomeRows))
        if ((song['ytid']?.toString() ?? '').isNotEmpty)
          _songItem(song, _recents, group: group),
    ];
  }

  Future<List<MediaItem>> _favouriteRadioRows(String group) async {
    final radios = await _loadRadios();
    return [
      for (final station in radios.favourites.take(_maxHomeRows))
        _radioItem(station, group),
    ];
  }

  List<MediaItem> _newEpisodeRows(String group) {
    final episodes = _safe(_sources.newEpisodes, const <Map>[]);
    _shown[_newEpisodes] = episodes;
    return [
      for (final song in episodes.take(6))
        _songItem(song, _newEpisodes, group: group),
    ];
  }

  /// The six moods, on Accueil and in Explorer.
  List<MediaItem> _moodTiles(String group) => [
    for (final mood in ondeaMoods)
      _tile(
        '$_moodPrefix${mood.key}',
        _nav.mood(mood.key),
        'breeze_auto_mood_${mood.key}',
        group: group,
        browsable: _grid,
      ),
  ];

  /// Explorer: the phone's mood and genre tiles.
  List<MediaItem> _exploreItems() {
    final s = _s;
    final nav = _nav;
    final free = _safe(_sources.freeCatalogues, const <AutoCatalogue>[]);
    return [
      if (free.isNotEmpty)
        _tile(
          _freeMusic,
          s.freeMusic,
          'breeze_auto_tile_free_music',
          subtitle: free.map((c) => c.name).join(' · '),
          group: s.freeMusic,
        ),
      ..._moodTiles(s.moods),
      for (final genre in ondeaGenres)
        _tile(
          '$_genrePrefix${genre.key}',
          nav.genre(genre.key),
          'breeze_auto_genre_${genre.key}',
          group: s.genres,
          browsable: _grid,
        ),
    ];
  }

  /// Bibliothèque: the phone's rows, in the phone's order.
  List<MediaItem> _libraryFolders() {
    final s = _s;
    final servers = _safe(_sources.servers, const <AutoServer>[]);
    final shows = _safe(_sources.podcastShows, const <AutoShow>[]);
    return [
      _category(_playlists, s.playlists, 'playlists', browsable: _grid),
      _category(_artists, s.artists, 'artists'),
      _category(_albums, s.albums, 'albums', browsable: _grid),
      _category(_allSongs, s.songs, 'songs'),
      _category(_liked, s.liked, 'liked'),
      _category(_downloads, s.downloaded, 'downloads'),
      if (localSongs.value.isNotEmpty) _category(_local, s.localFiles, 'local'),
      _category(_recents, s.recentlyPlayed, 'recents'),
      if (shows.isNotEmpty)
        _category(_podcasts, s.podcasts, 'podcasts', browsable: _grid),
      if (servers.isNotEmpty) _category(_servers, s.servers, 'servers'),
    ];
  }

  List<Map> _browsablePlaylists() => [
    ...getUserCustomPlaylists(),
    ...getLikedPlaylistItems(),
  ];

  // ---------------------------------------------------------------------
  // Radios

  MediaItem _radioItem(RadioStation station, String group) {
    final s = _s;
    return MediaItem(
      id: '$_radioPrefix${station.id}',
      title: station.name,
      displayTitle: station.name,
      displaySubtitle: station.genre ?? s.radioStation,
      artist: station.genre ?? s.radioStation,
      artUri: _art(station.image, 'breeze_auto_cover_radio'),
      extras: {'isLive': true, _groupTitle: group, _singleItemHint: _grid},
    );
  }

  Future<AutoRadioStations> _loadRadios() async {
    final radios = await loadAutoRadioStations(
      onError: (error) =>
          _host.logBrowserError('Radio stations provider failed', error: error),
    );
    _radioCache
      ..clear()
      ..addEntries(
        [
          ...radios.favourites,
          ...radios.stations,
        ].map((station) => MapEntry(station.id, station)),
      );
    return radios;
  }

  /// Radios: the user's favourites, then the stations of the app.
  Future<List<MediaItem>> _radioItems() async {
    final s = _s;
    final radios = await _loadRadios();
    final items = [
      for (final station in radios.favourites)
        _radioItem(station, s.favouriteStations),
      for (final station in radios.stations) _radioItem(station, s.stations),
    ];
    return items.isEmpty ? [_message(_radios, s.noRadios)] : items;
  }

  // ---------------------------------------------------------------------
  // Library

  /// Breeze 3.1: the library merged and sorted once per change of it, not
  /// at every list, search and voice request of the car. A change of the
  /// library replaces one of these four lists (never edits it in place), so
  /// the same four lists give the same songs; a copy is handed out, so
  /// nobody changes the kept one.
  List<Map> _computeAllSongs() {
    final inputs = [
      userLikedSongsList.value,
      userOfflineSongs.value,
      userCustomPlaylists.value,
      localSongs.value,
    ];
    var songs = _librarySongsMemo;
    final same =
        songs != null &&
        _allSongsFrom.length == inputs.length &&
        Iterable.generate(inputs.length)
            .every((i) => identical(inputs[i], _allSongsFrom[i]));
    if (songs == null || !same) {
      songs = librarySongs(
        liked: userLikedSongsList.value,
        offline: userOfflineSongs.value,
        playlists: userCustomPlaylists.value,
        local: localSongs.value,
      );
      _librarySongsMemo = songs;
      _allSongsFrom = inputs;
    }
    return List<Map>.of(songs);
  }

  List<Map>? _librarySongsMemo;
  List<Object> _allSongsFrom = const [];

  void _forgetAllSongs() {
    _librarySongsMemo = null;
    _allSongsFrom = const [];
  }

  /// Whether [_computeAllSongs] would find a song. Breeze 3.0.3: asked
  /// for Accueil and for the suggestions at each change of the queue; the
  /// whole library was merged and sorted to answer.
  bool _hasLibrarySongs() {
    bool song(Object? entry) => entry is Map;
    return userLikedSongsList.value.any(song) ||
        userOfflineSongs.value.any(song) ||
        localSongs.value.isNotEmpty ||
        userCustomPlaylists.value.any(
          (playlist) => (playlist['list'] as List? ?? const []).any(song),
        );
  }

  /// Titres, A to Z with the letter as the group title.
  _Rows _allSongRows() => _songRows(
    _computeAllSongs(),
    _allSongs,
    group: (song) => indexLetter(song['title']),
  );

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
        _folder(
          '$_artistPrefix${artist.name}',
          artist.name,
          subtitle: _s.songCount(artist.count),
          art: _art(artist.art, 'breeze_auto_cover_artist'),
          group: indexLetter(artist.name),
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
        .where((p) => p['isAlbum'] == true && _playlistId(p).isNotEmpty)
        .map(_playlistFolder);
    final local = _localAlbums().entries.toList()
      ..sort((a, b) => sortKey(a.key).compareTo(sortKey(b.key)));
    return [
      ...liked,
      for (final album in local)
        _folder(
          '$_albumPrefix${album.key}',
          album.key,
          subtitle: _artistOf(album.value.first).isEmpty
              ? _s.songCount(album.value.length)
              : _artistOf(album.value.first),
          art: _art(
            mapToMediaItem(album.value.first).artUri,
            'breeze_auto_cover_album',
          ),
          single: _grid,
        ),
    ];
  }

  List<MediaItem> _playlistItems() => [
    for (final playlist in _browsablePlaylists())
      if (_playlistId(playlist).isNotEmpty) _playlistFolder(playlist),
  ];

  List<MediaItem> _podcastItems() => [
    for (final show in _safe(_sources.podcastShows, const <AutoShow>[]))
      _folder(
        '$_showPrefix${show.feedUrl}',
        show.title,
        subtitle: show.count > 0 ? _s.episodeCount(show.count) : null,
        art: _art(show.image, 'breeze_auto_cover_podcast'),
        single: _grid,
      ),
  ];

  List<MediaItem> _serverFolders() => [
    for (final server in _safe(_sources.servers, const <AutoServer>[]))
      _category(
        '$_serverPrefix${server.id}',
        server.name,
        'servers',
        browsable: _grid,
      ),
  ];

  /// Albums and playlists of a music server.
  Future<List<MediaItem>> _serverItems(String serverId) async {
    final key = serverId;
    var items = _netServers.peek(key);
    if (items == null) {
      items = await _netServers.load(
        key,
        () => _sources.serverItems(serverId),
        clock: _clock,
      );
    } else if (!_netServers.isFresh(key, _clock())) {
      unawaited(
        _netServers
            .load(key, () => _sources.serverItems(serverId), clock: _clock)
            .then((_) => _notify(['$_serverPrefix$serverId'])),
      );
    }
    if (items == null) return [_message('$_serverPrefix$serverId', _failed)];
    final s = _s;
    return [
      for (final item in items)
        _folder(
          '$_serverListPrefix$serverId/${item.kind}/${item.id}',
          item.title,
          subtitle: item.subtitle,
          art: _art(
            item.image,
            item.kind == 'p'
                ? 'breeze_auto_cover_playlist'
                : 'breeze_auto_cover_album',
          ),
          group: item.kind == 'p' ? s.playlists : s.albums,
          single: _grid,
        ),
    ];
  }

  /// Playlists of a mood or genre of Explorer.
  Future<List<MediaItem>> _explorePlaylists(String parent, String query) async {
    final key = 'explore:$query';
    var playlists = _net.peek(key);
    playlists ??= offlineMode.value
        ? null
        : await _net.load(
            key,
            () => _sources.playlistsFor(query),
            clock: _clock,
          );
    if (playlists == null) return [_message(parent, _failed)];
    if (playlists.isEmpty) return [_message(parent, _s.nothingFound)];
    return [
      for (final playlist in playlists)
        _playlistFolder(playlist, id: '$_netPlaylistPrefix${playlist['id']}'),
    ];
  }

  String get _failed => offlineMode.value ? _s.needsConnection : _s.loadFailed;

  // ---------------------------------------------------------------------
  // Songs behind a list

  /// The songs of a list, as the app has them now; null when the list
  /// could not be loaded.
  Future<List<Map>?> _songsOf(String container) async {
    switch (container) {
      case _queue:
        return List<Map>.of(_host.browserQueue);
      case _liked:
        return userLikedSongsList.value.whereType<Map>().toList();
      case _downloads:
        return userOfflineSongs.value.whereType<Map>().toList();
      case _recents:
        return userRecentlyPlayed.value
            .whereType<Map>()
            .take(_maxRecents)
            .toList();
      case _search:
        return _searchResults;
      case _allSongs:
        return _computeAllSongs();
      case _local:
        return List<Map>.of(localSongs.value);
      case _forYou:
        return _forYouCache;
      case _mix:
        return _safe(_sources.keptMix, const <Map>[]);
      case _newEpisodes:
        return _safe(_sources.newEpisodes, const <Map>[]);
    }
    final fromFeed = _feedSongs(container);
    if (fromFeed != null) return fromFeed;
    if (container.startsWith(_artistPrefix)) {
      final name = container.substring(_artistPrefix.length).toLowerCase();
      return [
        for (final song in _computeAllSongs())
          if (_artistOf(song).toLowerCase() == name) song,
      ];
    }
    if (container.startsWith(_albumPrefix)) {
      return _localAlbums()[container.substring(_albumPrefix.length)] ??
          const [];
    }
    if (container.startsWith(_showPrefix)) {
      final feedUrl = container.substring(_showPrefix.length);
      return _safe(() => _sources.episodesOf(feedUrl), const <Map>[]);
    }
    if (container.startsWith(_userPlaylistPrefix)) {
      return _userPlaylistSongs(container);
    }
    if (container.startsWith(_netPlaylistPrefix)) {
      final id = container.substring(_netPlaylistPrefix.length);
      return _netSongs(container, () => _sources.playlistSongs(id));
    }
    final free = autoIdAfter(container, _freePrefix);
    if (free != null) {
      return _netSongs(container, () => _sources.freeTracks(free));
    }
    if (container.startsWith(_serverListPrefix)) {
      final parts = container.substring(_serverListPrefix.length).split('/');
      if (parts.length < 3) return const [];
      final id = parts.sublist(2).join('/');
      return _netSongs(
        container,
        () => _sources.serverSongs(parts[0], parts[1], id),
      );
    }
    return null;
  }

  Future<List<Map>?> _userPlaylistSongs(String container) async {
    final body = container.substring(_userPlaylistPrefix.length);
    final playlist = _browsablePlaylists().firstWhere(
      (p) => '${p['source'] ?? 'user-created'}:${_playlistId(p)}' == body,
      orElse: () => const {},
    );
    if (playlist.isEmpty) return const [];
    final inline = playlist['list'];
    if (inline is List && inline.isNotEmpty) {
      return inline.whereType<Map>().toList();
    }
    if (playlist['source'] == null || playlist['source'] == 'user-created') {
      return const [];
    }
    final id = _playlistId(playlist);
    return _netSongs(container, () => _sources.playlistSongs(id));
  }

  /// A list from the network: what was loaded, else loaded now (not
  /// offline), refreshed behind when old.
  Future<List<Map>?> _netSongs(
    String key,
    Future<List<Map>> Function() fetch,
  ) async {
    final known = _net.peek(key);
    if (known != null) {
      if (!_net.isFresh(key, _clock()) && !offlineMode.value) {
        unawaited(
          _net.load(key, fetch, clock: _clock).then((_) => _notify([key])),
        );
      }
      return known;
    }
    if (offlineMode.value) return null;
    return _net.load(key, fetch, clock: _clock);
  }

  // ---------------------------------------------------------------------
  // Lists, Shuffle row and pages

  /// Lists whose songs get a Shuffle row on top.
  static bool _shufflable(String id) =>
      id == _allSongs ||
      id == _local ||
      id == _liked ||
      id == _downloads ||
      id == _mix ||
      id.startsWith(_artistPrefix) ||
      id.startsWith(_albumPrefix) ||
      id.startsWith(_userPlaylistPrefix) ||
      id.startsWith(_netPlaylistPrefix) ||
      id.startsWith(_serverListPrefix) ||
      id.startsWith(_freePrefix);

  String _emptyText(String parent) {
    final s = _s;
    return switch (parent) {
      _liked => s.emptyLiked,
      _downloads => s.emptyDownloads,
      _recents => s.emptyRecents,
      _playlists => s.emptyPlaylists,
      _local => s.emptyLocal,
      _podcasts => s.emptyPodcasts,
      _ when parent.startsWith(_userPlaylistPrefix) => s.emptyPlaylist,
      _ when parent.startsWith(_netPlaylistPrefix) => s.emptyPlaylist,
      _ => s.empty,
    };
  }

  /// Every item of a list (songs, or folders), before the Shuffle row and
  /// pages; null when it could not be loaded.
  /// The rows of the list [parent]; null when it could not be loaded.
  Future<_Rows?> _listItems(String parent) async {
    switch (parent) {
      case _allSongs:
        return _allSongRows();
      case _artists:
        return _Rows.of(_artistItems());
      case _albums:
        return _Rows.of(_albumItems());
      case _playlists:
        return _Rows.of(_playlistItems());
      case _podcasts:
        return _Rows.of(_podcastItems());
      case _servers:
        return _Rows.of(_serverFolders());
      case _releases:
        return _Rows.of(_releaseRows(_nav.newFromArtists));
      case _freeMusic:
        return _Rows.of([
          for (final catalogue in _safe(
            _sources.freeCatalogues,
            const <AutoCatalogue>[],
          ))
            _category(
              '$_freePrefix${catalogue.id}',
              catalogue.name,
              'free_music',
            ),
        ]);
    }
    final songs = await _songsOf(parent);
    if (songs == null) return null;
    return _songRows(songs, parent);
  }

  ({int page, int size})? _requestedPage(Map<String, dynamic>? options) {
    final page = options?[_pageKey];
    final size = options?[_pageSizeKey];
    if (page is int && size is int && page >= 0 && size > 0) {
      return (page: page, size: min(size, pageSize));
    }
    return null;
  }

  String _pageLabel(_Rows items, int start, int end) {
    final first = items.group(start);
    final last = items.group(end - 1);
    if (first != null && last != null) {
      return first == last ? first : _s.page(first, last);
    }
    return _s.page('${start + 1}', '$end');
  }

  /// A list as the car gets it: Shuffle row, then the items, or pages of
  /// [pageSize] items when it is longer; the slice when the car asks for
  /// a page itself.
  List<MediaItem> _present(
    String parent,
    _Rows? items,
    Map<String, dynamic>? options,
  ) {
    final requested = _requestedPage(options);
    if (items == null) {
      return requested != null && requested.page > 0
          ? const []
          : [_message(parent, _failed)];
    }
    if (requested != null) {
      final start = requested.page * requested.size;
      if (start >= items.length) {
        return requested.page == 0
            ? [_message(parent, _emptyText(parent))]
            : const [];
      }
      return items.range(start, min(start + requested.size, items.length));
    }
    if (items.length == 0) return [_message(parent, _emptyText(parent))];
    final shuffle = _shufflable(parent) && items.playable > 1;
    final head = [if (shuffle) _shuffleItem(parent)];
    if (items.length <= pageSize)
      return [...head, ...items.range(0, items.length)];
    final pages = (items.length / pageSize).ceil();
    return [
      ...head,
      for (var page = 0; page < pages; page++)
        _folder(
          '$_pagePrefix$page:$parent',
          _pageLabel(
            items,
            page * pageSize,
            min((page + 1) * pageSize, items.length),
          ),
          art: _drawable('ic_breeze_auto_songs'),
          single: _categoryList,
        ),
    ];
  }

  ({int page, String container})? _parsePage(String id) {
    final rest = autoIdAfter(id, _pagePrefix);
    if (rest == null) return null;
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
  ]) => _timing.measure(
    'children',
    autoRequestKind(parentMediaId),
    () => _timedChildren(parentMediaId, options),
    rows: (items) => items.length,
  );

  Future<List<MediaItem>> _timedChildren(
    String parentMediaId,
    Map<String, dynamic>? options,
  ) async {
    try {
      _opened.add(parentMediaId);
      final items = await _children(parentMediaId, options);
      return [for (final item in items) _forCar(item)];
    } catch (error, stackTrace) {
      _host.logBrowserError(
        'Error building car children for $parentMediaId',
        error: error,
        stackTrace: stackTrace,
      );
      return [_message(parentMediaId, _s.loadFailed)];
    }
  }

  Future<List<MediaItem>> _children(
    String parent,
    Map<String, dynamic>? options,
  ) async {
    if (parent == AudioService.browsableRootId) return _rootTabs();
    if (parent == AudioService.recentRootId) return super.children(parent);
    if (parent == AudioService.suggestedRootId) return _suggestedItems();
    if (parent.endsWith(_messageSuffix)) {
      return [
        _message(
          parent.substring(0, parent.length - _messageSuffix.length),
          _messages[parent] ?? _s.empty,
        ),
      ];
    }
    switch (parent) {
      case _home:
        return _homeItems();
      case _explore:
        return _exploreItems();
      case _library:
        return _libraryFolders();
      case _radios:
        return _radioItems();
    }
    final mood = autoIdAfter(parent, _moodPrefix);
    if (mood != null) {
      final found = ondeaMoodByKey(mood);
      return found == null
          ? [_message(parent, _s.nothingFound)]
          : _explorePlaylists(parent, found.query);
    }
    final genre = autoIdAfter(parent, _genrePrefix);
    if (genre != null) {
      final found = ondeaGenres.where((g) => g.key == genre).firstOrNull;
      return found == null
          ? [_message(parent, _s.nothingFound)]
          : _explorePlaylists(parent, found.query);
    }
    final server = autoIdAfter(parent, _serverPrefix);
    if (server != null) return _serverItems(server);
    final page = _parsePage(parent);
    if (page != null) {
      final items = await _listItems(page.container);
      final start = page.page * pageSize;
      if (items == null || start >= items.length) return const [];
      return items.range(start, min(start + pageSize, items.length));
    }
    return _present(parent, await _listItems(parent), options);
  }

  // ---------------------------------------------------------------------
  // Following the library

  Timer? _refreshTimer;
  final Set<String> _pending = {};

  /// Redraws [parents] (all opened lists when null), once per moment.
  void _notify([List<String>? parents]) {
    _pending.addAll(parents ?? _opened);
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 300), () {
      final due = {..._pending};
      _pending.clear();
      for (final parent in due) {
        final subject = subscribeToChildren(parent);
        if (subject is BehaviorSubject<Map<String, dynamic>> &&
            !subject.isClosed) {
          subject.add(<String, dynamic>{});
        }
      }
    });
  }

  /// Forgets what belongs to the user (another profile is in use).
  void _forgetUser() {
    _profileGeneration++;
    _forgetAllSongs();
    _forYouLoading = null;
    _forYouCache = const [];
    _forYouAt = null;
    _feedAskedAt = null;
    _searchResults = const [];
    _shown.clear();
    _net.clear();
    _netServers.clear();
  }

  @override
  void setupMediaBrowserSubscriptions() {
    super.setupMediaBrowserSubscriptions();
    void watch(Listenable source, [void Function()? first]) =>
        source.addListener(() {
          first?.call();
          _notify();
        });

    watch(
      Listenable.merge([
        userLikedSongsList,
        ondeaOfflineSongsView,
        userCustomPlaylists,
        userLikedPlaylists,
        userPlaylistFolders,
        localSongs,
        userLikedRadioStations,
        radioStationsRevision,
        OndeaHomeLayout.layout,
        offlineMode,
      ]),
      _forgetAllSongs,
    );
    for (final extra in autoExtraListenables()) {
      watch(extra);
    }
    // Breeze 3.0.2: played songs change at every song: only the lists that
    // show them are redrawn (every list the car had opened was, Explorer
    // and playlists included).
    userRecentlyPlayed.addListener(
      () => _notify([
        for (final parent in const [_home, _recents])
          if (_opened.contains(parent)) parent,
      ]),
    );
    // Breeze 3.0: a profile switch changes the whole library.
    final profiles = autoProfileListenable();
    if (profiles != null) watch(profiles, _forgetUser);
    // Breeze 3.0.2: the suggestions follow the queue (once per 2 s at
    // most); Accueil only when the queue starts or ends (À suivre first).
    var hadQueue = _host.browserQueue.isNotEmpty;
    _host.browserQueueStream
        .throttleTime(const Duration(seconds: 2), trailing: true)
        .listen((_) {
          final hasQueue = _host.browserQueue.isNotEmpty;
          final parents = [
            if (_opened.contains(AudioService.suggestedRootId))
              AudioService.suggestedRootId,
            if (hasQueue != hadQueue && _opened.contains(_home)) _home,
          ];
          hadQueue = hasQueue;
          if (parents.isNotEmpty) _notify(parents);
        }, onError: (Object _) {});
  }

  // ---------------------------------------------------------------------
  // Search and voice

  @override
  Future<List<MediaItem>> search(String query) => _timing.measure(
    'search',
    'search',
    () => _timedSearch(query),
    rows: (items) => items.length,
  );

  Future<List<MediaItem>> _timedSearch(String query) async {
    final s = _s;
    final needle = normalizeVoice(query);
    if (needle.isEmpty) return const [];
    bool matches(Object? text) =>
        normalizeVoice(text?.toString() ?? '').contains(needle);
    try {
      // Titres: the library first, then the catalogue.
      final seen = <String>{};
      final songs = <Map>[
        for (final song in _computeAllSongs())
          if ((matches(song['title']) || matches(song['artist'])) &&
              seen.add(song['ytid']?.toString() ?? ''))
            song,
      ].take(15).toList();
      if (!offlineMode.value && songs.length < _maxSearch) {
        try {
          final online = await fetchSongsList(query).timeout(_timeout);
          for (final song in online.whereType<Map>()) {
            if (songs.length >= _maxSearch) break;
            final id = song['ytid']?.toString() ?? '';
            if (id.isNotEmpty && seen.add(id)) songs.add(song);
          }
        } catch (error) {
          _host.logBrowserError('Car search failed', error: error);
        }
      }
      _searchResults = songs;
      _shown[_search] = songs;
      final playlists = _browsablePlaylists()
          .where((p) => _playlistId(p).isNotEmpty && matches(p['title']))
          .take(5);
      final stations = {
        ...likedFixedStations(),
        ...radioStationsDB,
      }.where((station) => matches(station.name)).take(5);
      for (final station in stations) {
        _radioCache[station.id] = station;
      }
      final results = [
        for (final song in songs)
          _songItem(song, _search, group: s.searchSongs),
        for (final playlist in playlists)
          _playlistFolder(playlist, group: s.searchPlaylists),
        for (final station in stations) _radioItem(station, s.searchRadios),
      ];
      return results.isEmpty ? [_message(_search, s.nothingFound)] : results;
    } catch (error, stackTrace) {
      _host.logBrowserError(
        'Error in car search',
        error: error,
        stackTrace: stackTrace,
      );
      return [_message(_search, s.loadFailed)];
    }
  }

  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) =>
      _timing.measure('voice', 'voice', () => _timedVoice(query, extras));

  Future<void> _timedVoice(String query, Map<String, dynamic>? extras) async {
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
            await _host.playBrowserPlaylist(liked, songIndex: 0);
          }
        case VoicePlaylist(:final playlist):
          final songs =
              await _songsOf(_userPlaylistMediaId(playlist)) ?? const [];
          if (songs.isNotEmpty) {
            await _host.playBrowserPlaylist(songs, songIndex: 0);
            return;
          }
          await super.playFromSearch(
            playlist['title']?.toString() ?? query,
            extras,
          );
        case VoiceSongs(:final songs, :final shuffle):
          final list = List<Map>.of(songs);
          if (shuffle) list.shuffle();
          await _host.playBrowserPlaylist(list, songIndex: 0);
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
            await _host.playBrowserPlaylist(songs, songIndex: 0);
            return;
          }
          _onError(offlineMode.value ? _s.needsConnection : _s.nothingFound);
      }
    } catch (error, stackTrace) {
      _host.logBrowserError(
        'Error in car voice search',
        error: error,
        stackTrace: stackTrace,
      );
      _onError(_s.cannotPlay);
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
    await _loadRadios();
    return _radioCache[id];
  }

  /// The list and position behind a song row: the list as it is now, or
  /// as it was shown when the song left it since.
  Future<({List<Map> songs, int index})?> _rowOf(String mediaId) async {
    final row = parseAutoSongId(mediaId);
    if (row == null) return null;
    int find(List<Map> songs) => row.container == _queue
        ? songs.indexWhere(
            (s) => _host.ensureBrowserQueueEntryId(s) == row.token,
          )
        : songs.indexWhere((s) => s['ytid']?.toString() == row.token);
    final now = await _songsOf(row.container);
    if (now != null) {
      final index = find(now);
      if (index >= 0) return (songs: now, index: index);
    }
    final shown = _shown[row.container];
    if (shown != null) {
      final index = find(shown);
      if (index >= 0) return (songs: shown, index: index);
    }
    return null;
  }

  @override
  Future<MediaItem?> mediaItemForId(String mediaId) async {
    final row = await _rowOf(mediaId);
    if (row != null) return mapToMediaItem(row.songs[row.index]);
    final radio = autoIdAfter(mediaId, _radioPrefix);
    if (radio != null) {
      final station = await _findRadio(radio);
      return station == null ? null : _radioItem(station, _s.radios);
    }
    if (mediaId.startsWith('bz') || mediaId.startsWith('ongaku_')) return null;
    return super.mediaItemForId(mediaId);
  }

  @override
  Future<void> prepareFromId(String mediaId) async {
    final row = await _rowOf(mediaId);
    if (row != null) {
      _host.publishPreparedBrowserItem(mapToMediaItem(row.songs[row.index]));
      return;
    }
    if (mediaId.startsWith('bz') || mediaId.startsWith('ongaku_')) return;
    return super.prepareFromId(mediaId);
  }

  @override
  Future<bool> playFromMediaId(String mediaId) => _timing.measure(
    'play',
    autoRequestKind(mediaId),
    () => _timedPlay(mediaId),
    rows: (played) => played ? 1 : 0,
  );

  Future<bool> _timedPlay(String mediaId) async {
    try {
      final played = await _play(mediaId);
      if (!played)
        _onError(offlineMode.value ? _s.needsConnection : _s.cannotPlay);
      return played;
    } catch (error, stackTrace) {
      _host.logBrowserError(
        'Error playing $mediaId from the car',
        error: error,
        stackTrace: stackTrace,
      );
      _onError(_s.cannotPlay);
      return false;
    }
  }

  Future<bool> _play(String mediaId) async {
    final shuffled = autoIdAfter(mediaId, _shufflePrefix);
    if (shuffled != null) return _playShuffled(shuffled);
    if (mediaId == _playMix) return _playDailyMix();
    final all = autoIdAfter(mediaId, _playAllPrefix);
    if (all != null) return _playAll(all);
    if (mediaId == _playOfflineRadio) {
      if (await _sources.startOfflineRadio()) return true;
      _onError(_s.nothingOffline);
      return true;
    }
    final radio = autoIdAfter(mediaId, _radioPrefix);
    if (radio != null) {
      final station = await _findRadio(radio);
      return station != null && await _playRadio(station);
    }
    final row = parseAutoSongId(mediaId);
    if (row != null) {
      final found = await _rowOf(mediaId);
      if (found == null) return false;
      if (row.container == _queue) {
        await _host.skipToQueueItem(found.index);
      } else {
        await _host.playBrowserPlaylist(
          List<Map>.of(found.songs),
          songIndex: found.index,
        );
      }
      return true;
    }
    // Ids of 2.0 to 3.0 (an old car session, the system's resumption).
    if (mediaId.startsWith('song:') || mediaId.startsWith('recent:')) {
      return super.playFromMediaId(mediaId);
    }
    return false;
  }

  /// Shuffle row: a random song of the list first, the rest shuffled.
  Future<bool> _playShuffled(String parent) async {
    final songs = [
      for (final song in await _songsOf(parent) ?? const <Map>[])
        if ((song['ytid']?.toString() ?? '').isNotEmpty) song,
    ];
    if (songs.isEmpty) return false;
    await _host.playBrowserPlaylist(
      songs,
      songIndex: Random().nextInt(songs.length),
    );
    await (_setShuffleOverride?.call(true) ??
        audioHandler.setShuffleMode(AudioServiceShuffleMode.all));
    return true;
  }

  /// Breeze 3.0.2: a whole list from its first song (a suggestion).
  Future<bool> _playAll(String parent) async {
    final songs = [
      for (final song in await _songsOf(parent) ?? const <Map>[])
        if ((song['ytid']?.toString() ?? '').isNotEmpty) song,
    ];
    if (songs.isEmpty) return false;
    await _host.playBrowserPlaylist(songs, songIndex: 0);
    return true;
  }

  /// « Mix du jour »: today's, made now if it was not yet.
  Future<bool> _playDailyMix() async {
    var songs = _safe(_sources.keptMix, const <Map>[]);
    if (songs.isEmpty) {
      try {
        songs = await _sources.todayMix().timeout(_timeout);
      } catch (error) {
        _host.logBrowserError('Daily mix for the car failed', error: error);
      }
    }
    if (songs.isEmpty) return false;
    _shown[_mix] = songs;
    await _host.playBrowserPlaylist(List<Map>.of(songs), songIndex: 0);
    return true;
  }

  T _safe<T>(T Function() read, T fallback) {
    try {
      return read();
    } catch (error) {
      _host.logBrowserError('Car source failed', error: error);
      return fallback;
    }
  }
}

/// Notifiers of what the car shows beyond the library (Mix du jour,
/// Sorties, podcasts, servers).
List<Listenable> Function() autoExtraListenables = () => [
  BreezeDailyMix.changes,
  BreezeSorties.state,
  PodcastLibrary.instance,
  ServerStore.instance.servers,
];

/// The profiles' notifier: a switch redraws the car.
ValueListenable<Object?>? Function() autoProfileListenable = () =>
    BreezeProfils.registry;

/// Breeze 3.0.2: the queue index of the song playing, null before the
/// player started (tests, very early start).
int? _playingQueueIndex() {
  try {
    return audioHandler.playbackState.value.queueIndex;
  } catch (_) {
    return null;
  }
}

/// Puts [message] on the car's player while nothing plays (the car shows
/// a playback error as a short sentence).
void _showOnCarPlayer(String message) {
  try {
    final state = audioHandler.playbackState.value;
    if (state.playing) return;
    audioHandler.playbackState.add(
      state.copyWith(
        processingState: AudioProcessingState.error,
        errorCode: 0,
        errorMessage: message,
      ),
    );
  } catch (_) {
    // No handler yet (tests, very early start).
  }
}

/// Breeze 3.0.3: the rows of a list, made only when the car shows them.
/// A long list is shown as pages of [OngakuAutoBrowser.pageSize] rows: the
/// list of the pages, and each page, made every row of the whole list
/// (3,000 songs: 3,000 rows for the 30 page names, again for the 100 rows
/// of a page), which froze the car's lists and the phone for a moment.
class _Rows {
  _Rows(this.length, this.range, {this.groupOf, required this.playable});

  /// Rows that are made already.
  factory _Rows.of(List<MediaItem> items) => _Rows(
    items.length,
    items.sublist,
    groupOf: (index) => items[index]
        .extras?['android.media.browse.CONTENT_STYLE_GROUP_TITLE']
        ?.toString(),
    playable: items.where((item) => item.playable ?? false).length,
  );

  final int length;

  /// The rows from `start` to `end` (not included).
  final List<MediaItem> Function(int start, int end) range;

  final String? Function(int index)? groupOf;

  /// How many rows play something (the Shuffle row needs two).
  final int playable;

  /// The group title of the row at [index] (the letter of « Titres »).
  String? group(int index) => groupOf?.call(index);
}

/// Breeze 3.1: what kind of list or row [id] is, for the timing lines of
/// the journal (auto_timing.dart): a fixed word, never a title, a search
/// or an id that says what is listened to.
String autoRequestKind(String id) => OngakuAutoBrowser._kindOf(id);
