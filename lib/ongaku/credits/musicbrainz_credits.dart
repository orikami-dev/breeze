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

import 'package:http/http.dart' as http;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/credits/credits_model.dart';
import 'package:musify/ongaku/storage/artwork/cover_lookup.dart'
    show PoliteRateLimiter, RateLimitFull, coverMatches, matchTitleKey;
import 'package:musify/ongaku/storage/title_cleaner.dart';

/// Breeze 2.4: the credits of a song from MusicBrainz
/// (https://musicbrainz.org/doc/MusicBrainz_API), free and open data.
///
/// Only the song's title, artist and duration leave the phone, over HTTPS,
/// and only when the person opens « Crédits ». Three requests at most, one
/// a second or slower as MusicBrainz asks, with an application User-Agent:
///
/// 1. a recording search by title and artist;
/// 2. the recording that matches strictly (title, artist, and duration
///    within [durationTolerance]), with its people and its works' people
///    (composer, lyricist, writer), its producers and performers;
/// 3. its release, for the label.
///
/// When unsure, nothing: [CreditsStatus.notFound].
class MusicBrainzCredits {
  MusicBrainzCredits({
    http.Client? client,
    PoliteRateLimiter? limiter,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       _limiter =
           limiter ?? PoliteRateLimiter(const Duration(milliseconds: 1100));

  /// Asked by MusicBrainz: the application, its version and where it
  /// lives. No personal data.
  static const userAgent =
      'Breeze/2.4 ( https://github.com/orikami-dev/breeze )';

  static const host = 'musicbrainz.org';

  /// Responses larger than this are refused.
  static const maxBytes = 2 * 1024 * 1024;

  final http.Client _client;
  final PoliteRateLimiter _limiter;
  final Duration timeout;

  /// The credits of the song [title] by [artist], [duration] seconds long
  /// (null when unknown: then only a near-certain search hit is kept).
  Future<CreditsResult> find({
    required String title,
    required String artist,
    int? duration,
    String? album,
  }) async {
    final track = cleanTrackTitle(title, artist: artist);
    final cleanTitle = track.title;
    final cleanArtist = track.artist;
    if (matchTitleKey(cleanTitle).length < 2 ||
        normalizeForMatch(cleanArtist).isEmpty) {
      return const CreditsResult.notFound();
    }
    try {
      final search = await _getJson(
        Uri.https(host, '/ws/2/recording', {
          'query':
              'recording:${_quoted(cleanTitle)} AND '
              'artist:${_quoted(cleanArtist)}',
          'fmt': 'json',
          'limit': '15',
        }),
      );
      final hit = pickRecording(
        search,
        title: cleanTitle,
        artist: cleanArtist,
        duration: duration,
      );
      if (hit == null) return const CreditsResult.notFound();
      final id = hit['id'] as String;

      final recording = await _getJson(
        Uri.https(host, '/ws/2/recording/$id', {
          'inc':
              'artist-credits+releases+artist-rels+work-rels+work-level-rels',
          'fmt': 'json',
        }),
      );
      var credits = parseRecording(recording);
      if (credits == null) return const CreditsResult.notFound();

      // The search hit's releases carry their type (album, single...).
      final release =
          pickRelease(hit, album: album) ??
          pickRelease(recording, album: album);
      if (release != null) {
        credits = credits.copyWith(
          album: release.title,
          releaseDate: credits.releaseDate ?? release.date,
        );
        try {
          final label = parseLabel(
            await _getJson(
              Uri.https(host, '/ws/2/release/${release.id}', {
                'inc': 'labels',
                'fmt': 'json',
              }),
            ),
          );
          if (label != null) credits = credits.copyWith(label: label);
        } on Object catch (e) {
          // The label is a bonus: the rest stays.
          logger.log('Breeze credits: no label (${_reason(e)})');
        }
      }
      return CreditsResult(CreditsStatus.found, credits);
    } on Object catch (e) {
      logger.log('Breeze credits: MusicBrainz unavailable (${_reason(e)})');
      return const CreditsResult.unavailable();
    }
  }

  static String _reason(Object e) => e is RateLimitFull
      ? 'busy'
      : e is TimeoutException
      ? 'timeout'
      : e is CreditsHttpError
      ? 'HTTP ${e.status}'
      : e.runtimeType.toString();

  static String _quoted(String s) =>
      '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  Future<Object?> _getJson(Uri uri) => _limiter.run(() async {
    final response = await _client
        .get(
          uri,
          headers: {'Accept': 'application/json', 'User-Agent': userAgent},
        )
        .timeout(timeout);
    // 503 (and 429) is how MusicBrainz says "slow down": nothing is
    // retried at once, the sheet says the credits are not available.
    if (response.statusCode != 200) {
      throw CreditsHttpError(response.statusCode);
    }
    if (response.bodyBytes.length > maxBytes) {
      throw const FormatException('too large');
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  });

  /// The seconds a recording's length may differ from the song's.
  static int durationTolerance(int seconds) =>
      seconds * 3 ~/ 100 > 4 ? seconds * 3 ~/ 100 : 4;

  /// The search hit that is this very song (its `id` checked), or null.
  static Map? pickRecording(
    Object? search, {
    required String title,
    required String artist,
    int? duration,
  }) {
    if (search is! Map) return null;
    final recordings = search['recordings'];
    if (recordings is! List) return null;
    for (final r in recordings.take(25).whereType<Map>()) {
      final id = r['id'];
      final gotTitle = r['title'];
      if (id is! String || !_mbid.hasMatch(id) || gotTitle is! String) {
        continue;
      }
      final credit = artistCreditText(r['artist-credit']);
      if (credit == null) continue;
      if (!coverMatches(
        wantArtist: artist,
        wantTitle: title,
        gotArtist: credit,
        gotTitle: gotTitle,
      )) {
        continue;
      }
      final length = r['length'];
      if (duration != null && duration > 0) {
        if (length is! num || length <= 0) continue;
        final diff = (length / 1000 - duration).abs();
        if (diff > durationTolerance(duration)) continue;
      } else {
        // No duration to check against: only a near-certain hit.
        final score = r['score'];
        if (score is! num || score < 98) continue;
      }
      return r;
    }
    return null;
  }

  /// "A feat. B" from an `artist-credit` list.
  static String? artistCreditText(Object? credit) {
    if (credit is! List || credit.isEmpty) return null;
    final buffer = StringBuffer();
    for (final c in credit.take(20).whereType<Map>()) {
      final name = c['name'] ?? (c['artist'] is Map ? c['artist']['name'] : '');
      final join = c['joinphrase'];
      buffer
        ..write(name is String ? name : '')
        ..write(join is String ? join : '');
    }
    return creditsText(buffer.toString(), max: 300);
  }

  /// The people of a recording lookup.
  static SongCredits? parseRecording(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    final writers = CreditPeopleBuilder();
    final producers = CreditPeopleBuilder();
    final performers = CreditPeopleBuilder();

    final relations = json['relations'];
    if (relations is List) {
      for (final rel in relations.take(200).whereType<Map>()) {
        final type = rel['type'];
        final target = rel['target-type'];
        if (target == 'artist') {
          final name = _artistName(rel);
          switch (type) {
            case 'producer':
              producers.add(name, CreditRole.producer);
            case 'vocal':
              performers.add(name, _attribute(rel) ?? CreditRole.vocals);
            case 'instrument':
              performers.add(name, _attribute(rel));
            case 'performer':
            case 'performing orchestra':
              performers.add(name, _attribute(rel));
            case 'composer':
            case 'lyricist':
            case 'writer':
              writers.add(name, type);
          }
        } else if (target == 'work' && type == 'performance') {
          final work = rel['work'];
          final workRels = work is Map ? work['relations'] : null;
          if (workRels is! List) continue;
          for (final w in workRels.take(100).whereType<Map>()) {
            if (w['target-type'] != 'artist') continue;
            final wt = w['type'];
            final name = _artistName(w);
            switch (wt) {
              case 'composer':
              case 'lyricist':
              case 'writer':
                writers.add(name, wt);
              case 'librettist':
                writers.add(name, CreditRole.lyricist);
            }
          }
        }
      }
    }

    final credit = json['artist-credit'];
    return SongCredits(
      artists: [
        if (credit is List)
          for (final c in credit.take(creditsMaxPeople).whereType<Map>())
            ?creditsText(
              c['name'] ?? (c['artist'] is Map ? c['artist']['name'] : null),
            ),
      ],
      writers: writers.build(),
      producers: producers.build(),
      performers: performers.build(),
      releaseDate: creditsDate(json['first-release-date']),
      duration: json['length'] is num
          ? creditsSeconds((json['length'] as num) / 1000)
          : null,
    );
  }

  static Object? _artistName(Map rel) {
    final artist = rel['artist'];
    if (artist is! Map) return null;
    // The name as credited on this song, else the artist's name.
    final credited = rel['target-credit'];
    return credited is String && credited.trim().isNotEmpty
        ? credited
        : artist['name'];
  }

  static String? _attribute(Map rel) {
    final attributes = rel['attributes'];
    if (attributes is! List) return null;
    for (final a in attributes) {
      if (a is String && a != 'additional' && a != 'guest') return a;
    }
    return null;
  }

  /// The release the album and the label come from: the one named like
  /// [album] when there is one, else the first official album, single or
  /// EP, oldest first.
  static ({String id, String title, String? date})? pickRelease(
    Object? json, {
    String? album,
  }) {
    if (json is! Map) return null;
    final releases = json['releases'];
    if (releases is! List) return null;
    final candidates = <({String id, String title, String? date, int rank})>[];
    final wantAlbum = album == null ? '' : matchTitleKey(album);
    for (final r in releases.take(100).whereType<Map>()) {
      final id = r['id'];
      final title = creditsText(r['title'], max: creditsMaxAlbum);
      if (id is! String || !_mbid.hasMatch(id) || title == null) continue;
      final group = r['release-group'];
      final type = group is Map ? group['primary-type'] : null;
      final secondary = group is Map ? group['secondary-types'] : null;
      var rank = 0;
      if (wantAlbum.isNotEmpty && matchTitleKey(title) != wantAlbum) rank += 8;
      if (r['status'] != 'Official') rank += 4;
      if (type != 'Album' && type != 'Single' && type != 'EP') rank += 2;
      if (secondary is List && secondary.isNotEmpty) rank += 1;
      candidates.add((
        id: id,
        title: title,
        date: creditsDate(r['date']),
        rank: rank,
      ));
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final byRank = a.rank - b.rank;
      if (byRank != 0) return byRank;
      return (a.date ?? '9999').compareTo(b.date ?? '9999');
    });
    final best = candidates.first;
    return (id: best.id, title: best.title, date: best.date);
  }

  /// The first label of a release lookup (`inc=labels`).
  static String? parseLabel(Object? json) {
    if (json is! Map) return null;
    final info = json['label-info'];
    if (info is! List) return null;
    for (final i in info.take(10).whereType<Map>()) {
      final label = i['label'];
      if (label is! Map) continue;
      final name = creditsText(label['name']);
      // "[no label]" is MusicBrainz's way of saying there is none.
      if (name != null && !name.startsWith('[')) return name;
    }
    return null;
  }
}

class CreditsHttpError implements Exception {
  const CreditsHttpError(this.status);
  final int status;
  @override
  String toString() => 'HTTP $status';
}

final _mbid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
