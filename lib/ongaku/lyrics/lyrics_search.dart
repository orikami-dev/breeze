/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: finding a song from a few words of its lyrics.
///
/// What is free and allowed (checked on 2026-12-10):
/// - LRCLIB cannot search inside lyrics: `/api/search` matches the title,
///   artist and album only (https://lrclib.net/docs), and answers `[]` to
///   a lyric phrase. It can however return the lyrics of a known song.
/// - YouTube Music's own search does match a phrase against the words of
///   songs, and the app already searches there.
///
/// So: YouTube Music's « Songs » results for the phrase are the candidates
/// (in its own order), and LRCLIB confirms them one by one: a candidate
/// whose lyrics hold the phrase comes first, with the line found. The
/// others stay below as « maybe »: LRCLIB does not know every song.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/search/search_text.dart';
import 'package:musify/services/artist_service.dart' show ytMusicClient;
import 'package:musify/services/common_services.dart' show fetchSongsList;
import 'package:musify/utilities/formatter.dart' show returnSongLayout;

/// Whether [query] reads like a phrase of lyrics rather than a title or a
/// name: three words or more.
bool looksLikeLyrics(String query) => lyricWords(query).length >= 3;

/// The words of [text] for matching: lower case, no accents, no
/// punctuation.
List<String> lyricWords(String text) =>
    foldForSearch(text)
        .replaceAll(RegExp('[«»"“”…¿¡*#<>|{}=~^`]'), ' ')
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toList();

/// The line of [lyrics] (plain text, or LRC) where the words of [query]
/// are sung, or null when they are not there. The words must follow each
/// other, across a line break at most; one word may differ when the phrase
/// has five or more (a misheard word).
String? findLyricLine(String lyrics, String query) {
  final wanted = lyricWords(query);
  if (wanted.length < 2) return null;
  final lines = <String>[];
  final words = <String>[];
  final lineOf = <int>[];
  for (final raw in const LineSplitter().convert(lyrics)) {
    final line = raw.replaceAll(_lrcTags, '').trim();
    if (line.isEmpty) continue;
    final folded = lyricWords(line);
    if (folded.isEmpty) continue;
    for (final word in folded) {
      words.add(word);
      lineOf.add(lines.length);
    }
    lines.add(line);
  }
  final slack = wanted.length >= 5 ? 1 : 0;
  for (var start = 0; start + wanted.length <= words.length; start++) {
    // Within two lines.
    if (lineOf[start + wanted.length - 1] - lineOf[start] > 1) continue;
    var misses = 0;
    for (var i = 0; i < wanted.length && misses <= slack; i++) {
      if (words[start + i] != wanted[i]) misses++;
    }
    if (misses <= slack) return lines[lineOf[start]];
  }
  return null;
}

final _lrcTags = RegExp(r'\[[^\]]*\]|<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');

/// A song found from its lyrics.
class LyricsSearchHit {
  const LyricsSearchHit(this.song, {this.line});

  /// Musify's song map: plays like any song.
  final Map song;

  /// The line where the words were found; null while the song is only a
  /// candidate (its lyrics are unknown or do not hold the words).
  final String? line;

  bool get confirmed => line != null;
}

/// Looks songs up from a phrase of their lyrics.
class LyricsSearch {
  LyricsSearch({
    this.client,
    Future<List<Map>> Function(String query)? candidates,
    this.timeout = const Duration(seconds: 6),
    this.pause = const Duration(milliseconds: 250),
    this.maxChecked = 6,
  }) : _candidates = candidates ?? _youtubeMusicSongs;

  /// The app's one instance.
  static final shared = LyricsSearch();

  /// For LRCLIB; tests give a mock one.
  final http.Client? client;
  final Future<List<Map>> Function(String query) _candidates;
  final Duration timeout;

  /// Between two LRCLIB requests, sent one after the other (its rules).
  final Duration pause;

  /// How many candidates are checked against LRCLIB, the first ones.
  final int maxChecked;

  /// An answer larger than this is not read.
  static const maxBytes = 600 * 1024;
  static const maxCandidates = 20;

  final _cache = <String, List<LyricsSearchHit>>{};

  /// The songs for [query]: first the candidates as they come, then the
  /// same list again each time one is confirmed (confirmed ones first).
  /// Never throws: an empty list when nothing is found or reachable.
  Stream<List<LyricsSearchHit>> search(String query) async* {
    final words = lyricWords(query);
    if (words.length < 2) {
      yield const [];
      return;
    }
    final key = words.join(' ');
    final cached = _cache[key];
    if (cached != null) {
      yield cached;
      return;
    }

    List<Map> songs;
    try {
      songs = (await _candidates(query).timeout(timeout * 2))
          .where(_isSong)
          .take(maxCandidates)
          .toList();
    } catch (e) {
      logger.log('Breeze lyrics search: no candidates', error: e);
      songs = const [];
    }
    if (songs.isEmpty) {
      yield const [];
      return;
    }
    final lines = <int, String>{};
    List<LyricsSearchHit> ordered() => [
      for (var i = 0; i < songs.length; i++)
        if (lines.containsKey(i)) LyricsSearchHit(songs[i], line: lines[i]),
      for (var i = 0; i < songs.length; i++)
        if (!lines.containsKey(i)) LyricsSearchHit(songs[i]),
    ];
    yield ordered();

    var complete = true;
    for (var i = 0; i < songs.length && i < maxChecked; i++) {
      if (i > 0 && pause > Duration.zero) await Future<void>.delayed(pause);
      final _LyricsAnswer answer;
      try {
        answer = await _lyricsOf(songs[i]);
      } catch (e) {
        // LRCLIB cannot be reached, or asks to slow down: stop asking.
        logger.log('Breeze lyrics search: check stopped', error: e);
        complete = false;
        break;
      }
      final text = answer.lyrics;
      if (text == null) continue;
      final line = findLyricLine(text, query);
      if (line != null) {
        lines[i] = line.length > 160 ? '${line.substring(0, 160)}…' : line;
        yield ordered();
      }
    }
    // Kept only when every check got its answer.
    if (complete) {
      if (_cache.length >= 12) _cache.remove(_cache.keys.first);
      _cache[key] = ordered();
    }
  }

  static bool _isSong(Map song) {
    final id = song['ytid'];
    final title = song['title'];
    return id is String &&
        id.isNotEmpty &&
        title is String &&
        title.trim().isNotEmpty;
  }

  /// The lyrics LRCLIB has for [song], as text. Throws when LRCLIB is out
  /// of reach or busy (429, 5xx); a song it does not know gives null.
  Future<_LyricsAnswer> _lyricsOf(Map song) async {
    final artist = _cleanArtist('${song['artist'] ?? ''}');
    final title = _cleanTitle('${song['title'] ?? ''}', artist);
    if (title.isEmpty || artist.isEmpty) return const _LyricsAnswer(null);
    final seconds = song['duration'];
    final uri = Uri.https('lrclib.net', '/api/get', {
      'track_name': title,
      'artist_name': artist,
      if (seconds is int && seconds >= 1 && seconds <= 3600)
        'duration': '$seconds',
    });
    const headers = {
      'User-Agent':
          '$appName/$ongakuVersion (https://github.com/$releaseRepoOwner/$releaseRepoName)',
    };
    final client = this.client;
    final response =
        await (client == null
                ? http.get(uri, headers: headers)
                : client.get(uri, headers: headers))
            .timeout(timeout);
    final status = response.statusCode;
    if (status == 404 || status == 400) return const _LyricsAnswer(null);
    if (status != 200) throw http.ClientException('LRCLIB $status', uri);
    if (response.bodyBytes.length > maxBytes) return const _LyricsAnswer(null);
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      return const _LyricsAnswer(null);
    }
    if (decoded is! Map) return const _LyricsAnswer(null);
    final plain = decoded['plainLyrics'];
    if (plain is String && plain.trim().isNotEmpty) return _LyricsAnswer(plain);
    final synced = decoded['syncedLyrics'];
    if (synced is String && synced.trim().isNotEmpty) {
      return _LyricsAnswer(synced);
    }
    return const _LyricsAnswer(null);
  }
}

class _LyricsAnswer {
  const _LyricsAnswer(this.lyrics);

  final String? lyrics;
}

/// YouTube Music's « Songs » for the phrase; YouTube's search when it has
/// none (or cannot be asked).
Future<List<Map>> _youtubeMusicSongs(String query) async {
  try {
    final videos = await ytMusicClient.music.searchSongs(query);
    if (videos.isNotEmpty) {
      return [
        for (var i = 0; i < videos.length; i++) returnSongLayout(i, videos[i]),
      ];
    }
  } catch (e) {
    logger.log('Breeze lyrics search: YouTube Music songs failed', error: e);
  }
  return (await fetchSongsList(query)).whereType<Map>().take(8).toList();
}

final _titleNoise = RegExp(
  r'\s*[\(\[【][^\)\]】]*[\)\]】]|\s*(ft\.|feat\.).*$',
  caseSensitive: false,
);

String _cleanTitle(String title, String artist) {
  var cleaned = title.replaceAll(_titleNoise, '').trim();
  // YouTube titles are often "Artist - Title".
  final dash = cleaned.indexOf(' - ');
  if (dash > 0 && artist.isNotEmpty) {
    final left = cleaned.substring(0, dash).toLowerCase();
    if (left.contains(artist.toLowerCase().split(' ').first)) {
      cleaned = cleaned.substring(dash + 3).trim();
    }
  }
  return cleaned;
}

String _cleanArtist(String artist) => artist
    .replaceAll(RegExp(r'\s*-\s*Topic$'), '')
    .replaceAll(RegExp(r'VEVO$'), '')
    .split(RegExp(r',|&| feat\.| ft\.| x ', caseSensitive: false))
    .first
    .trim();
