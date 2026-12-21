/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1: which search result is the song of an imported playlist.
/// Other services credit songs their own way (« Ye, Kanye West, Hass »,
/// « TITLE (feat. X) », « A / B », « name.mp3 ») and some songs are not in
/// YouTube Music's catalogue at all, only on YouTube as plain videos.
/// Pure functions on text: no network.
library;

import 'package:musify/services/lyrics/lyrics_query.dart' show foldDiacritics;

/// A search result, as far as matching goes.
class MatchCandidate {
  const MatchCandidate({
    required this.title,
    required this.artist,
    this.seconds,
  });

  final String title;

  /// The artists of a song, or the channel of a video.
  final String artist;
  final int? seconds;
}

/// The words of [text], lower case, without accents or punctuation.
Set<String> matchWords(String text) =>
    foldDiacritics(text.toLowerCase())
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toSet();

final _fileEnding = RegExp(
  r'\.(mp3|wav|m4a|flac|ogg|aac|opus)\s*$',
  caseSensitive: false,
);
final _brackets = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');
final _featuring = RegExp(
  r'\s+(feat\.?|ft\.?|featuring)\s+.*$',
  caseSensitive: false,
);
final _dashNote = RegExp(
  r'\s+-\s+[^-]*\b(remaster(ed)?|version|edit|mix|live|mono|stereo|deluxe|'
  r'bonus|single|acoustic|explicit|feat\.?|ft\.?|from)\b[^-]*$',
  caseSensitive: false,
);

/// [title] without what services add around a song's name: a file
/// ending, what is in brackets, « feat. X », « - Remastered 2011 ». The
/// title itself when nothing would be left.
String importTitleCore(String title) {
  var core = title.replaceFirst(_fileEnding, '');
  core = core.replaceAll(_brackets, ' ');
  core = core.replaceFirst(_dashNote, '');
  core = core.replaceFirst(_featuring, '');
  core = core.replaceAll(RegExp(r'\s+'), ' ').trim();
  return matchWords(core).isEmpty ? title.trim() : core;
}

/// The names credited in [artist] (« Ye, Kanye West & Hass » is three).
List<String> importArtistNames(String artist) => [
  for (final name in artist.split(
    RegExp(
      r'\s*[,;&/]\s*|\s+(?:x|feat\.?|ft\.?|featuring|with|and|et)\s+',
      caseSensitive: false,
    ),
  ))
    if (matchWords(name).isNotEmpty) name.trim(),
];

/// What to ask YouTube for a song that YouTube Music does not list, in
/// turn: its bare title with its first artist, then with another name of
/// the artist (« Ye » is also « Kanye West »; results differ a lot), or
/// the title alone when it is long enough to tell.
List<String> importVideoQueries(
  String title,
  String artist, {
  Iterable<String> alsoKnown = const [],
}) {
  final core = importTitleCore(title);
  final names = importArtistNames(artist);
  String key(String name) => matchWords(name).join(' ');
  final first = names.isEmpty ? '' : names.first;
  final other = [
    ...names.skip(1),
    ...alsoKnown,
  ].where((name) => key(name) != key(first)).firstOrNull;
  return {
    [core, first].where((part) => part.isNotEmpty).join(' '),
    if (other != null)
      '$core $other'
    else if (matchWords(core).length >= 5)
      core,
  }.toList();
}

/// The first name credited in [artist], for a search.
String importPrimaryArtist(String artist) {
  final names = importArtistNames(artist);
  return names.isEmpty ? artist.trim() : names.first;
}

/// How well a result's title fits the song's: 3 the same name, 2 nearly
/// (one holds the other and most of its words), 1 one holds the other,
/// 0 another song.
int importTitleFit(String wanted, String found) {
  final wantedAll = matchWords(wanted);
  final foundAll = matchWords(found);
  if (wantedAll.isEmpty || foundAll.isEmpty) return 1;
  final foundCore = matchWords(importTitleCore(found));
  // « A / B » is one track holding two songs: either name is the song.
  final names = [
    matchWords(importTitleCore(wanted)),
    for (final part in wanted.split(RegExp(r'\s*[/|]\s*')))
      matchWords(importTitleCore(part)),
  ].where((words) => words.isNotEmpty);

  var best = 0;
  for (final name in names) {
    if (name.length == foundCore.length && name.containsAll(foundCore)) {
      return 3;
    }
    final small = name.length <= foundCore.length ? name : foundCore;
    final large = identical(small, name) ? foundCore : name;
    if (small.isNotEmpty && large.containsAll(small)) {
      final fit = small.length * 5 >= large.length * 3 ? 2 : 1;
      if (fit > best) best = fit;
    }
  }
  if (best == 0) {
    // As before 3.1.1: every word of the shorter title is in the other.
    final small = wantedAll.length <= foundAll.length ? wantedAll : foundAll;
    final large = identical(small, wantedAll) ? foundAll : wantedAll;
    if (large.containsAll(small)) best = 1;
  }
  return best;
}

/// Whether a result credited to [found] can be the song credited to
/// [wanted]: one name they share is enough (the lists of featured artists
/// differ from a service to another). [alsoKnown] are other names the
/// playlist gives the same artists. A result with no readable artist, or
/// a song with none, passes.
bool importArtistFits(
  String wanted,
  String found, {
  Iterable<String> alsoKnown = const [],
}) {
  final foundAll = matchWords(found);
  final wantedAll = matchWords(wanted);
  if (foundAll.isEmpty || wantedAll.isEmpty) return true;
  for (final name in [...importArtistNames(wanted), ...alsoKnown]) {
    final words = matchWords(name);
    if (words.isNotEmpty && foundAll.containsAll(words)) return true;
  }
  for (final name in importArtistNames(found)) {
    final words = matchWords(name);
    if (words.isNotEmpty && wantedAll.containsAll(words)) return true;
  }
  return false;
}

/// Names credited beside the same artist in at least three songs of the
/// playlist, by artist name (lower case words joined by a space). A
/// playlist that says « Ye, Kanye West » on twenty songs and « Ye » on
/// two speaks of the same artist.
Map<String, Set<String>> importKnownTogether(Iterable<String> artists) {
  String key(String name) => matchWords(name).join(' ');
  final seen = <String, Map<String, int>>{};
  final spelled = <String, String>{};
  for (final artist in artists) {
    final names = importArtistNames(artist);
    for (final name in names) {
      spelled.putIfAbsent(key(name), () => name);
      for (final other in names) {
        if (key(other) == key(name)) continue;
        final counts = seen.putIfAbsent(key(name), () => {});
        counts[key(other)] = (counts[key(other)] ?? 0) + 1;
      }
    }
  }
  return {
    for (final entry in seen.entries)
      entry.key: {
        for (final other in entry.value.entries)
          if (other.value >= 3) spelled[other.key]!,
      },
  };
}

/// The names [known] (see [importKnownTogether]) adds to [artist]'s.
Set<String> importAlsoKnown(String artist, Map<String, Set<String>> known) => {
  for (final name in importArtistNames(artist))
    ...?known[matchWords(name).join(' ')],
};

/// The song among [songs] (a « Songs » search of YouTube Music, in its
/// order) that is the one wanted, or null: the best title fit among the
/// results of a fitting artist, the first one of equal fits.
int? pickImportSong(
  String title,
  String artist,
  List<MatchCandidate> songs, {
  Iterable<String> alsoKnown = const [],
}) {
  int? best;
  var bestFit = 0;
  for (var i = 0; i < songs.length; i++) {
    final song = songs[i];
    if (!importArtistFits(artist, song.artist, alsoKnown: alsoKnown)) continue;
    final fit = importTitleFit(title, song.title);
    if (fit > bestFit) {
      best = i;
      bestFit = fit;
      if (fit == 3) break;
    }
  }
  return best;
}

/// Words that tell a video is not the song itself, unless the song's own
/// title has them.
const _notTheSong = {
  'reaction',
  'reacting',
  'reacts',
  'review',
  'cover',
  'karaoke',
  'tutorial',
  'lesson',
  'instrumental',
  'remix',
  'slowed',
  'reverb',
  'sped',
  'nightcore',
  'mashup',
  'snippet',
  'interview',
  'breakdown',
  'explained',
  'ranking',
  'ranked',
  'documentary',
  'trailer',
  'teaser',
  'podcast',
  'beat',
  'acapella',
  '8d',
};

/// Words uploaders add around a song's name in a video's title.
const _aroundTheName = {
  'official',
  'audio',
  'video',
  'music',
  'lyrics',
  'lyric',
  'visualizer',
  'visualiser',
  'hd',
  'hq',
  '4k',
  'new',
  'leak',
  'leaked',
  'unreleased',
  'full',
  'song',
  'explicit',
  'clean',
  'original',
  'remastered',
  'remaster',
  'feat',
  'ft',
  'prod',
};

final _titleParts = RegExp(r'\s+[-–—|:•~]+\s*|\s*[-–—|:•~]+\s+|\s*//\s*');

/// The video among [videos] (a plain YouTube search, in its order) that
/// is the song wanted, for a song YouTube Music does not list, or null.
///
/// A part of its title (« Artist - NAME | album », brackets left out)
/// must be the song's name and nothing more, so that « Jesus Lord » is
/// not « JESUS » and « Praise Ye the Lord Hallelujah » is not
/// « HALLELUJAH » by Ye. One of the artists must be named, in the title
/// or as the channel; a name of five words or more is telling enough
/// without. Talk about the song, covers, remixes and whole albums are
/// left out.
int? pickImportVideo(
  String title,
  String artist,
  List<MatchCandidate> videos, {
  Iterable<String> alsoKnown = const [],
}) {
  final wantedAll = matchWords(title);
  final artists = [
    for (final name in [...importArtistNames(artist), ...alsoKnown])
      matchWords(name),
  ].where((words) => words.isNotEmpty).toList();
  final around = {..._aroundTheName, for (final words in artists) ...words};

  /// The words of a name, without those of the artists and of uploaders
  /// (unless nothing else is left: a song may be named like its artist).
  Set<String> bare(Set<String> words) {
    final rest = words.difference(around);
    return rest.isEmpty ? words : rest;
  }

  final names = [
    matchWords(importTitleCore(title)),
    for (final part in title.split(RegExp(r'\s*[/|]\s*')))
      matchWords(importTitleCore(part)),
  ].where((words) => words.isNotEmpty).toList();
  if (names.isEmpty) return null;
  final wanted = [for (final name in names) bare(name)];
  final telling = names.first.length >= 5;

  bool same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  int? unnamed;
  for (var i = 0; i < videos.length; i++) {
    final video = videos[i];
    final seconds = video.seconds;
    if (seconds != null && (seconds < 45 || seconds > 12 * 60)) continue;
    final words = matchWords(video.title);
    if (words.any((w) => _notTheSong.contains(w) && !wantedAll.contains(w))) {
      continue;
    }
    final plain = video.title.replaceAll(_brackets, ' ');
    final parts = [
      plain,
      for (final part in plain.split(_titleParts)) ...[
        part,
        ...part.split('/'),
      ],
    ];
    final named = parts.any((part) {
      final found = matchWords(part);
      if (found.isEmpty) return false;
      final rest = bare(found);
      return wanted.any((name) => same(name, rest)) ||
          names.any((name) => same(name, found));
    });
    if (!named) continue;
    final credited = {...words, ...matchWords(video.artist)};
    if (artists.isEmpty || artists.any(credited.containsAll)) return i;
    if (telling) unnamed ??= i;
  }
  return unnamed;
}
