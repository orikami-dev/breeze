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
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener, registerOndeaBackupBox;
import 'package:musify/ongaku/podcasts/podcast_client.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';

/// Box of the subscriptions and the places reached in episodes: small,
/// saved in backups.
const podcastBoxName = 'ondea_podcasts';

/// Box of the feeds as last read (rebuilt from the network) and of the
/// downloads (files of this phone): never backed up.
const podcastFeedBoxName = 'ondea_podcast_feeds';

/// A feed as last read.
class CachedPodcastFeed {
  const CachedPodcastFeed({
    required this.show,
    required this.episodes,
    required this.fetchedAt,
    this.etag,
    this.lastModified,
  });

  final PodcastShow show;

  /// Newest first.
  final List<PodcastEpisode> episodes;
  final DateTime fetchedAt;
  final String? etag;
  final String? lastModified;

  String toStorage() => jsonEncode({
    't': fetchedAt.millisecondsSinceEpoch,
    'etag': ?etag,
    'lm': ?lastModified,
    'show': show.toJson(),
    'episodes': [for (final e in episodes) e.toJson()],
  });

  static CachedPodcastFeed? fromStorage(Object? raw) {
    if (raw is! String) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final show = PodcastShow.fromJson(json['show']);
      final time = json['t'];
      final list = json['episodes'];
      if (show == null || time is! int || list is! List) return null;
      return CachedPodcastFeed(
        show: show,
        episodes: [
          for (final item in list.take(podcastMaxEpisodes))
            ?PodcastEpisode.fromJson(item),
        ],
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(time),
        etag: podcastText(json['etag']),
        lastModified: podcastText(json['lm']),
      );
    } on FormatException {
      return null;
    }
  }
}

/// An episode of a subscription, with its show.
typedef ShowEpisode = ({PodcastShow show, PodcastEpisode episode});

/// The listener's podcasts: subscriptions, feeds as last read, where each
/// episode was left, which ones were heard, downloads.
///
/// Works in memory (tests); [open] adds the two Hive boxes.
class PodcastLibrary extends ChangeNotifier {
  PodcastLibrary({this.fetcherOverride, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static PodcastLibrary instance = PodcastLibrary();

  /// Tests read feeds through their own fetcher.
  final PodcastFeedFetcher? fetcherOverride;
  final DateTime Function() _clock;

  PodcastFeedFetcher get fetcher =>
      fetcherOverride ?? PodcastFeedFetcher.shared;

  Box? _box;
  Box? _feedBox;
  Future<void>? _opening;

  /// feed key → show, in the order subscribed (newest last).
  final _subs = <String, PodcastShow>{};
  final _subscribedAt = <String, DateTime>{};
  final _feeds = <String, CachedPodcastFeed>{};
  final _episodes = <String, PodcastEpisode>{};
  final _progress = <String, EpisodeProgress>{};
  final _downloads = <String, String>{};
  final _refreshing = <String, Future<CachedPodcastFeed?>>{};

  /// Changes each time a place in an episode is saved (pages showing
  /// progress listen to it, the rest of the library does not change).
  final progressChanges = ValueNotifier<int>(0);

  /// Feeds older than this are read again when a list needs them.
  static const refreshEvery = Duration(hours: 3);

  // ------------------------------------------------------------ storage

  /// Opens the boxes (once) and loads them.
  Future<void> open() => _opening ??= _open();

  static bool _restoreListener = false;

  Future<void> _open() async {
    try {
      registerOndeaBackupBox(podcastBoxName);
      if (!_restoreListener) {
        _restoreListener = true;
        addOndeaRestoreListener(() => PodcastLibrary.instance.reload());
      }
      final box = Hive.isBoxOpen(podcastBoxName)
          ? Hive.box(podcastBoxName)
          : await Hive.openBox(podcastBoxName);
      final feeds = Hive.isBoxOpen(podcastFeedBoxName)
          ? Hive.box(podcastFeedBoxName)
          : await Hive.openBox(podcastFeedBoxName);
      attach(box, feeds);
    } catch (_) {
      // Without the boxes the podcasts stay in memory for this session.
      _opening = null;
    }
  }

  /// Uses [box] and [feedBox] from now on, and loads what they hold.
  @visibleForTesting
  void attach(Box box, Box feedBox) {
    _box = box;
    _feedBox = feedBox;
    _opening ??= Future.value();
    reload();
  }

  /// Reads the boxes again (after a restored backup).
  void reload() {
    final box = _box;
    final feedBox = _feedBox;
    if (box == null) return;
    _subs.clear();
    _subscribedAt.clear();
    _progress.clear();
    _downloads.clear();
    final subs = box.get('subs');
    if (subs is List) {
      for (final item in subs.take(500)) {
        if (item is! Map) continue;
        final show = PodcastShow.fromJson(item['show']);
        if (show == null) continue;
        _subs[show.key] = show;
        final at = item['at'];
        if (at is int) {
          _subscribedAt[show.key] = DateTime.fromMillisecondsSinceEpoch(at);
        }
      }
    }
    for (final key in box.keys) {
      if (key is! String || key.length < 3) continue;
      final id = key.substring(2);
      if (!isPodcastKey(id)) continue;
      if (key.startsWith('p:')) {
        _progress[id] = EpisodeProgress.fromJson(box.get(key));
      }
    }
    if (feedBox != null) {
      for (final key in feedBox.keys) {
        if (key is String && key.startsWith('d:')) {
          final path = feedBox.get(key);
          final id = key.substring(2);
          if (isPodcastKey(id) && path is String && path.isNotEmpty) {
            _downloads[id] = path;
          }
          continue;
        }
        if (key is! String || !key.startsWith('f:')) continue;
        final feed = CachedPodcastFeed.fromStorage(feedBox.get(key));
        if (feed == null) continue;
        final feedKey = key.substring(2);
        // Shows looked at once and left: forgotten after a month.
        if (!_subs.containsKey(feedKey) &&
            _clock().difference(feed.fetchedAt) > const Duration(days: 30) &&
            !feed.episodes.any((e) => _progress.containsKey(e.key))) {
          unawaited(feedBox.delete(key));
          continue;
        }
        _putFeed(feedKey, feed);
      }
    }
    notifyListeners();
  }

  void _saveSubs() {
    unawaited(
      _box?.put('subs', [
        for (final entry in _subs.entries)
          {
            'show': entry.value.toJson(),
            'at': ?_subscribedAt[entry.key]?.millisecondsSinceEpoch,
          },
      ]),
    );
  }

  void _putFeed(String feedKey, CachedPodcastFeed feed) {
    final previous = _feeds[feedKey];
    if (previous != null) {
      for (final e in previous.episodes) {
        _episodes.remove(e.key);
      }
    }
    _feeds[feedKey] = feed;
    for (final e in feed.episodes) {
      _episodes[e.key] = e;
    }
  }

  // ------------------------------------------------------------ subscriptions

  /// Subscribed shows, the last subscribed first.
  List<PodcastShow> get subscriptions =>
      _subs.values.toList().reversed.toList();

  bool get hasSubscriptions => _subs.isNotEmpty;

  bool isSubscribed(String feedUrl) =>
      _subs.containsKey(podcastFeedKey(feedUrl));

  void subscribe(PodcastShow show) {
    final key = show.key;
    final known = _feeds[key]?.show;
    _subs[key] = known == null ? show : known.mergedWith(show);
    _subscribedAt[key] = _clock();
    _saveSubs();
    notifyListeners();
  }

  void unsubscribe(String feedUrl) {
    final key = podcastFeedKey(feedUrl);
    if (_subs.remove(key) == null) return;
    _subscribedAt.remove(key);
    _saveSubs();
    notifyListeners();
  }

  // ------------------------------------------------------------ feeds

  CachedPodcastFeed? feedOf(String feedUrl) => _feeds[podcastFeedKey(feedUrl)];

  /// The show as best known: its feed, else its subscription.
  PodcastShow? showOf(String feedUrl) {
    final key = podcastFeedKey(feedUrl);
    return _feeds[key]?.show ?? _subs[key];
  }

  bool isRefreshing(String feedUrl) =>
      _refreshing.containsKey(podcastFeedKey(feedUrl));

  /// Reads the feed again when it is older than [maxAge] (always with
  /// zero). Several calls for one feed share one request. Throws
  /// [PodcastException] when the feed cannot be read; what was known stays.
  Future<CachedPodcastFeed?> refresh(
    String feedUrl, {
    Duration maxAge = Duration.zero,
    PodcastShow? directory,
  }) {
    final key = podcastFeedKey(feedUrl);
    final known = _feeds[key];
    if (known != null &&
        maxAge > Duration.zero &&
        _clock().difference(known.fetchedAt) < maxAge) {
      return Future.value(known);
    }
    final running = _refreshing[key];
    if (running != null) return running;
    final future = _refresh(key, feedUrl, known, directory).whenComplete(() {
      _refreshing.remove(key);
      notifyListeners();
    });
    _refreshing[key] = future;
    notifyListeners();
    return future;
  }

  Future<CachedPodcastFeed?> _refresh(
    String key,
    String feedUrl,
    CachedPodcastFeed? known,
    PodcastShow? directory,
  ) async {
    final url = known?.show.feedUrl ?? _subs[key]?.feedUrl ?? feedUrl;
    final fetch = await fetcher.fetch(
      url,
      etag: known?.etag,
      lastModified: known?.lastModified,
    );
    final now = _clock();
    CachedPodcastFeed cached;
    final feed = fetch.feed;
    if (feed == null) {
      if (known == null) return null;
      cached = CachedPodcastFeed(
        show: known.show,
        episodes: known.episodes,
        fetchedAt: now,
        etag: known.etag,
        lastModified: known.lastModified,
      );
    } else {
      // The directory's picture and author fill what the feed leaves out.
      var show = feed.show.copyWith(feedUrl: fetch.url);
      final extra = directory ?? _subs[key] ?? known?.show;
      if (extra != null) show = show.mergedWith(extra);
      cached = CachedPodcastFeed(
        show: show,
        episodes: feed.episodes,
        fetchedAt: now,
        etag: fetch.etag,
        lastModified: fetch.lastModified,
      );
    }
    _putFeed(key, cached);
    unawaited(_feedBox?.put('f:$key', cached.toStorage()));
    if (_subs.containsKey(key)) {
      _subs[key] = cached.show;
      _saveSubs();
    }
    return cached;
  }

  /// Reads the subscriptions' feeds older than [maxAge], two at a time.
  /// Never throws: a feed out of reach keeps what was known.
  Future<void> refreshSubscriptions({Duration maxAge = refreshEvery}) async {
    final urls = [for (final show in _subs.values) show.feedUrl];
    var next = 0;
    Future<void> worker() async {
      while (next < urls.length) {
        final url = urls[next++];
        try {
          await refresh(url, maxAge: maxAge);
        } catch (_) {}
      }
    }

    await Future.wait([worker(), worker()]);
  }

  // ------------------------------------------------------------ episodes

  PodcastEpisode? episode(String key) => _episodes[key];

  /// The show of an episode known to the library.
  PodcastShow? showOfEpisode(PodcastEpisode episode) => showOf(episode.feedUrl);

  /// Episodes of the subscriptions from the last [days] days not heard
  /// yet, newest first.
  List<ShowEpisode> newEpisodes({int limit = 40, int days = 30}) {
    final since = _clock().subtract(Duration(days: days));
    final list = <ShowEpisode>[];
    for (final entry in _subs.entries) {
      final feed = _feeds[entry.key];
      if (feed == null) continue;
      for (final e in feed.episodes) {
        final date = e.published;
        if (date == null || date.isBefore(since)) continue;
        if (progressOf(e.key).played) continue;
        list.add((show: feed.show, episode: e));
      }
    }
    list.sort((a, b) => b.episode.published!.compareTo(a.episode.published!));
    return list.take(limit).toList();
  }

  /// The audio address of an episode (for the player). An episode not
  /// known any more (feed box cleared): the subscriptions are read again.
  Future<String?> audioUrlOf(String key) async {
    await open();
    var episode = _episodes[key];
    if (episode == null && _subs.isNotEmpty) {
      await refreshSubscriptions(maxAge: const Duration(minutes: 10));
      episode = _episodes[key];
    }
    return episode?.audioUrl;
  }

  /// Musify's song map of [episode], with its downloaded copy if any.
  Map<String, dynamic> songOf(PodcastEpisode episode, [PodcastShow? show]) =>
      episode.toSong(
        show ?? showOfEpisode(episode),
        audioPath: downloadedPath(episode.key),
      );

  // ------------------------------------------------------------ progress

  EpisodeProgress progressOf(String key) =>
      _progress[key] ?? EpisodeProgress.none;

  /// Saves where [key] was left. Near the end, the episode counts as heard
  /// and starts again from the beginning next time.
  void savePosition(String key, Duration position, Duration? duration) {
    if (!isPodcastKey(key)) return;
    final total = duration ?? _episodes[key]?.duration;
    if (podcastNearEnd(position, total)) {
      if (!progressOf(key).played) markPlayed(key, true);
      return;
    }
    final previous = _progress[key];
    if (previous != null &&
        !previous.played &&
        (previous.position - position).abs() < const Duration(seconds: 1)) {
      return;
    }
    _setProgress(
      key,
      EpisodeProgress(position: position, duration: total, updatedAt: _clock()),
    );
  }

  void markPlayed(String key, bool played) {
    if (!isPodcastKey(key)) return;
    _setProgress(
      key,
      EpisodeProgress(
        duration: _progress[key]?.duration ?? _episodes[key]?.duration,
        played: played,
        updatedAt: _clock(),
      ),
    );
    notifyListeners();
  }

  void _setProgress(String key, EpisodeProgress progress) {
    _progress[key] = progress;
    unawaited(_box?.put('p:$key', progress.toJson()));
    progressChanges.value++;
  }

  // ------------------------------------------------------------ downloads

  /// The downloaded copy of an episode, if it is still there.
  String? downloadedPath(String key) {
    final path = _downloads[key];
    if (path == null) return null;
    try {
      if (File(path).existsSync()) return path;
    } catch (_) {}
    return null;
  }

  bool isDownloaded(String key) => downloadedPath(key) != null;

  void setDownloaded(String key, String? path) {
    if (!isPodcastKey(key)) return;
    if (path == null) {
      _downloads.remove(key);
      unawaited(_feedBox?.delete('d:$key'));
    } else {
      _downloads[key] = path;
      unawaited(_feedBox?.put('d:$key', path));
    }
    notifyListeners();
  }

  /// Every downloaded episode key.
  Iterable<String> get downloadedKeys => _downloads.keys;
}
