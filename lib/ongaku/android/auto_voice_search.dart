/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// "Play X on Ondéa": understands what the voice assistant asked for, from
/// its query and the structured extras it sends with it (focus, artist,
/// album, playlist, title). Pure Dart, no plugin, so it can be tested.
library;

import 'package:musify/models/radio_model.dart';

/// What the assistant says the request is about
/// (`MediaStore.EXTRA_MEDIA_FOCUS`).
enum VoiceFocus { any, artist, album, playlist, song, genre }

/// The request, normalised: lower case, no accents or punctuation, without
/// the app's name ("... sur Ondéa").
class VoiceQuery {
  const VoiceQuery({
    required this.text,
    this.focus = VoiceFocus.any,
    this.artist,
    this.album,
    this.title,
    this.playlist,
  });

  /// Reads `playFromSearch(query, extras)`.
  factory VoiceQuery.parse(String query, [Map<String, dynamic>? extras]) {
    String? extra(String key) {
      final value = extras?[key]?.toString();
      if (value == null) return null;
      final cleaned = normalizeVoice(value);
      return cleaned.isEmpty ? null : cleaned;
    }

    return VoiceQuery(
      text: stripAppName(normalizeVoice(query)),
      focus: _focus(extras?[_focusKey]?.toString()),
      artist: extra(_artistKey),
      album: extra(_albumKey),
      title: extra(_titleKey),
      playlist: extra(_playlistKey),
    );
  }

  final String text;
  final VoiceFocus focus;
  final String? artist;
  final String? album;
  final String? title;
  final String? playlist;

  bool get isEmpty =>
      text.isEmpty &&
      artist == null &&
      album == null &&
      title == null &&
      playlist == null;

  static const _focusKey = 'android.intent.extra.focus';
  static const _artistKey = 'android.intent.extra.artist';
  static const _albumKey = 'android.intent.extra.album';
  static const _titleKey = 'android.intent.extra.title';
  static const _playlistKey = 'android.intent.extra.playlist';

  static VoiceFocus _focus(String? mime) => switch (mime) {
    'vnd.android.cursor.item/artist' => VoiceFocus.artist,
    'vnd.android.cursor.item/album' => VoiceFocus.album,
    'vnd.android.cursor.item/playlist' ||
    'android.intent.extra.playlist' => VoiceFocus.playlist,
    'vnd.android.cursor.item/audio' => VoiceFocus.song,
    'vnd.android.cursor.item/genre' => VoiceFocus.genre,
    _ => VoiceFocus.any,
  };
}

/// What to play for a request.
sealed class VoicePlan {
  const VoicePlan();
}

/// "Mes titres aimés", "my liked songs", "mes favoris"...
class VoiceLikedSongs extends VoicePlan {
  const VoiceLikedSongs();
}

/// One of the user's playlists (or a liked album, which is a playlist).
class VoicePlaylist extends VoicePlan {
  const VoicePlaylist(this.playlist);
  final Map playlist;
}

/// Songs found in the library: an artist's songs, a local album.
class VoiceSongs extends VoicePlan {
  const VoiceSongs(this.songs, {this.shuffle = false});
  final List<Map> songs;
  final bool shuffle;
}

/// A radio station: "joue la radio FIP".
class VoiceRadio extends VoicePlan {
  const VoiceRadio(this.station);
  final RadioStation station;
}

/// Nothing in the library: search songs (library first, then online).
class VoiceSearch extends VoicePlan {
  const VoiceSearch(this.query);
  final String query;
}

/// Lower case, accents and punctuation removed, single spaces.
String normalizeVoice(String input) {
  final buffer = StringBuffer();
  for (final rune in input.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final plain = _accents[char] ?? char;
    if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(plain)) {
      buffer.write(plain);
    } else {
      buffer.write(' ');
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

const _accents = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'æ': 'ae',
  'ç': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ñ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'œ': 'oe',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ß': 'ss',
  '’': ' ',
  "'": ' ',
};

/// The app's names, old and new, as the assistant may leave them in.
const _appNames = ['lumora', 'ondea', 'ongaku'];
const _appLinks = ['sur', 'on', 'dans', 'avec', 'with', 'in', 'from', 'via'];

/// "daft punk sur ondea" -> "daft punk".
String stripAppName(String normalized) {
  var words = normalized.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isNotEmpty && _appNames.contains(words.last)) {
    words = words.sublist(0, words.length - 1);
    if (words.isNotEmpty && _appLinks.contains(words.last)) {
      words = words.sublist(0, words.length - 1);
    }
  }
  if (words.isNotEmpty && _appNames.contains(words.first)) {
    words = words.sublist(1);
  }
  return words.join(' ');
}

const _likedPhrases = [
  'mes titres aimes',
  'titres aimes',
  'mes titres preferes',
  'mes chansons preferees',
  'mes chansons aimees',
  'chansons aimees',
  'mes favoris',
  'favoris',
  'mes coups de coeur',
  'coups de coeur',
  'ma musique',
  'my liked songs',
  'liked songs',
  'my likes',
  'my favorites',
  'my favourites',
  'favorites',
  'favourites',
  'my music',
  'my songs',
];

/// True for "mes titres aimés" and its variants.
bool isLikedSongsRequest(String normalized) {
  final text = normalized
      .replaceFirst(RegExp(r'^(joue|jouer|lance|ecoute|play|start)\s+'), '')
      .replaceFirst(RegExp('^(la |le |les |l )'), '');
  return _likedPhrases.contains(text);
}

final _playlistWords = RegExp(
  r'^(?:(?:ma|la|une|my|the)\s+)?playlist\s+(.+)$|^(.+)\s+playlist$',
);
final _albumWords = RegExp(
  r'^(?:(?:l|un|the|an)\s+)?album\s+(.+)$|^(.+)\s+album$',
);
final _radioWords = RegExp(
  r'^(?:(?:la|une|the)\s+)?(?:radio|station)\s+(.+)$|^(.+)\s+radio$',
);
final _artistWords = RegExp(
  r'^(?:(?:des\s+)?(?:chansons|titres|musiques?|morceaux)\s+(?:de|d)\s+|'
  r'(?:l\s+)?artiste\s+|songs\s+by\s+|music\s+by\s+|the\s+artist\s+)(.+)$',
);

String? _strip(RegExp pattern, String text) {
  final match = pattern.firstMatch(text);
  if (match == null) return null;
  for (var i = 1; i <= match.groupCount; i++) {
    final group = match.group(i);
    if (group != null && group.trim().isNotEmpty) return group.trim();
  }
  return null;
}

/// How well [candidate] answers [wanted] (both normalised): 3 same text,
/// 2 one starts the other, 1 one contains the other, 0 no match.
int voiceMatchScore(String candidate, String wanted) {
  if (candidate.isEmpty || wanted.isEmpty) return 0;
  if (candidate == wanted) return 3;
  if (wanted.length >= 3 &&
      (candidate.startsWith('$wanted ') || wanted.startsWith('$candidate '))) {
    return 2;
  }
  if (wanted.length >= 4 &&
      (' $candidate '.contains(' $wanted ') ||
          (candidate.length >= 4 && ' $wanted '.contains(' $candidate ')))) {
    return 1;
  }
  return 0;
}

T? _best<T>(Iterable<T> items, String wanted, String Function(T) nameOf) {
  T? best;
  var bestScore = 0;
  for (final item in items) {
    final score = voiceMatchScore(normalizeVoice(nameOf(item)), wanted);
    if (score > bestScore) {
      best = item;
      bestScore = score;
      if (score == 3) break;
    }
  }
  return best;
}

List<Map> _artistSongs(List<Map> songs, String artist) {
  final exact = <Map>[];
  final partial = <Map>[];
  for (final song in songs) {
    final score = voiceMatchScore(
      normalizeVoice(song['artist']?.toString() ?? ''),
      artist,
    );
    if (score == 3) {
      exact.add(song);
    } else if (score > 0) {
      partial.add(song);
    }
  }
  return exact.isNotEmpty ? exact : partial;
}

List<Map> _albumSongs(List<Map> songs, String album) {
  final found =
      songs
          .where(
            (song) =>
                voiceMatchScore(
                  normalizeVoice(song['album']?.toString() ?? ''),
                  album,
                ) >=
                2,
          )
          .toList()
        ..sort(
          (a, b) => (a['audioPath']?.toString() ?? '').compareTo(
            b['audioPath']?.toString() ?? '',
          ),
        );
  return found;
}

/// Picks what to play. [playlists]: the user's playlists and liked
/// playlists (albums have `isAlbum: true`); [library]: every song of the
/// library (liked, downloaded, playlists, local files); [radios]: the
/// stations of the car's Radios tab. Returns null for an empty request
/// (resume).
VoicePlan? resolveVoicePlan(
  VoiceQuery query, {
  required List<Map> playlists,
  required List<Map> library,
  List<RadioStation> radios = const [],
}) {
  if (query.isEmpty) return null;
  final text = query.text;

  if (isLikedSongsRequest(text) ||
      (query.playlist != null && isLikedSongsRequest(query.playlist!))) {
    return const VoiceLikedSongs();
  }

  String titleOf(Map playlist) => playlist['title']?.toString() ?? '';
  final albums = playlists.where((p) => p['isAlbum'] == true).toList();
  final plain = playlists.where((p) => p['isAlbum'] != true).toList();

  VoicePlan? playlistPlan(String wanted) {
    final playlist =
        _best(plain, wanted, titleOf) ?? _best(albums, wanted, titleOf);
    return playlist == null ? null : VoicePlaylist(playlist);
  }

  VoicePlan? albumPlan(String wanted) {
    final liked = _best(albums, wanted, titleOf);
    if (liked != null) return VoicePlaylist(liked);
    final songs = _albumSongs(library, wanted);
    return songs.isEmpty ? null : VoiceSongs(songs);
  }

  VoicePlan? artistPlan(String wanted) {
    final songs = _artistSongs(library, wanted);
    return songs.isEmpty ? null : VoiceSongs(songs, shuffle: true);
  }

  // Structured extras first: they are the assistant's own understanding.
  switch (query.focus) {
    case VoiceFocus.playlist:
      final wanted = query.playlist ?? _strip(_playlistWords, text) ?? text;
      return playlistPlan(wanted) ?? VoiceSearch(wanted);
    case VoiceFocus.album:
      final wanted = query.album ?? _strip(_albumWords, text) ?? text;
      return albumPlan(wanted) ??
          VoiceSearch(
            [wanted, if (query.artist != null) query.artist!].join(' '),
          );
    case VoiceFocus.artist:
      final wanted = query.artist ?? _strip(_artistWords, text) ?? text;
      return artistPlan(wanted) ?? VoiceSearch(wanted);
    case VoiceFocus.song:
      final title = query.title;
      if (title != null) {
        return VoiceSearch(
          [title, if (query.artist != null) query.artist!].join(' '),
        );
      }
    case VoiceFocus.genre:
    case VoiceFocus.any:
      break;
  }

  // Words in the request: "la playlist chill", "l'album random access
  // memories", "la radio fip".
  final radioWanted = _strip(_radioWords, text);
  if (radioWanted != null) {
    final station = _best(radios, radioWanted, (r) => r.name);
    if (station != null) return VoiceRadio(station);
  }
  final playlistWanted = _strip(_playlistWords, text);
  if (playlistWanted != null) {
    return playlistPlan(playlistWanted) ?? VoiceSearch(playlistWanted);
  }
  final albumWanted = _strip(_albumWords, text);
  if (albumWanted != null) {
    return albumPlan(albumWanted) ?? VoiceSearch(albumWanted);
  }
  final artistWanted = _strip(_artistWords, text);
  if (artistWanted != null) {
    return artistPlan(artistWanted) ?? VoiceSearch(artistWanted);
  }

  if (text.isEmpty) {
    final wanted = [query.title, query.artist].whereType<String>().join(' ');
    return wanted.isEmpty ? null : VoiceSearch(wanted);
  }

  // Plain name: a playlist, an album, then an artist, only when the request
  // is the name or its start ("chill" for "Chill Vibes"); a song title that
  // merely starts with a playlist name ("summer of 69") stays a song.
  bool close(Map playlist) {
    final name = normalizeVoice(titleOf(playlist));
    return name == text || (text.length >= 3 && name.startsWith('$text '));
  }

  final station = radios
      .where((r) => normalizeVoice(r.name) == text)
      .firstOrNull;
  if (station != null) return VoiceRadio(station);
  final playlist = plain.where(close).firstOrNull;
  if (playlist != null) return VoicePlaylist(playlist);
  final album = albums.where(close).firstOrNull;
  if (album != null) return VoicePlaylist(album);
  final artistSongs = library
      .where((song) => normalizeVoice(song['artist']?.toString() ?? '') == text)
      .toList();
  if (artistSongs.isNotEmpty) return VoiceSongs(artistSongs, shuffle: true);

  return VoiceSearch(text);
}
