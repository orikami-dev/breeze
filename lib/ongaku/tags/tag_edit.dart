/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:typed_data';

/// Breeze 2.5 « Modifier les infos »: the fields the editor writes.
enum TagField { title, artist, album, albumArtist, year, track, genre }

/// What to change in one file. A null field is left as it is; an empty
/// one is removed from the file. [cover]: a new front cover (JPEG), null to
/// keep the file's own.
class TagEdit {
  const TagEdit({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.year,
    this.track,
    this.genre,
    this.cover,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? year;
  final String? track;
  final String? genre;
  final Uint8List? cover;

  /// Longest text kept in a field (a tag is no place for a novel).
  static const maxLength = 250;

  /// Largest cover written into a file.
  static const maxCoverBytes = 600 * 1024;

  String? operator [](TagField field) => switch (field) {
    TagField.title => title,
    TagField.artist => artist,
    TagField.album => album,
    TagField.albumArtist => albumArtist,
    TagField.year => year,
    TagField.track => track,
    TagField.genre => genre,
  };

  bool get isEmpty =>
      cover == null && TagField.values.every((f) => this[f] == null);

  TagEdit copyWith({
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    String? year,
    String? track,
    String? genre,
    Uint8List? cover,
  }) => TagEdit(
    title: title ?? this.title,
    artist: artist ?? this.artist,
    album: album ?? this.album,
    albumArtist: albumArtist ?? this.albumArtist,
    year: year ?? this.year,
    track: track ?? this.track,
    genre: genre ?? this.genre,
    cover: cover ?? this.cover,
  );

  /// The same edit with every text trimmed, cleaned of control characters
  /// and capped; a year or a track number that is not one becomes null
  /// (left alone) rather than garbage in the file.
  TagEdit normalized() {
    String? text(String? value) {
      if (value == null) return null;
      var v = value.replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ').trim();
      v = v.replaceAll(RegExp(r'\s{2,}'), ' ');
      if (v.length > maxLength) v = v.substring(0, maxLength).trim();
      return v;
    }

    return TagEdit(
      title: text(title),
      artist: text(artist),
      album: text(album),
      albumArtist: text(albumArtist),
      year: normalizeYear(year),
      track: normalizeTrack(track),
      genre: text(genre),
      cover: cover != null && cover!.length <= maxCoverBytes && isJpeg(cover!)
          ? cover
          : null,
    );
  }

  /// "2014" (or "" to remove); anything else is null.
  static String? normalizeYear(String? value) {
    if (value == null) return null;
    final v = value.trim();
    if (v.isEmpty) return '';
    final match = RegExp(r'^(\d{4})(?:[-/.].*)?$').firstMatch(v);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    return year >= 1000 && year <= 2999 ? '$year' : null;
  }

  /// "7" or "7/12" (or "" to remove); anything else is null.
  static String? normalizeTrack(String? value) {
    if (value == null) return null;
    final v = value.trim();
    if (v.isEmpty) return '';
    final match = RegExp(r'^0*(\d{1,4})(?:\s*/\s*0*(\d{1,4}))?$').firstMatch(v);
    if (match == null) return null;
    final number = int.parse(match.group(1)!);
    if (number < 1 || number > 9999) return null;
    final total = match.group(2) == null ? null : int.parse(match.group(2)!);
    if (total == null || total < number) return '$number';
    return '$number/$total';
  }

  static bool isJpeg(Uint8List bytes) =>
      bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
}

/// The tags read back from a file, to compare with what was asked.
class TagSnapshot {
  const TagSnapshot({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.year,
    this.track,
    this.genre,
    this.coverBytes,
    this.duration,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? year;
  final String? track;
  final String? genre;
  final int? coverBytes;
  final Duration? duration;

  String? operator [](TagField field) => switch (field) {
    TagField.title => title,
    TagField.artist => artist,
    TagField.album => album,
    TagField.albumArtist => albumArtist,
    TagField.year => year,
    TagField.track => track,
    TagField.genre => genre,
  };
}
