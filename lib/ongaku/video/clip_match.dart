/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: which YouTube video is THE music video of a song (Orikami:
/// the clip must be the one of the title, when it exists), and how its
/// picture is put on the song's clock. Pure functions, no network.
///
/// The rule is strict on purpose: a wrong clip, or a clip out of step with
/// the music, is worse than the artwork. A video is kept only when
/// * its title is the song's title (accents, case, "(Official Video)",
///   "feat. X", "Remastered 2011" set aside) and nothing else;
/// * it comes from the artist's channel (VEVO included), or names the
///   artist in its title AND says it is the official video;
/// * it is not a lyric video, an audio-only upload ("- Topic" channels,
///   "Official Audio"), a visualizer, a live, a cover, a remix, a
///   reaction... unless the song itself is one;
/// * it lasts between 5 s less and 90 s more than the song;
/// * its score reaches [clipMatchThreshold];
/// * and its picture can be placed on the music ([clipTimelineFor]).
library;

import 'package:musify/ongaku/storage/title_cleaner.dart';

/// The song a clip is looked for.
class ClipSong {
  const ClipSong({
    required this.title,
    required this.artist,
    this.durationSeconds,
    this.ownVideoId,
  });

  final String title;
  final String artist;

  /// Null or 0 when unknown.
  final int? durationSeconds;

  /// The YouTube video the music itself comes from, if any: its picture
  /// is in step with the music whatever its length.
  final String? ownVideoId;

  bool get hasDuration => (durationSeconds ?? 0) > 0;
}

/// A video YouTube's search gave back.
class ClipCandidate {
  const ClipCandidate({
    required this.id,
    required this.title,
    required this.author,
    this.durationSeconds,
    this.isLive = false,
    this.views = 0,
  });

  final String id;
  final String title;

  /// The channel's name.
  final String author;
  final int? durationSeconds;
  final bool isLive;
  final int views;
}

/// The lowest score of a clip that is shown.
const clipMatchThreshold = 70;

/// A clip may be this much shorter or longer than the song (seconds).
const clipMaxShorter = 5;
const clipMaxLonger = 90;

/// What is typed in YouTube's search for [song].
String clipSearchQuery(ClipSong song) {
  final clean = cleanTrackTitle(song.title, artist: song.artist);
  return '${clean.artist} ${clean.title}'
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Words that say a video is not the clip (or not this recording). A
/// candidate carrying one that the song does not carry is rejected.
const _notAClip = {
  // Not a music video.
  'lyric', 'lyrics', 'lyrique', 'paroles', 'letra', 'letras', 'testo',
  'audio', 'visualizer', 'visualiser', 'visualizador', 'vizualizer',
  'karaoke', 'instrumental', 'acapella', 'cappella',
  'reaction', 'reacts', 'react', 'reacting', 'reagindo', 'review',
  'tutorial', 'lesson', 'tuto', 'teaser', 'trailer', 'preview', 'snippet',
  'extrait', 'making', 'scenes', 'coulisses', 'interview', 'documentary',
  'album', 'mix', 'megamix', 'medley', 'playlist', 'compilation',
  'hour', 'hours', 'heure', 'heures', 'loop', 'nightcore', 'slowed',
  'reverb', 'sped', 'boosted', '8d', 'mashup', 'parody', 'parodie',
  'fanmade', 'fan', 'amv', 'choreography', 'choregraphie', 'dance',
  'practice', 'subtitulado', 'subtitulada', 'sub', 'legendado', 'traduction',
  'traduccion', 'translation', 'vostfr', 'tiktok', 'shorts', 'short',
  'edit', 'extended', 'tribute',
  // Another recording.
  ..._otherRecording,
};

/// Words that say which recording it is. When the song carries one, the
/// clip must carry it too (and the other way round, through [_notAClip]).
const _otherRecording = {
  'live',
  'vivo',
  'concert',
  'concierto',
  'tour',
  'festival',
  'session',
  'sessions',
  'unplugged',
  'acoustic',
  'acoustique',
  'acustico',
  'acustica',
  'remix',
  'rmx',
  'cover',
  'covers',
  'reprise',
  'demo',
  'piano',
  'orchestral',
};

/// Words of a video title that say nothing about which song it is.
const _titleNoise = {
  'official',
  'officiel',
  'officielle',
  'oficial',
  'offizielles',
  'ufficiale',
  'video',
  'videoclip',
  'clip',
  'music',
  'musical',
  'musique',
  'mv',
  'hd',
  'hq',
  '4k',
  '8k',
  'uhd',
  'explicit',
  'clean',
  'remaster',
  'remastered',
  'remasterise',
  'remasterisee',
  'remasterizado',
  'upgrade',
  'upgraded',
  'feat',
  'ft',
  'featuring',
  'with',
  'and',
  'et',
  'x',
  'y',
  'the',
  'by',
  'prod',
  'new',
  'single',
  'version',
  'in',
  'restored',
  'restauree',
};

const _officialWords = {
  'official',
  'officiel',
  'officielle',
  'oficial',
  'offizielles',
  'ufficiale',
};
const _videoWords = {'video', 'videoclip', 'clip', 'mv', 'musikvideo'};

/// Words a channel adds to the artist's name.
const _channelSuffixes = {
  'official',
  'officiel',
  'oficial',
  'music',
  'musique',
  'tv',
  'vevo',
  'channel',
  'band',
};

final _topicChannel = RegExp(r'\s-\s*topic\s*$', caseSensitive: false);
final _year = RegExp(r'^(?:19|20)\d\d$');

List<String> _tokens(String text) {
  final t = normalizeForMatch(text);
  return t.isEmpty ? const [] : t.split(' ');
}

String _squash(String text) => normalizeForMatch(text).replaceAll(' ', '');

/// Whether [part] is in [all], in a row.
int _indexOfRun(List<String> all, List<String> part) {
  if (part.isEmpty || part.length > all.length) return -1;
  for (var i = 0; i + part.length <= all.length; i++) {
    var same = true;
    for (var j = 0; j < part.length; j++) {
      if (all[i + j] != part[j]) {
        same = false;
        break;
      }
    }
    if (same) return i;
  }
  return -1;
}

/// The channel's name as an artist name, squashed: "StromaeVEVO",
/// "Stromae Official" → "stromae".
String _channelKey(String author) {
  var key = _squash(cleanArtistName(author));
  var changed = true;
  while (changed) {
    changed = false;
    for (final suffix in _channelSuffixes) {
      if (key.length > suffix.length + 1 && key.endsWith(suffix)) {
        key = key.substring(0, key.length - suffix.length);
        changed = true;
      }
    }
  }
  return key;
}

/// How well [candidate] is the music video of [song]: null when it cannot
/// be (see the library comment), otherwise a score to compare with
/// [clipMatchThreshold]. At most 115.
int? scoreClipCandidate(ClipSong song, ClipCandidate candidate) {
  final own = song.ownVideoId != null && candidate.id == song.ownVideoId;
  if (candidate.id.isEmpty || candidate.isLive) return null;
  // "Artist - Topic": YouTube Music's still picture.
  if (_topicChannel.hasMatch(candidate.author)) return null;

  final clean = cleanTrackTitle(song.title, artist: song.artist);
  final songTitle = _tokens(_coreTitle(clean.title));
  if (songTitle.isEmpty) return null;
  final songTitleWords = _tokens(song.title).toSet();
  final songWords = {...songTitleWords, ..._tokens(song.artist)};
  final artists = <String>[
    ...splitArtistNames(clean.artist),
    if (clean.artist.isNotEmpty) clean.artist,
  ];
  if (artists.isEmpty) return null;

  // Length.
  final length = candidate.durationSeconds ?? 0;
  var score = 0;
  if (own) {
    score += 15 + 5;
  } else {
    if (!song.hasDuration || length <= 0) return null;
    final delta = length - song.durationSeconds!;
    if (delta < -clipMaxShorter || delta > clipMaxLonger) return null;
    score += delta.abs() <= 2 ? 15 : (delta.abs() <= 5 ? 8 : 0);
  }

  // Kind: lyric video, audio, live, cover... that the song is not.
  final words = _tokens(candidate.title);
  final wordSet = words.toSet();
  for (final word in wordSet) {
    if (!_notAClip.contains(word) || songWords.contains(word)) continue;
    // The song's own video may be a live or a cover: it is that recording.
    if (own && _otherRecording.contains(word)) continue;
    return null;
  }
  if (!own) {
    for (final word in songTitleWords) {
      if (_otherRecording.contains(word) && !wordSet.contains(word)) {
        return null;
      }
    }
  }

  // Title: the song's words in a row, and nothing else that matters.
  final at = _indexOfRun(words, songTitle);
  if (at < 0) return null;
  final known = <String>{
    for (final name in [...artists, ...clean.featured]) ..._tokens(name),
    ..._tokens(song.artist),
    ..._tokens(cleanArtistName(candidate.author)),
    for (final name in cleanTrackTitle(candidate.title).featured)
      ..._tokens(name),
  };
  for (var i = 0; i < words.length; i++) {
    if (i >= at && i < at + songTitle.length) continue;
    final word = words[i];
    if (known.contains(word) ||
        _titleNoise.contains(word) ||
        songWords.contains(word) ||
        _year.hasMatch(word)) {
      continue;
    }
    return null;
  }
  score += 40;

  // Artist: the channel, or the title with "official video".
  final official =
      wordSet.any(_officialWords.contains) && wordSet.any(_videoWords.contains);
  final channel = _channelKey(candidate.author);
  final onArtistChannel =
      channel.isNotEmpty && artists.any((name) => _squash(name) == channel);
  if (onArtistChannel) {
    score += 30;
    if (RegExp(r'vevo\s*$', caseSensitive: false).hasMatch(candidate.author)) {
      score += 10;
    }
  } else {
    final named = artists.any((name) => _indexOfRun(words, _tokens(name)) >= 0);
    if (!named || !official) return null;
    score += 10;
  }
  if (official) score += 15;
  return score;
}

/// Words of a bracket or of a " - " suffix that only name an edition of
/// the same recording: "(Remastered 2011)", "- Radio Edit", "(Album
/// Version)".
const _editionWords = {
  'remaster',
  'remastered',
  'remasterise',
  'remasterisee',
  'remasterizado',
  'version',
  'album',
  'single',
  'radio',
  'edit',
  'mono',
  'stereo',
  'explicit',
  'clean',
  'deluxe',
  'edition',
  'bonus',
  'track',
  'original',
  'digital',
  'anniversary',
  'th',
  'from',
  'the',
};

bool _onlyEdition(String text) {
  final words = _tokens(text);
  return words.isNotEmpty &&
      words.every((w) => _editionWords.contains(w) || _year.hasMatch(w)) &&
      words.any((w) => _editionWords.contains(w) && w != 'the');
}

/// [title] without its edition notes.
String _coreTitle(String title) {
  var t = title.replaceAllMapped(
    RegExp(r'[(\[]([^()\[\]]*)[)\]]'),
    (m) => _onlyEdition(m.group(1)!) ? ' ' : m.group(0)!,
  );
  final dash = RegExp(r'\s[-–—]\s+([^-–—]+)$').firstMatch(t);
  if (dash != null && _onlyEdition(dash.group(1)!)) {
    t = t.substring(0, dash.start);
  }
  return _tokens(t).isEmpty ? title : t;
}

/// The candidates that can be the clip of [song], best first.
List<ClipCandidate> rankClipCandidates(
  ClipSong song,
  Iterable<ClipCandidate> candidates,
) {
  final scored = <(ClipCandidate, int)>[];
  final seen = <String>{};
  for (final candidate in candidates) {
    if (!seen.add(candidate.id)) continue;
    final score = scoreClipCandidate(song, candidate);
    if (score != null && score >= clipMatchThreshold) {
      scored.add((candidate, score));
    }
  }
  scored.sort((a, b) {
    if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
    final aOwn = a.$1.id == song.ownVideoId, bOwn = b.$1.id == song.ownVideoId;
    if (aOwn != bOwn) return aOwn ? -1 : 1;
    return b.$1.views.compareTo(a.$1.views);
  });
  return [for (final entry in scored) entry.$1];
}

/// The clip of [song] among [candidates], or null when none is sure.
ClipCandidate? pickClip(ClipSong song, Iterable<ClipCandidate> candidates) {
  final ranked = rankClipCandidates(song, candidates);
  return ranked.isEmpty ? null : ranked.first;
}

// ---------------------------------------------------------------------------
// The picture on the song's clock.

/// A part of a clip without the song's music (an intro scene, a spoken
/// break, end credits), in seconds of the video.
typedef ClipGap = ({double start, double end});

/// The most a clip's music may be off the song's, in seconds, for the
/// picture to be shown in step with it.
const clipSyncSlack = 2;

/// Where the picture is for each moment of the song.
///
/// Decision (documented for Orikami): the picture is only ever shown in
/// step with the music.
/// * The song's own video: same clock.
/// * Another video of the same length (±[clipSyncSlack] s): same clock.
/// * A longer or shorter one: only when SponsorBlock's "non-music" parts
///   of that video (intro, outro, talk) explain the difference; the
///   picture then jumps over them like the music does. Otherwise there is
///   no clip: guessing an offset would show lips out of step.
class ClipTimeline {
  const ClipTimeline([this.gaps = const []]);

  /// Sorted, not overlapping.
  final List<ClipGap> gaps;

  /// The video's position when the song is at [song].
  Duration videoAt(Duration song) {
    var at = song.inMicroseconds / Duration.microsecondsPerSecond;
    for (final gap in gaps) {
      if (gap.start <= at + 0.001) {
        at += gap.end - gap.start;
      } else {
        break;
      }
    }
    return Duration(
      microseconds: (at * Duration.microsecondsPerSecond).round(),
    );
  }
}

/// Sorted, merged, valid gaps within a video of [clipSeconds].
List<ClipGap> cleanClipGaps(Iterable<ClipGap> gaps, int clipSeconds) {
  final sorted = [
    for (final gap in gaps)
      if (gap.start.isFinite &&
          gap.end.isFinite &&
          gap.start >= 0 &&
          gap.end > gap.start)
        (
          start: gap.start,
          end: gap.end > clipSeconds ? clipSeconds.toDouble() : gap.end,
        ),
  ]..sort((a, b) => a.start.compareTo(b.start));
  final merged = <ClipGap>[];
  for (final gap in sorted) {
    if (gap.end <= gap.start) continue;
    if (merged.isNotEmpty && gap.start <= merged.last.end) {
      if (gap.end > merged.last.end) {
        merged[merged.length - 1] = (start: merged.last.start, end: gap.end);
      }
    } else {
      merged.add(gap);
    }
  }
  return merged;
}

/// How the picture of a clip of [clipSeconds] follows a song of
/// [songSeconds], or null when it cannot be done surely (see
/// [ClipTimeline]). [gaps] are the video's non-music parts, when known.
ClipTimeline? clipTimelineFor({
  required int songSeconds,
  required int clipSeconds,
  Iterable<ClipGap> gaps = const [],
}) {
  if (songSeconds <= 0 || clipSeconds <= 0) return null;
  if ((clipSeconds - songSeconds).abs() <= clipSyncSlack) {
    return const ClipTimeline();
  }
  final clean = cleanClipGaps(gaps, clipSeconds);
  if (clean.isEmpty) return null;
  final skipped = clean.fold<double>(0, (sum, g) => sum + g.end - g.start);
  if ((clipSeconds - skipped - songSeconds).abs() > clipSyncSlack) return null;
  return ClipTimeline(clean);
}

// ---------------------------------------------------------------------------
// What is remembered.

/// The clip found for a song: [videoId] null when it has none.
class ClipMatch {
  const ClipMatch({
    required this.videoId,
    this.gaps = const [],
    this.inStep = true,
  });

  const ClipMatch.none() : videoId = null, gaps = const [], inStep = true;

  final String? videoId;
  final List<ClipGap> gaps;

  /// Breeze 3.3: false for a video whose music does not follow the song's
  /// clock (an intro scene of unknown length): only found with `anyCut`
  /// (`OndeaClipResolver.resolve`), to be watched with its own sound.
  final bool inStep;

  bool get found => videoId != null;

  ClipTimeline get timeline => ClipTimeline(gaps);
}

/// A found clip is kept this long, "no clip" this long (a video may be
/// published later).
const clipFoundKeptFor = Duration(days: 60);
const clipNoneKeptFor = Duration(days: 7);

/// [match] as stored in Hive, found at [now].
Map<String, dynamic> encodeClipMatch(ClipMatch match, DateTime now) => {
  'v': match.videoId ?? '',
  't': now.millisecondsSinceEpoch,
  if (match.gaps.isNotEmpty)
    'g': [
      for (final gap in match.gaps) [gap.start, gap.end],
    ],
  if (!match.inStep) 'o': 1,
};

/// Reads a stored entry: null when it is missing, malformed or too old.
ClipMatch? decodeClipMatch(Object? stored, DateTime now) {
  if (stored is! Map) return null;
  final id = stored['v'];
  final at = stored['t'];
  if (id is! String || at is! int) return null;
  final age = now.difference(DateTime.fromMillisecondsSinceEpoch(at));
  if (age.isNegative) return null;
  if (id.isEmpty) {
    return age > clipNoneKeptFor ? null : const ClipMatch.none();
  }
  if (age > clipFoundKeptFor || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) {
    return null;
  }
  final gaps = <ClipGap>[];
  final raw = stored['g'];
  if (raw is List) {
    for (final entry in raw) {
      if (entry is List &&
          entry.length == 2 &&
          entry[0] is num &&
          entry[1] is num) {
        gaps.add((
          start: (entry[0] as num).toDouble(),
          end: (entry[1] as num).toDouble(),
        ));
      } else {
        return null;
      }
    }
  }
  return ClipMatch(
    videoId: id,
    gaps: cleanClipGaps(gaps, 1 << 30),
    inStep: stored['o'] != 1,
  );
}
