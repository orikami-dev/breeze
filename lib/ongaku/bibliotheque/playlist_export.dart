/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';

import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/sources/source_ids.dart';

/// Breeze 2.2: a playlist written as M3U or CSV, for other players and
/// spreadsheets. Pure functions (tests).
///
/// Where a song is: its YouTube Music link, its path for a phone file.
/// Songs of a server or another source (`src:` ids) give only their title
/// and artist: their address may hold a server address or a token.

enum OndeaExportFormat {
  m3u('m3u', 'audio/x-mpegurl'),
  csv('csv', 'text/csv');

  const OndeaExportFormat(this.extension, this.mimeType);

  final String extension;
  final String mimeType;
}

final _youtubeId = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// Where [song] can be found again: a YouTube Music link, a phone file's
/// path, or null (other sources, unknown ids).
String? ondeaExportLocation(Map song) {
  final id = song['ytid']?.toString() ?? '';
  if (id.isEmpty || isOndeaSourceId(id)) return null;
  if (isLocalSongId(id)) {
    final path = song['audioPath']?.toString() ?? '';
    return path.isEmpty ? null : path;
  }
  if (!_youtubeId.hasMatch(id)) return null;
  return 'https://music.youtube.com/watch?v=$id';
}

/// Length in whole seconds, or null.
int? ondeaExportSeconds(Map song) {
  final value = song['duration'];
  final seconds = switch (value) {
    final num n => n.round(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };
  return seconds == null || seconds <= 0 ? null : seconds;
}

String _field(Map song, String key) => (song[key]?.toString() ?? '').trim();

/// One line: no line breaks inside a name.
String _oneLine(String text) =>
    text.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();

/// The playlist as an M3U file (UTF-8 text).
String ondeaPlaylistM3u(String title, Iterable<Map> songs) {
  final out = StringBuffer('#EXTM3U\n');
  final name = _oneLine(title);
  if (name.isNotEmpty) out.write('#PLAYLIST:$name\n');
  for (final song in songs) {
    final artist = _oneLine(_field(song, 'artist'));
    final songTitle = _oneLine(_field(song, 'title'));
    final label = artist.isEmpty ? songTitle : '$artist - $songTitle';
    out.write('#EXTINF:${ondeaExportSeconds(song) ?? -1},$label\n');
    final location = ondeaExportLocation(song);
    if (location != null) out.write('${_oneLine(location)}\n');
  }
  return out.toString();
}

const _csvHeader = ['Title', 'Artist', 'Album', 'Duration (s)', 'URL'];

/// The playlist as a CSV table: UTF-8 with a BOM (so spreadsheets read the
/// accents), comma separated, CRLF line ends, quoted where needed.
String ondeaPlaylistCsv(Iterable<Map> songs) {
  final out = StringBuffer('﻿')
    ..write(_csvRow(_csvHeader))
    ..write('\r\n');
  for (final song in songs) {
    out
      ..write(
        _csvRow([
          _field(song, 'title'),
          _field(song, 'artist'),
          _field(song, 'album'),
          '${ondeaExportSeconds(song) ?? ''}',
          ondeaExportLocation(song) ?? '',
        ]),
      )
      ..write('\r\n');
  }
  return out.toString();
}

String _csvRow(List<String> fields) => fields.map(ondeaCsvField).join(',');

/// One CSV field: quoted when it holds a comma, a quote or a line break;
/// a leading = + @ (a spreadsheet formula) gets a ' first.
String ondeaCsvField(String value) {
  var v = value;
  if (v.isNotEmpty && _formula(v)) v = "'$v";
  final quote =
      v.contains(',') ||
      v.contains('"') ||
      v.contains('\n') ||
      v.contains('\r') ||
      v.contains(';') ||
      v != v.trim();
  return quote ? '"${v.replaceAll('"', '""')}"' : v;
}

bool _formula(String v) {
  final first = v[0];
  if (first == '=' || first == '+' || first == '@' || first == '\t') {
    return true;
  }
  // "-M-" stays as it is; "-1+2" or "-(...)" would be computed.
  return first == '-' && v.length > 1 && RegExp(r'[\d(=+]').hasMatch(v[1]);
}

/// The bytes of [format] for the playlist.
List<int> ondeaPlaylistBytes(
  OndeaExportFormat format,
  String title,
  Iterable<Map> songs,
) => utf8.encode(switch (format) {
  OndeaExportFormat.m3u => ondeaPlaylistM3u(title, songs),
  OndeaExportFormat.csv => ondeaPlaylistCsv(songs),
});

/// A file name from the playlist's title: no path or reserved signs.
String ondeaExportFileName(String title, OndeaExportFormat format) {
  var base = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  while (base.startsWith('.')) {
    base = base.substring(1).trim();
  }
  if (base.length > 80) base = base.substring(0, 80).trim();
  if (base.isEmpty) base = 'Playlist';
  return '$base.${format.extension}';
}
