/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/tags/tag_edit.dart';

/// Breeze 2.5: the rules of « Modifier les infos » on several songs.

/// Fields shared by a batch (a title or a track number is never shared).
const tagBatchFields = [
  TagField.artist,
  TagField.album,
  TagField.albumArtist,
  TagField.year,
  TagField.genre,
];

/// The value every song has for [field], « » when none has one, null when
/// they differ (« Plusieurs valeurs »).
String? tagSharedValue(List<TagSnapshot> songs, TagField field) {
  if (songs.isEmpty) return '';
  final first = songs.first[field] ?? '';
  for (final song in songs.skip(1)) {
    if ((song[field] ?? '') != first) return null;
  }
  return first;
}

/// The edit of a batch: only the fields the user changed ([touched]),
/// the same for every song.
TagEdit tagBatchEdit(Map<TagField, String> touched) {
  String? v(TagField f) => touched[f];
  return TagEdit(
    artist: v(TagField.artist),
    album: v(TagField.album),
    albumArtist: v(TagField.albumArtist),
    year: v(TagField.year),
    genre: v(TagField.genre),
  );
}

/// « Numéroter les pistes »: 1/n, 2/n... in the list's order.
List<String> tagTrackNumbers(int count) => [
  for (var i = 1; i <= count; i++) '$i/$count',
];

/// The patterns of « Titre depuis le nom du fichier ».
enum FilenamePattern {
  /// « Artiste - Titre »
  artistTitle,

  /// « NN Titre »
  numberTitle,

  /// « NN - Artiste - Titre »
  numberArtistTitle,
}

/// What a file name gives with a pattern.
class FilenameTags {
  const FilenameTags({required this.title, this.artist, this.track});

  final String title;
  final String? artist;
  final String? track;

  TagEdit toEdit() => TagEdit(title: title, artist: artist, track: track);
}

final _separator = RegExp(r'\s+[-–—]\s+');

/// The name of [path] without folder nor extension, its underscores as
/// spaces when it has no space at all.
String tagBaseName(String path) {
  var name = path.split('/').last.split(r'\').last;
  final dot = name.lastIndexOf('.');
  if (dot > 0) name = name.substring(0, dot);
  if (!name.contains(' ')) name = name.replaceAll('_', ' ');
  return name.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// [path]'s name read with [pattern]; null when it does not fit.
FilenameTags? tagsFromFilename(String path, FilenamePattern pattern) {
  final name = tagBaseName(path);
  if (name.isEmpty) return null;
  String? clean(String? v) {
    final s = v?.trim();
    return s == null || s.isEmpty ? null : s;
  }

  String? number(String v) {
    final n = int.tryParse(v);
    return n == null || n < 1 ? null : '$n';
  }

  switch (pattern) {
    case FilenamePattern.artistTitle:
      final match = _separator.firstMatch(name);
      if (match == null) return null;
      final artist = clean(name.substring(0, match.start));
      final title = clean(name.substring(match.end));
      if (artist == null || title == null) return null;
      return FilenameTags(title: title, artist: artist);
    case FilenamePattern.numberTitle:
      final match = RegExp(r'^(\d{1,3})(?:\s*[-–—.)]\s*|\s+)(.+)$')
          .firstMatch(name);
      if (match == null) return null;
      final track = number(match.group(1)!);
      final title = clean(match.group(2));
      if (track == null || title == null) return null;
      return FilenameTags(title: title, track: track);
    case FilenamePattern.numberArtistTitle:
      final match = RegExp(r'^(\d{1,3})(?:\s*[-–—.)]\s*|\s+)(.+)$')
          .firstMatch(name);
      if (match == null) return null;
      final track = number(match.group(1)!);
      final rest = match.group(2)!;
      final sep = _separator.firstMatch(rest);
      if (track == null || sep == null) return null;
      final artist = clean(rest.substring(0, sep.start));
      final title = clean(rest.substring(sep.end));
      if (artist == null || title == null) return null;
      return FilenameTags(title: title, artist: artist, track: track);
  }
}
