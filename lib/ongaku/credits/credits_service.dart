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
import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart' show sha1;
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/credits/credits_model.dart';
import 'package:musify/ongaku/credits/musicbrainz_credits.dart';
import 'package:musify/ongaku/storage/artwork/cover_lookup.dart'
    show matchTitleKey;
import 'package:musify/ongaku/storage/title_cleaner.dart';

/// Breeze 2.4: where looked-up credits are kept, with when.
abstract class CreditsStore {
  /// The stored entry: `found` credits or a miss, and its time.
  ({SongCredits? credits, DateTime at})? read(String key);
  Future<void> write(String key, SongCredits? credits, DateTime at);
}

/// For tests.
class MemoryCreditsStore implements CreditsStore {
  final values = <String, ({SongCredits? credits, DateTime at})>{};

  @override
  ({SongCredits? credits, DateTime at})? read(String key) => values[key];

  @override
  Future<void> write(String key, SongCredits? credits, DateTime at) async =>
      values[key] = (credits: credits, at: at);
}

/// The Hive 'cache' box, next to Musify's own entries: `<key>` holds the
/// JSON, `<key>_date` the time, so Musify's clean-up of old entries
/// (`cleanupOldCacheEntries`, 30 days) also removes these.
class HiveCreditsStore implements CreditsStore {
  Box? get _box => Hive.isBoxOpen('cache') ? Hive.box('cache') : null;

  @override
  ({SongCredits? credits, DateTime at})? read(String key) {
    try {
      final box = _box;
      if (box == null) return null;
      final raw = box.get(key);
      final at = box.get('${key}_date');
      if (raw is! String || at is! DateTime || raw.length > 64 * 1024) {
        return null;
      }
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      if (json['found'] != true) return (credits: null, at: at);
      final credits = SongCredits.fromJson(json['credits']);
      return credits == null ? null : (credits: credits, at: at);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, SongCredits? credits, DateTime at) async {
    try {
      final box = _box;
      if (box == null) return;
      await box.put(
        key,
        jsonEncode({'found': credits != null, 'credits': credits?.toJson()}),
      );
      await box.put('${key}_date', at);
    } catch (_) {}
  }
}

/// What a song map tells about itself.
class CreditsQuery {
  const CreditsQuery({
    required this.title,
    required this.artist,
    this.duration,
    this.album,
    this.localPath,
  });

  factory CreditsQuery.fromSong(Map song) {
    final local = song['isLocal'] == true;
    final path = song['audioPath'];
    // Musify's mediaItemToMap writes a missing album as 'null'.
    final album = creditsText(song['album'], max: creditsMaxAlbum);
    return CreditsQuery(
      title: creditsText(song['title'], max: 300) ?? '',
      artist: creditsText(song['artist'], max: 300) ?? '',
      duration: creditsSeconds(song['duration']),
      album: album == null || album == 'null' ? null : album,
      localPath: local && path is String && path.isNotEmpty ? path : null,
    );
  }

  final String title;
  final String artist;
  final int? duration;
  final String? album;

  /// A file on the phone: its tags are read first.
  final String? localPath;
}

/// Breeze 2.4: the credits of a song. A file's own tags first, then the
/// cache, then MusicBrainz (only when `online`, and only when asked: the
/// Crédits sheet).
class OndeaCredits {
  OndeaCredits({
    MusicBrainzCredits? musicBrainz,
    CreditsStore? store,
    DateTime Function()? now,
    SongCredits? Function(String path)? readTags,
  }) : _musicBrainz = musicBrainz ?? MusicBrainzCredits(),
       store = store ?? HiveCreditsStore(),
       _now = now ?? DateTime.now,
       _readTags = readTags ?? creditsFromTags;

  final MusicBrainzCredits _musicBrainz;
  final CreditsStore store;
  final DateTime Function() _now;
  final SongCredits? Function(String path) _readTags;

  /// How long found credits are trusted (Musify's clean-up drops cache
  /// entries after 30 days anyway).
  static const foundLifetime = Duration(days: 30);

  /// How long a miss is remembered before asking again.
  static const missLifetime = Duration(days: 3);

  /// The cache key of [q]: its artist, title and duration (in 5 s steps),
  /// hashed (Hive keys are short ASCII).
  static String keyFor(CreditsQuery q) {
    final track = cleanTrackTitle(q.title, artist: q.artist);
    final d = q.duration == null ? '' : '${(q.duration! / 5).round()}';
    final text =
        '${normalizeForMatch(track.artist)}|${matchTitleKey(track.title)}|$d';
    return 'breezeCredits_${sha1.convert(utf8.encode(text))}';
  }

  /// The credits of [q]; [online] false reads only the tags and the cache.
  Future<CreditsResult> load(CreditsQuery q, {bool online = true}) async {
    SongCredits? tags;
    final path = q.localPath;
    if (path != null) {
      try {
        tags = _readTags(path);
      } catch (_) {}
      if (tags != null && tags.hasPeople) {
        return CreditsResult(CreditsStatus.found, _withSong(tags, q));
      }
    }

    final key = keyFor(q);
    final known = store.read(key);
    final now = _now();
    if (known != null) {
      final age = now.difference(known.at);
      final credits = known.credits;
      if (credits != null && age < foundLifetime && !age.isNegative) {
        return CreditsResult(CreditsStatus.found, _withSong(credits, q));
      }
      if (credits == null && age < missLifetime && !age.isNegative) {
        return _miss(tags, q);
      }
    }
    if (!online || q.title.isEmpty || q.artist.isEmpty) {
      if (tags != null && !tags.isEmpty) {
        return CreditsResult(CreditsStatus.found, _withSong(tags, q));
      }
      return online
          ? const CreditsResult.notFound()
          : const CreditsResult.unavailable();
    }

    final result = await _musicBrainz.find(
      title: q.title,
      artist: q.artist,
      duration: q.duration,
      album: q.album,
    );
    switch (result.status) {
      case CreditsStatus.found:
        await store.write(key, result.credits, now);
        return CreditsResult(
          CreditsStatus.found,
          _withSong(result.credits!, q),
        );
      case CreditsStatus.notFound:
        await store.write(key, null, now);
        return _miss(tags, q);
      case CreditsStatus.unavailable:
        if (tags != null && !tags.isEmpty) {
          return CreditsResult(CreditsStatus.found, _withSong(tags, q));
        }
        return result;
    }
  }

  CreditsResult _miss(SongCredits? tags, CreditsQuery q) =>
      tags != null && !tags.isEmpty
      ? CreditsResult(CreditsStatus.found, _withSong(tags, q))
      : const CreditsResult.notFound();

  /// The song's own album and duration win: they are what plays.
  static SongCredits _withSong(SongCredits c, CreditsQuery q) => c.copyWith(
    album: c.album ?? q.album,
    duration: q.duration ?? c.duration,
    artists: c.artists.isEmpty && q.artist.isNotEmpty ? [q.artist] : null,
  );
}

/// The app's one credits service (one MusicBrainz pace for all sheets).
final ondeaCredits = OndeaCredits();

final _separators = RegExp(r'\s*(?:;|/|\x00| & |, )\s*');

/// The credits a file's tags hold (ID3 TCOM, TEXT, TPUB; Vorbis COMPOSER,
/// PRODUCER, PERFORMER, ORGANIZATION; APE COMPOSER, PERFORMER).
SongCredits? creditsFromTags(String path) {
  final file = File(path);
  if (!file.existsSync()) return null;
  final tag = readAllMetadata(file, getImage: false);
  final writers = CreditPeopleBuilder();
  final producers = CreditPeopleBuilder();
  final performers = CreditPeopleBuilder();
  String? label;
  String? date;
  void split(Object? value, CreditPeopleBuilder into, String role) {
    final values = value is List ? value : [value];
    for (final v in values.take(creditsMaxPeople)) {
      if (v is! String) continue;
      for (final name in v.split(_separators)) {
        into.add(name, role);
      }
    }
  }

  if (tag is Mp3Metadata) {
    split(tag.composer, writers, CreditRole.composer);
    split(tag.textWriter, writers, CreditRole.lyricist);
    label = creditsText(tag.publisher);
    if (tag.year != null) date = creditsDate('${tag.year}');
  } else if (tag is VorbisMetadata) {
    split(tag.composer, writers, CreditRole.composer);
    split(tag.producer, producers, CreditRole.producer);
    for (final p in tag.performer.take(creditsMaxPeople)) {
      performers.add(p);
    }
    if (tag.organization.isNotEmpty)
      label = creditsText(tag.organization.first);
    if (tag.date.isNotEmpty) date = creditsDate('${tag.date.first.year}');
  } else if (tag is ApeMetadata) {
    split(tag.composer, writers, CreditRole.composer);
    for (final p in tag.performer.take(creditsMaxPeople)) {
      performers.add(p);
    }
    if (tag.date != null) date = creditsDate('${tag.date!.year}');
  }
  return SongCredits(
    writers: writers.build(),
    producers: producers.build(),
    performers: performers.build(),
    label: label,
    releaseDate: date,
    source: 'tags',
  );
}
