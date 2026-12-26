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

import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/free_music.dart';
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/filtres/offline_radio_service.dart';
import 'package:musify/ongaku/home/big_screen_home.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/navigation/ondea_cache.dart';
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/serveurs/server_catalog.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/services/common_services.dart' show getRecommendedSongs;
import 'package:musify/services/playlists_manager.dart'
    show getPlaylistInfoForWidget, getSongsFromPlaylist;

/// Breeze 3.0.1: what the car shows beyond the library itself (For You,
/// Explorer's playlists, online playlists and releases, Mix du jour, Radio
/// hors ligne, Sorties, podcasts, music servers), read from the same
/// services as the phone. Each is a field so tests can swap it.
///
/// The car waits for a list with a spinner: whatever needs the network has
/// a short time limit ([autoNetworkTimeout]) and is kept once loaded
/// ([AutoNetCache]), so a list opens at once the next time and offline.
class AutoSources {
  AutoSources({
    Future<List> Function()? recommendations,
    HomeFeed? Function()? homeFeed,
    Future<void> Function()? refreshHomeFeed,
    Future<List<Map>> Function(String query)? playlistsFor,
    Future<List<Map>> Function(String id)? playlistSongs,
    List<Map> Function()? keptMix,
    Future<List<Map>> Function()? todayMix,
    bool Function()? offlineRadioReady,
    Future<bool> Function()? startOfflineRadio,
    List<Map> Function()? releases,
    List<AutoShow> Function()? podcastShows,
    List<Map> Function()? newEpisodes,
    List<Map> Function(String feedUrl)? episodesOf,
    List<AutoServer> Function()? servers,
    Future<List<AutoServerItem>> Function(String serverId)? serverItems,
    Future<List<Map>> Function(String serverId, String kind, String id)?
    serverSongs,
    List<AutoCatalogue> Function()? freeCatalogues,
    Future<List<Map>> Function(String catalogueId)? freeTracks,
  }) : recommendations = recommendations ?? _recommendations,
       homeFeed = homeFeed ?? _homeFeed,
       refreshHomeFeed = refreshHomeFeed ?? _refreshHomeFeed,
       playlistsFor = playlistsFor ?? _playlistsFor,
       playlistSongs = playlistSongs ?? _playlistSongs,
       keptMix = keptMix ?? _keptMix,
       todayMix = todayMix ?? _todayMix,
       offlineRadioReady = offlineRadioReady ?? _offlineRadioReady,
       startOfflineRadio = startOfflineRadio ?? OfflineRadio.start,
       releases = releases ?? _releases,
       podcastShows = podcastShows ?? _podcastShows,
       newEpisodes = newEpisodes ?? _newEpisodes,
       episodesOf = episodesOf ?? _episodesOf,
       servers = servers ?? _servers,
       serverItems = serverItems ?? _serverItems,
       serverSongs = serverSongs ?? _serverSongs,
       freeCatalogues = freeCatalogues ?? _freeCatalogues,
       freeTracks = freeTracks ?? _freeTracks;

  /// Suggestions of « Pour vous ».
  final Future<List> Function() recommendations;

  /// Breeze 3.3: Home's feed as it was saved last (mixes, discoveries,
  /// releases, « Parce que vous avez écouté »); the same object until a
  /// newer one is saved.
  final HomeFeed? Function() homeFeed;

  /// Makes a newer feed when the saved one is old.
  final Future<void> Function() refreshHomeFeed;

  /// Playlists of a mood or genre of Explorer (`id`, `title`, `image`).
  final Future<List<Map>> Function(String query) playlistsFor;

  /// Songs of an online playlist, album or release.
  final Future<List<Map>> Function(String id) playlistSongs;

  /// Today's « Mix du jour » when it was made already (no work).
  final List<Map> Function() keptMix;

  /// Today's « Mix du jour », made when needed.
  final Future<List<Map>> Function() todayMix;

  /// Whether « Radio hors ligne » has anything to play.
  final bool Function() offlineRadioReady;
  final Future<bool> Function() startOfflineRadio;

  /// « Sorties » of the followed artists (`id`, `title`, `artist`,
  /// `image`), newest first.
  final List<Map> Function() releases;

  final List<AutoShow> Function() podcastShows;

  /// New episodes of the followed podcasts, as song maps.
  final List<Map> Function() newEpisodes;

  /// Episodes of a show, newest first, as song maps.
  final List<Map> Function(String feedUrl) episodesOf;

  final List<AutoServer> Function() servers;

  /// Albums and playlists of a music server.
  final Future<List<AutoServerItem>> Function(String serverId) serverItems;

  /// Songs of an album (`kind` 'a') or playlist ('p') of a server.
  final Future<List<Map>> Function(String serverId, String kind, String id)
  serverSongs;

  /// « Musique libre »: the free catalogues switched on (Audius, Jamendo).
  final List<AutoCatalogue> Function() freeCatalogues;

  /// The top tracks of a free catalogue, as song maps.
  final Future<List<Map>> Function(String catalogueId) freeTracks;
}

/// A free catalogue of « Musique libre ».
typedef AutoCatalogue = ({String id, String name});

/// A followed podcast.
typedef AutoShow = ({String feedUrl, String title, String? image, int count});

/// A music server of Bibliothèque › Serveurs.
typedef AutoServer = ({String id, String name});

/// An album ('a') or a playlist ('p') of a music server.
typedef AutoServerItem = ({
  String kind,
  String id,
  String title,
  String? subtitle,
  String? image,
});

/// Longest wait for the network while the car shows its spinner.
const autoNetworkTimeout = Duration(seconds: 8);

/// Lists loaded from the network, kept for the drive. A list older than
/// [freshFor] is still shown at once and loaded again behind it.
class AutoNetCache<T> {
  AutoNetCache({
    this.freshFor = const Duration(minutes: 30),
    this.max = 40,
    this.timeout = autoNetworkTimeout,
  });

  final Duration freshFor;
  final int max;

  /// Longest wait for one load.
  final Duration timeout;
  final _entries = <String, ({T value, DateTime at})>{};
  final _loading = <String, Future<T?>>{};

  T? peek(String key) => _entries[key]?.value;

  bool isFresh(String key, DateTime now) {
    final entry = _entries[key];
    return entry != null && now.difference(entry.at) < freshFor;
  }

  void put(String key, T value, DateTime now) {
    _entries.remove(key);
    _entries[key] = (value: value, at: now);
    while (_entries.length > max) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() {
    _entries.clear();
    _loading.clear();
  }

  /// Loads [key] once at a time; null when it failed.
  Future<T?> load(
    String key,
    Future<T> Function() fetch, {
    required DateTime Function() clock,
  }) => _loading[key] ??= () async {
    try {
      final value = await fetch().timeout(timeout);
      put(key, value, clock());
      return value;
    } catch (_) {
      return null;
    } finally {
      unawaited(Future(() => _loading.remove(key)));
    }
  }();
}

Future<List> _recommendations() => getRecommendedSongs();

Future<List<Map>> _playlistsFor(String query) async {
  final key = ExploreKeys.search(query);
  var sections = cachedSections(key);
  if (sections == null) {
    sections = await ondeaExploreSource.searchPlaylists(query);
    if (sections.isNotEmpty) unawaited(saveSections(key, sections));
  }
  return [
    for (final section in sections)
      for (final item in section.items)
        if (item.kind == ExploreKind.playlist || item.kind == ExploreKind.album)
          {'id': item.id, 'title': item.title, 'image': ?item.image},
  ];
}

Future<List<Map>> _playlistSongs(String id) async {
  final info = await getPlaylistInfoForWidget(id);
  final inline = info?['list'];
  if (inline is List && inline.isNotEmpty) {
    return inline.whereType<Map>().toList();
  }
  if (id.startsWith('MPRE')) return const [];
  return (await getSongsFromPlaylist(
    id,
    playlistImage: info?['image']?.toString(),
  )).whereType<Map>().toList();
}

List<Map> _keptMix() => BreezeDailyMix.kept()?.songs ?? const [];

Future<List<Map>> _todayMix() async => (await BreezeDailyMix.today()).songs;

bool _offlineRadioReady() => OfflineRadio.canStart;

({DateTime? at, HomeFeed? feed})? _keptFeed;

/// Read again only when another feed was saved: Accueil is asked for at
/// each change of the library.
HomeFeed? _homeFeed() {
  final at = OndeaCache.savedAt(HomeFeedCache.key);
  final kept = _keptFeed;
  if (kept != null && kept.at == at) return kept.feed;
  final feed = at == null ? null : HomeFeedCache.read();
  _keptFeed = (at: at, feed: feed);
  return feed;
}

/// Not at once: when the app starts with the car, its own Accueil makes
/// the feed, and the car's start needs the network for the song.
Future<void> _refreshHomeFeed() async {
  await Future<void>.delayed(const Duration(seconds: 20));
  final controller = bigScreenFeed();
  try {
    await controller.refresh();
  } finally {
    controller.dispose();
  }
}

/// « Nouveautés de vos artistes », as on the phone and the TV.
List<Map> _releases() => [
  for (final release in bigScreenReleases(_homeFeed()))
    {
      'id': release.id,
      'title': release.title,
      'artist': release.artist,
      'image': ?release.image,
    },
];

List<AutoShow> _podcastShows() {
  final library = PodcastLibrary.instance;
  return [
    for (final show in library.subscriptions)
      (
        feedUrl: show.feedUrl,
        title: show.title,
        image: show.artwork,
        count: library.feedOf(show.feedUrl)?.episodes.length ?? 0,
      ),
  ];
}

List<Map> _newEpisodes() {
  final library = PodcastLibrary.instance;
  return [
    for (final item in library.newEpisodes(limit: 30))
      _episodeSong(library, item.episode, item.show),
  ];
}

List<Map> _episodesOf(String feedUrl) {
  final library = PodcastLibrary.instance;
  final feed = library.feedOf(feedUrl);
  if (feed == null) return const [];
  return [
    for (final episode in feed.episodes.take(100))
      _episodeSong(library, episode, feed.show),
  ];
}

/// An episode as a song map, with how far it was heard (the car draws a
/// progress bar on the row).
Map _episodeSong(
  PodcastLibrary library,
  PodcastEpisode episode,
  PodcastShow show,
) {
  final progress = library.progressOf(episode.key);
  return {
    ...library.songOf(episode, show),
    'breezeProgress': progress.played ? 1.0 : (progress.fraction ?? 0.0),
  };
}

List<AutoServer> _servers() {
  final store = ServerStore.instance;
  if (!store.hasServers) return const [];
  return [
    for (final server in store.servers.value)
      (id: server.id, name: server.displayName),
  ];
}

ServerCatalog? _catalog(String serverId) {
  final store = ServerStore.instance;
  final server = store.byId(serverId);
  return server == null ? null : store.catalogFor(server);
}

Future<List<AutoServerItem>> _serverItems(String serverId) async {
  final catalog = _catalog(serverId);
  if (catalog == null) return const [];
  final results = await Future.wait([
    catalog.albums(limit: 60, sort: ServerAlbumSort.newest),
    catalog.playlists(),
  ]);
  final albums = results[0] as List<ServerAlbum>;
  final playlists = results[1] as List<ServerPlaylist>;
  return [
    for (final playlist in playlists.take(40))
      (
        kind: 'p',
        id: playlist.id,
        title: playlist.name,
        subtitle: null,
        image: playlist.image,
      ),
    for (final album in albums)
      (
        kind: 'a',
        id: album.id,
        title: album.title,
        subtitle: album.artist.isEmpty ? null : album.artist,
        image: album.image,
      ),
  ];
}

Future<List<Map>> _serverSongs(String serverId, String kind, String id) async {
  final catalog = _catalog(serverId);
  if (catalog == null) return const [];
  return kind == 'p' ? catalog.playlistSongs(id) : catalog.albumSongs(id);
}

List<AutoCatalogue> _freeCatalogues() => [
  for (final catalogue in FreeMusicSettings.enabled)
    (id: catalogue.id, name: catalogue.label),
];

Future<List<Map>> _freeTracks(String catalogueId) async {
  final catalogue = FreeCatalogue.byId(catalogueId);
  if (catalogue == null || !FreeMusicSettings.isEnabled(catalogue)) {
    return const [];
  }
  final tracks = await FreeMusic.instance.topTracks(catalogue);
  return [for (final track in tracks) track.toSong()];
}
