/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:musify/ongaku/radio/radio_station.dart'
    show cleanRadioText, cleanRadioUrl;
import 'package:musify/ongaku/reseau/net_guards.dart' show ondeaSafeCoverUrl;
import 'package:musify/ongaku/sources/source_ids.dart';

/// Source id of podcast episodes: their songs are `src:podcast:<key>`.
const podcastSourceId = 'podcast';

/// Characters kept of a show's or an episode's description.
const podcastMaxDescription = 1200;

/// Episodes kept of one feed (the newest).
const podcastMaxEpisodes = 300;

final _keyPattern = RegExp(r'^[0-9a-f]{24}$');

/// True for the song id of a podcast episode.
bool isPodcastSongId(Object? id) => ondeaSourceOf(id) == podcastSourceId;

/// The episode key of a podcast song id, or null.
String? podcastKeyOf(Object? id) {
  if (!isPodcastSongId(id)) return null;
  final key = ondeaSourceItemOf(id);
  return key != null && _keyPattern.hasMatch(key) ? key : null;
}

bool isPodcastKey(Object? key) => key is String && _keyPattern.hasMatch(key);

/// The part of a feed address that names the feed: host (lower case,
/// without `www.` or default port), path and query. The scheme is left out
/// so a feed moved from http to https keeps its episodes' keys.
String podcastFeedIdentity(String feedUrl) {
  final uri = Uri.tryParse(feedUrl.trim());
  if (uri == null) return feedUrl.trim();
  var host = uri.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  final port = uri.hasPort && uri.port != 80 && uri.port != 443
      ? ':${uri.port}'
      : '';
  var path = uri.path;
  if (path.endsWith('/') && path.length > 1) {
    path = path.substring(0, path.length - 1);
  }
  final query = uri.hasQuery ? '?${uri.query}' : '';
  return '$host$port$path$query';
}

String _hash(String text) =>
    sha1.convert(utf8.encode(text)).toString().substring(0, 24);

/// Stable key of a feed (24 hex characters).
String podcastFeedKey(String feedUrl) =>
    _hash('feed\u0000${podcastFeedIdentity(feedUrl)}');

/// Stable key of an episode: its feed and its guid (else its audio
/// address, else its title and date). Same feed and guid, same key, on
/// every refresh and every phone.
String podcastEpisodeKey(
  String feedUrl, {
  String? guid,
  String? enclosureUrl,
  String? title,
  DateTime? published,
}) {
  final String id;
  if (guid != null && guid.trim().isNotEmpty) {
    id = 'g:${guid.trim()}';
  } else if (enclosureUrl != null && enclosureUrl.trim().isNotEmpty) {
    id = 'u:${enclosureUrl.trim()}';
  } else {
    id = 't:${title?.trim() ?? ''}|${published?.toUtc().toIso8601String()}';
  }
  return _hash('${podcastFeedIdentity(feedUrl)}\u0000$id');
}

/// Text read from a feed or a directory: control and direction characters
/// removed, spaces folded, cut to [max] characters.
String? podcastText(Object? value, {int max = 200}) =>
    cleanRadioText(value, max: max);

final _loopback = RegExp(
  r'^(localhost|127\.\d+\.\d+\.\d+|0\.0\.0\.0|\[?::1\]?)$',
);

/// An http(s) address with a host, no credentials and no space; never this
/// phone itself (the player's proxy listens there). [httpsOnly] refuses
/// plain HTTP.
Uri? podcastUrl(Object? value, {bool httpsOnly = false}) {
  final uri = cleanRadioUrl(value, httpsOnly: httpsOnly);
  if (uri == null || _loopback.hasMatch(uri.host.toLowerCase())) return null;
  return uri;
}

/// A podcast show: what a directory or its feed says about it.
class PodcastShow {
  const PodcastShow({
    required this.feedUrl,
    required this.title,
    this.author,
    this.description,
    this.artwork,
    this.itunesId,
    this.link,
  });

  /// Its RSS feed (https whenever it works over https).
  final String feedUrl;
  final String title;
  final String? author;

  /// Plain text, no HTML.
  final String? description;

  /// https only.
  final String? artwork;

  /// Apple's id, for shows found in the directory.
  final int? itunesId;

  /// The show's web site (shown, never opened by the app on its own).
  final String? link;

  String get key => podcastFeedKey(feedUrl);

  PodcastShow copyWith({
    String? feedUrl,
    String? title,
    String? author,
    String? description,
    String? artwork,
    int? itunesId,
  }) => PodcastShow(
    feedUrl: feedUrl ?? this.feedUrl,
    title: title ?? this.title,
    author: author ?? this.author,
    description: description ?? this.description,
    artwork: artwork ?? this.artwork,
    itunesId: itunesId ?? this.itunesId,
    link: link,
  );

  /// Missing fields of this show taken from [other] (the feed fills what
  /// the directory did not say, and the other way round).
  PodcastShow mergedWith(PodcastShow other) => PodcastShow(
    feedUrl: feedUrl,
    title: title.isNotEmpty ? title : other.title,
    author: author ?? other.author,
    description: description ?? other.description,
    artwork: artwork ?? other.artwork,
    itunesId: itunesId ?? other.itunesId,
    link: link ?? other.link,
  );

  Map<String, Object?> toJson() => {
    'feedUrl': feedUrl,
    'title': title,
    'author': ?author,
    'description': ?description,
    'artwork': ?artwork,
    'itunesId': ?itunesId,
    'link': ?link,
  };

  /// Read back from storage, through the same checks as the network.
  static PodcastShow? fromJson(Object? json) {
    if (json is! Map) return null;
    final feed = podcastUrl(json['feedUrl']);
    final title = podcastText(json['title']);
    if (feed == null || title == null) return null;
    final id = json['itunesId'];
    return PodcastShow(
      feedUrl: feed.toString(),
      title: title,
      author: podcastText(json['author']),
      description: podcastText(json['description'], max: podcastMaxDescription),
      artwork: ondeaSafeCoverUrl(
        json['artwork'] is String ? json['artwork'] as String : null,
      ),
      itunesId: id is int && id > 0 ? id : null,
      link: podcastUrl(json['link'], httpsOnly: true)?.toString(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PodcastShow && other.key == key && other.title == title;

  @override
  int get hashCode => Object.hash(key, title);
}

/// One episode of a feed.
class PodcastEpisode {
  const PodcastEpisode({
    required this.key,
    required this.feedUrl,
    required this.title,
    required this.audioUrl,
    this.guid,
    this.published,
    this.duration,
    this.description,
    this.image,
    this.mimeType,
    this.bytes,
  });

  /// Stable key ([podcastEpisodeKey]).
  final String key;
  final String feedUrl;
  final String title;

  /// The enclosure: http or https (plain HTTP plays through the player's
  /// local proxy).
  final String audioUrl;
  final String? guid;
  final DateTime? published;
  final Duration? duration;

  /// Plain text, no HTML.
  final String? description;

  /// The episode's own picture (https), if any.
  final String? image;
  final String? mimeType;

  /// Size the feed announces, if any.
  final int? bytes;

  String get songId => ondeaSourceSongId(podcastSourceId, key);

  bool get isPlainHttp => audioUrl.startsWith('http:');

  Map<String, Object?> toJson() => {
    'key': key,
    'feedUrl': feedUrl,
    'title': title,
    'audioUrl': audioUrl,
    'guid': ?guid,
    'published': ?published?.millisecondsSinceEpoch,
    'duration': ?duration?.inSeconds,
    'description': ?description,
    'image': ?image,
    'mimeType': ?mimeType,
    'bytes': ?bytes,
  };

  static PodcastEpisode? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    final feed = podcastUrl(json['feedUrl']);
    final title = podcastText(json['title'], max: 300);
    final audio = podcastUrl(json['audioUrl']);
    if (!isPodcastKey(key) || feed == null || title == null || audio == null) {
      return null;
    }
    final published = json['published'];
    final duration = json['duration'];
    final bytes = json['bytes'];
    return PodcastEpisode(
      key: key as String,
      feedUrl: feed.toString(),
      title: title,
      audioUrl: audio.toString(),
      guid: podcastText(json['guid'], max: 500),
      published: published is int
          ? DateTime.fromMillisecondsSinceEpoch(published, isUtc: true)
          : null,
      duration: duration is int && duration > 0 && duration < 1000000
          ? Duration(seconds: duration)
          : null,
      description: podcastText(json['description'], max: podcastMaxDescription),
      image: ondeaSafeCoverUrl(
        json['image'] is String ? json['image'] as String : null,
      ),
      mimeType: podcastText(json['mimeType'], max: 60),
      bytes: bytes is int && bytes > 0 ? bytes : null,
    );
  }

  /// Musify's song map, so the queue, the mini player, the notification and
  /// Android Auto play it like any song. [audioPath]: a downloaded copy.
  Map<String, dynamic> toSong(PodcastShow? show, {String? audioPath}) {
    final picture = image ?? show?.artwork ?? '';
    return {
      'ytid': songId,
      'title': title,
      'artist': show?.title ?? '',
      'album': show?.title ?? '',
      'image': picture,
      'lowResImage': picture,
      'highResImage': picture,
      'duration': duration?.inSeconds ?? 0,
      'isLive': false,
      'source': podcastSourceId,
      'audioPath': ?audioPath,
    };
  }
}

/// A feed as read: the show and its episodes, newest first.
class PodcastFeed {
  const PodcastFeed({
    required this.show,
    required this.episodes,
    this.truncated = false,
  });

  final PodcastShow show;
  final List<PodcastEpisode> episodes;

  /// The feed was larger than the app reads: only its first part is here.
  final bool truncated;
}

/// Where an episode stands for this listener.
class EpisodeProgress {
  const EpisodeProgress({
    this.position = Duration.zero,
    this.duration,
    this.played = false,
    this.updatedAt,
  });

  final Duration position;
  final Duration? duration;
  final bool played;
  final DateTime? updatedAt;

  static const none = EpisodeProgress();

  /// Started and not finished.
  bool get started => !played && position > const Duration(seconds: 15);

  /// 0 to 1, when the length is known.
  double? get fraction {
    final total = duration;
    if (total == null || total.inMilliseconds <= 0) return null;
    return (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
  }

  Map<String, Object?> toJson() => {
    'p': position.inMilliseconds,
    'd': ?duration?.inMilliseconds,
    if (played) 'x': true,
    't': ?updatedAt?.millisecondsSinceEpoch,
  };

  static EpisodeProgress fromJson(Object? json) {
    if (json is! Map) return none;
    final p = json['p'];
    final d = json['d'];
    final t = json['t'];
    return EpisodeProgress(
      position: p is int && p > 0 ? Duration(milliseconds: p) : Duration.zero,
      duration: d is int && d > 0 ? Duration(milliseconds: d) : null,
      played: json['x'] == true,
      updatedAt: t is int ? DateTime.fromMillisecondsSinceEpoch(t) : null,
    );
  }
}

/// True when [position] is close enough to the end of [duration] to call
/// the episode heard: the last 45 seconds, or 95 %.
bool podcastNearEnd(Duration position, Duration? duration) {
  if (duration == null || duration <= Duration.zero) return false;
  final left = duration - position;
  return (left <= const Duration(seconds: 45) && position * 2 >= duration) ||
      position.inMilliseconds >= duration.inMilliseconds * 0.95;
}
