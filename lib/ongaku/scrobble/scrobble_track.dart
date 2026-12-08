/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';

/// Breeze 2.1: one listen to send to ListenBrainz or Last.fm.
///
/// Built from Musify's song map by [scrobbleTrackFromSong], which also
/// decides what is never scrobbled (podcasts, radios, short clips).
class ScrobbleTrack {
  const ScrobbleTrack({
    required this.artist,
    required this.title,
    required this.startedAt,
    this.album,
    this.duration,
    this.videoId,
  });

  final String artist;
  final String title;
  final String? album;

  /// Length in seconds, when known.
  final int? duration;

  /// When the song started playing, in Unix seconds (UTC).
  final int startedAt;

  /// The YouTube video id, for ListenBrainz's `origin_url`.
  final String? videoId;

  Map<String, Object> toMap() => {
    'a': artist,
    't': title,
    'ts': startedAt,
    if (album != null) 'al': album!,
    if (duration != null) 'd': duration!,
    if (videoId != null) 'v': videoId!,
  };

  /// A stored track, checked field by field; null when it is not one.
  static ScrobbleTrack? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final artist = _cleanField(raw['a']);
    final title = _cleanField(raw['t']);
    final ts = raw['ts'];
    if (artist == null || title == null || ts is! int || ts < minTimestamp) {
      return null;
    }
    final duration = raw['d'];
    final videoId = raw['v'];
    return ScrobbleTrack(
      artist: artist,
      title: title,
      startedAt: ts,
      album: _cleanField(raw['al']),
      duration: duration is int && duration > 0 && duration <= maxDuration
          ? duration
          : null,
      videoId: videoId is String && _videoId.hasMatch(videoId) ? videoId : null,
    );
  }

  /// ListenBrainz refuses listens older than this (2002-10-01).
  static const minTimestamp = 1033430400;

  /// 24 days, ListenBrainz's limit.
  static const maxDuration = 2073600;

  @override
  String toString() => 'ScrobbleTrack($artist – $title)';
}

/// Characters kept of an artist, title or album.
const scrobbleMaxField = 300;

/// A track must be longer than this to be scrobbled (Last.fm and
/// ListenBrainz rule).
const scrobbleMinTrackLength = Duration(seconds: 30);

final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _control = RegExp(
  '[\\u0000-\\u001F\\u007F\\u200E\\u200F\\u202A-\\u202E]',
);
final _spaces = RegExp(r'\s+');

String? _cleanField(Object? value) {
  if (value is! String) return null;
  var text = value.replaceAll(_control, ' ').replaceAll(_spaces, ' ').trim();
  if (text.isEmpty || text == 'null') return null;
  if (text.length > scrobbleMaxField) {
    text = text.substring(0, scrobbleMaxField).trim();
  }
  return text;
}

/// Albums that are not albums.
const _notAlbums = {'live stream', 'null', 'unknown', 'unknown album'};

/// The listen of [song] (Musify's song map) started at [startedAt], or null
/// when it must not be scrobbled: a podcast episode, a radio, a track of
/// 30 seconds or less (or of unknown length), no title or no artist.
ScrobbleTrack? scrobbleTrackFromSong(
  Map song, {
  required DateTime startedAt,
  Duration? duration,
}) {
  final id = song['ytid']?.toString() ?? '';
  if (id.isEmpty) return null;
  if (ondeaSourceOf(id) == 'podcast' || song['source'] == 'podcast') {
    return null;
  }
  if (song['isLive'] == true) return null;
  final length = duration ?? _durationOf(song['duration']);
  if (length == null || length <= scrobbleMinTrackLength) return null;

  final cleaned = cleanScrobbleMetadata(
    title: song['title']?.toString() ?? '',
    artist: song['artist']?.toString() ?? '',
    // Phone files and other sources carry real tags: only YouTube titles
    // are cleaned.
    youtube: _videoId.hasMatch(id),
  );
  if (cleaned == null) return null;
  final album = _cleanField(song['album']);
  final seconds = length.inSeconds;
  final ts = startedAt.toUtc().millisecondsSinceEpoch ~/ 1000;
  if (ts < ScrobbleTrack.minTimestamp) return null;
  return ScrobbleTrack(
    artist: cleaned.artist,
    title: cleaned.title,
    startedAt: ts,
    album: album == null || _notAlbums.contains(album.toLowerCase())
        ? null
        : album,
    duration: seconds <= ScrobbleTrack.maxDuration ? seconds : null,
    videoId: _videoId.hasMatch(id) ? id : null,
  );
}

Duration? _durationOf(Object? value) {
  if (value is Duration) return value;
  if (value is num && value > 0) return Duration(seconds: value.toInt());
  if (value is String) {
    final seconds = int.tryParse(value);
    if (seconds != null && seconds > 0) return Duration(seconds: seconds);
  }
  return null;
}

/// Artist and title as sent.
typedef ScrobbleNames = ({String artist, String title});

final _dash = RegExp(r'\s+[-–—]\s+');

/// Cleans a song's title and artist for scrobbling, conservatively.
///
/// [youtube]: noise such as "(Official Video)", "(Lyrics)", "(Audio)",
/// "(HD)", "4K", "| Clip officiel" goes (`cleanTrackTitle`), " - Topic" and
/// "VEVO" leave the artist, guests go back in the title as "(feat. X)", and
/// an "Artist - Title" title with no artist is split. Real information
/// ("(Live)", "(Remix)", "(Remastered 2011)") stays. Other songs (phone
/// files, servers) keep their tags, only trimmed. Null without an artist or
/// a title.
ScrobbleNames? cleanScrobbleMetadata({
  required String title,
  required String artist,
  bool youtube = true,
}) {
  var rawTitle = _cleanField(title);
  var rawArtist = _cleanField(artist);
  if (rawTitle == null) return null;
  if (!youtube) {
    return rawArtist == null ? null : (artist: rawArtist, title: rawTitle);
  }
  if (rawArtist == null) {
    final parts = rawTitle.split(_dash);
    if (parts.length != 2) return null;
    rawArtist = _cleanField(parts[0]);
    rawTitle = _cleanField(parts[1]);
    if (rawArtist == null || rawTitle == null) return null;
  }
  final track = cleanTrackTitle(rawTitle, artist: rawArtist);
  final mainArtist = _cleanField(track.artist) ?? _cleanField(rawArtist);
  var name = _cleanField(track.title) ?? rawTitle;
  if (track.featured.isNotEmpty) {
    name = '$name (feat. ${joinArtistNames(track.featured)})';
  }
  final cleanName = _cleanField(name);
  if (mainArtist == null || cleanName == null) return null;
  return (artist: mainArtist, title: cleanName);
}
