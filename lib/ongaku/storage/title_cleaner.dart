/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Display-only clean-up of YouTube song titles and channel names.
///
/// Nothing here changes stored data: the library keeps the titles as they
/// came, and screens call [cleanTrackTitle] / [cleanArtistName] when they
/// draw them. Everything is pure and covered by `test/ondea_title_test.dart`.
library;

/// A title cleaned for display, with its guest artists split out.
class CleanTrack {
  const CleanTrack({
    required this.title,
    required this.artist,
    this.featured = const [],
  });

  /// The title without "(Official Video)", "(HD)", "feat. X"...
  final String title;

  /// The main artist, without " - Topic" or "VEVO".
  final String artist;

  /// Guest artists found in the title or in the artist name.
  final List<String> featured;

  /// Main artist then guests: "Daft Punk, Pharrell Williams & Nile Rodgers".
  String get artistLine => joinArtistNames([artist, ...featured]);

  @override
  String toString() =>
      'CleanTrack($title | $artist${featured.isEmpty ? '' : ' + $featured'})';
}

/// Joins names as "A", "A & B" or "A, B & C", skipping blanks and repeats.
String joinArtistNames(Iterable<String> names) {
  final seen = <String>{};
  final kept = <String>[];
  for (final raw in names) {
    final name = raw.trim();
    if (name.isEmpty) continue;
    if (seen.add(foldText(name))) kept.add(name);
  }
  if (kept.isEmpty) return '';
  if (kept.length == 1) return kept.first;
  return '${kept.sublist(0, kept.length - 1).join(', ')} & ${kept.last}';
}

/// Cleans a channel or artist name for display: "Adele - Topic" → "Adele",
/// "AdeleVEVO" → "Adele". Guests written in the name ("A feat. B") stay;
/// use [cleanTrackTitle] to split them.
String cleanArtistName(String artist) {
  var a = _decodeEntities(artist).replaceAll(_spaces, ' ').trim();
  a = a.replaceFirst(_topicSuffix, '');
  a = a.replaceFirst(_vevoSuffix, '');
  a = a.replaceFirst(_officialChannelSuffix, '');
  a = a.trim();
  return a.isEmpty ? artist.trim() : a;
}

/// Cleans [rawTitle] for display and separates guest artists.
///
/// Noise such as "(Official Music Video)", "(HD)", "(Lyrics)", "(Audio)",
/// "| Clip officiel", "(Video Oficial)" is removed, in English, French and
/// Spanish. Real information is kept: "(Live)", "(Remix)", "(Acoustic)",
/// "(Remastered 2011)", "(I Can't Get No) Satisfaction"... A noise group
/// that also says "live" becomes "(Live)".
///
/// When [artist] is given, a leading "Artist - " is dropped from the title,
/// and guests in "Artist feat. B" are split out too.
CleanTrack cleanTrackTitle(String rawTitle, {String? artist}) {
  final original = _decodeEntities(rawTitle).replaceAll(_spaces, ' ').trim();
  final featured = <String>[];

  var mainArtist = cleanArtistName(artist ?? '');
  final artistFeat = _unbracketedFeat.firstMatch(mainArtist);
  if (artistFeat != null) {
    featured.addAll(splitArtistNames(artistFeat.group(1)!));
    mainArtist = mainArtist.substring(0, artistFeat.start).trim();
  }

  var t = original
      .replaceAll('【', '[')
      .replaceAll('】', ']')
      .replaceAll('「', '[')
      .replaceAll('」', ']')
      .replaceAll(RegExp(r'\bM/V\b', caseSensitive: false), 'MV');

  // Brackets, innermost first. Real ones are parked behind placeholders so
  // they are never looked at twice; noise goes; guests are pulled out.
  final kept = <String>[];
  String park(String text) {
    kept.add(text);
    return '$_parkOpen${String.fromCharCode(_parkBase + kept.length - 1)}';
  }

  while (true) {
    final match = _innermostGroup.firstMatch(t);
    if (match == null) break;
    final open = match.group(1)!;
    final close = open == '(' ? ')' : ']';
    var inner = _restore(match.group(2)!, kept);
    var replacement = ' ';
    final feat = _bracketFeat.firstMatch(inner);
    if (feat != null) {
      featured.addAll(splitArtistNames(feat.group(1)!));
    } else if (!_producerCredit.hasMatch(inner)) {
      // "(X Remix feat. Y)": the guest leaves, the remix stays.
      final innerFeat = _unbracketedFeat.firstMatch(inner);
      if (innerFeat != null) {
        featured.addAll(splitArtistNames(innerFeat.group(1)!));
        inner = inner.substring(0, innerFeat.start).trim();
      }
      final cleaned = _cleanNoise(inner, whole: true);
      final text = cleaned ?? inner.trim();
      if (text.isNotEmpty) replacement = park('$open$text$close');
    }
    t = t.replaceRange(match.start, match.end, replacement);
  }
  // Lone brackets left by broken titles.
  t = t.replaceAll(RegExp(r'[()\[\]]'), ' ');

  // "Artist - Title": drop the artist when it is the song's artist.
  if (mainArtist.isNotEmpty) {
    final prefix = _leadingSegment.firstMatch(t);
    if (prefix != null) {
      final left = prefix.group(1)!;
      final leftFeat = _unbracketedFeat.firstMatch(left);
      final leftArtist = leftFeat == null
          ? left
          : left.substring(0, leftFeat.start);
      if (_sameName(leftArtist, mainArtist)) {
        if (leftFeat != null) {
          featured.addAll(splitArtistNames(leftFeat.group(1)!));
        }
        t = t.substring(prefix.end);
      }
    }
  }

  // Separated parts: "Song | Clip officiel", "Song - Official Video".
  final parts = t.split(_separator);
  final separators = _separator.allMatches(t).map((m) => m.group(0)!).toList();
  final buffer = StringBuffer();
  for (var i = 0; i < parts.length; i++) {
    var part = i == 0 ? parts[i] : ' ${parts[i]}';
    final feat = _unbracketedFeat.firstMatch(part);
    if (feat != null) {
      final names = feat.group(1)!;
      featured.addAll(splitArtistNames(names.replaceAll(_parked, ' ')));
      // Parked brackets after the guests stay with the title.
      final tail = _parked.allMatches(names).map((m) => m.group(0)).join(' ');
      part = '${part.substring(0, feat.start)} $tail';
    }
    if (i == 0) {
      buffer.write(_cleanNoise(part, whole: false) ?? part);
      continue;
    }
    final restored = _restore(part, kept).trim();
    final cleaned = _cleanNoise(restored, whole: true);
    if (restored.isEmpty ||
        cleaned?.isEmpty == true ||
        (mainArtist.isNotEmpty && _sameName(restored, mainArtist))) {
      continue;
    }
    buffer
      ..write(separators[i - 1])
      ..write(cleaned ?? restored);
  }
  t = buffer.toString();

  t = t.replaceAll(_trailingHashtags, '');
  t = _tidy(_restore(t, kept));

  if (t.isEmpty || !_hasWord.hasMatch(t)) t = original;
  final mainNames = splitArtistNames(mainArtist).map(normalizeForMatch).toSet();
  return CleanTrack(
    title: t,
    artist: mainArtist,
    featured: _dedupe([
      for (final name in featured)
        if (!mainNames.contains(normalizeForMatch(name))) name,
    ]),
  );
}

/// Splits "A, B & C", "A x B", "A and B", "A et B", "A y B" into names.
List<String> splitArtistNames(String names) => _dedupe(
  names
      .split(_nameSeparator)
      .map((n) => _tidy(n.replaceAll(RegExp(r'[()\[\]]'), ' ')))
      .where((n) => n.isNotEmpty),
);

/// Lower case, accents removed, punctuation turned into single spaces:
/// the key used to compare names and titles from different sources.
String normalizeForMatch(String text) {
  var t = foldText(_decodeEntities(text));
  t = t.replaceAll('&', ' and ').replaceAll('+', ' and ');
  t = t.replaceAll(RegExp("['’`´]"), '');
  t = t.replaceAll(RegExp('[^a-z0-9\\u0100-\\uffff]+'), ' ');
  return t.replaceAll(_spaces, ' ').trim();
}

/// Lower case without accents ("Vídeo Oficial" → "video oficial").
String foldText(String text) {
  final lower = text.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_folds[char] ?? char);
  }
  return buffer.toString();
}

// ---------------------------------------------------------------------------

final _spaces = RegExp(r'\s+');
final _hasWord = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _topicSuffix = RegExp(r'\s*-\s*topic\s*$', caseSensitive: false);
final _vevoSuffix = RegExp(r'\s*VEVO\s*$');
final _officialChannelSuffix = RegExp(
  r'\s+(?:official|officiel|oficial)\s*$',
  caseSensitive: false,
);
final _innermostGroup = RegExp(r'([(\[])([^()\[\]]*)[)\]]');
final _bracketFeat = RegExp(
  r'^\s*(?:feat\.?|ft\.?|featuring|feat:)\s+(.+?)\s*$',
  caseSensitive: false,
);
final _unbracketedFeat = RegExp(
  r'\s(?:feat\.?|ft\.?|featuring)\s+(.+)$',
  caseSensitive: false,
);
final _producerCredit = RegExp(
  r'^\s*(?:prod\.?|produced)\s*(?:by\b)?',
  caseSensitive: false,
);
final _leadingSegment = RegExp(r'^\s*(.+?)\s+[-–—]\s+');
final _separator = RegExp(r'\s+(?:[-–—|~]|//)\s+|\s*\|\s*');
final _trailingHashtags = RegExp(r'(?:\s+#[\p{L}\p{N}_]+)+\s*$', unicode: true);
final _nameSeparator = RegExp(
  r'\s*,\s*|\s+&\s+|\s+(?:and|et|y|x|e|with)\s+|\s*\+\s*|\s*/\s*',
  caseSensitive: false,
);

/// Words that mark a group as noise on their own.
const _strongNoise = {
  'official',
  'officiel',
  'officielle',
  'oficial',
  'video',
  'videoclip',
  'clip',
  'audio',
  'lyrics',
  'lyric',
  'letra',
  'letras',
  'paroles',
  'visualizer',
  'visualiser',
  'visualizador',
  'visualisation',
  'hd',
  'hq',
  '4k',
  '8k',
  'uhd',
  '1080p',
  '720p',
  '60fps',
  'mv',
  'explicit',
  'explicite',
  'explicito',
  'karaoke',
};

/// Words that are noise only next to a strong one ("Official Music Video").
const _weakNoise = {
  'music',
  'musical',
  'musique',
  'full',
  'new',
  'song',
  'track',
  'version',
  'only',
  'high',
  'quality',
  'qualite',
  'calidad',
  'alta',
};

/// Glue words allowed inside a noise run ("Official Video with Lyrics").
const _filler = {
  'with',
  'and',
  'the',
  'a',
  'in',
  'en',
  'avec',
  'et',
  'con',
  'y',
  'de',
  'by',
  'w',
};

/// Noise even alone at the very end of a title ("Song MV", "Song HD").
const _noiseAloneAtEnd = {'mv', 'hd', 'hq'};

/// Words that make a noise group worth keeping as "(Live)".
const _liveWords = {'live', 'vivo', 'directo', 'concert', 'session'};

final _token = RegExp(r"[\p{L}\p{N}'’.]+", unicode: true);

/// Removes noise from [text]. With [whole] (a bracket group or a part after
/// a separator), a text made only of noise gives an empty string and noise
/// runs are removed anywhere; otherwise (the main title) only a run at the
/// very end goes, so "Audio Video Disco" stays. Returns null when nothing
/// changed.
String? _cleanNoise(String text, {required bool whole}) {
  final tokens = _token.allMatches(text).toList();
  if (tokens.isEmpty) return whole ? '' : null;

  String kind(RegExpMatch m) {
    final word = foldText(m.group(0)!).replaceAll(RegExp("['’.]"), '');
    if (_strongNoise.contains(word)) return 's';
    if (_weakNoise.contains(word)) return 'w';
    if (_filler.contains(word)) return 'f';
    if (_liveWords.contains(word)) return 'l';
    return 'x';
  }

  final kinds = tokens.map(kind).toList();

  if (whole && kinds.contains('s') && !kinds.contains('x')) {
    // Only noise, maybe with "live": "(Official Live Video)" → "Live".
    final live = <String>[
      for (var i = 0; i < tokens.length; i++)
        if (kinds[i] == 'l' ||
            (kinds[i] == 'f' && i + 1 < kinds.length && kinds[i + 1] == 'l'))
          tokens[i].group(0)!,
    ];
    return _capitaliseFirst(live.join(' '));
  }

  // Runs of noise: drop those with two noise words or more ("Official
  // Video"), keep lone words ("Video Games", "8D Audio").
  final remove = <(int, int)>[];
  var i = 0;
  while (i < tokens.length) {
    final startsRun =
        kinds[i] == 's' ||
        (whole &&
            kinds[i] == 'w' &&
            i + 1 < kinds.length &&
            kinds[i + 1] == 's');
    if (!startsRun) {
      i++;
      continue;
    }
    var j = i;
    var last = i;
    var strongCount = 0;
    var noiseCount = 0;
    while (j < tokens.length && kinds[j] != 'x' && kinds[j] != 'l') {
      if (kinds[j] == 's') strongCount++;
      if (kinds[j] == 's' || kinds[j] == 'w') {
        noiseCount++;
        last = j;
      }
      j++;
    }
    final trailing = !_hasWord.hasMatch(
      text.substring(tokens[last].end).replaceAll(_parked, ''),
    );
    final aloneAtEnd =
        trailing &&
        noiseCount == 1 &&
        _noiseAloneAtEnd.contains(
          foldText(tokens[last].group(0)!).replaceAll('.', ''),
        );
    // In the title itself, two strong words are needed ("Song Official
    // Video", but "The Official Song" stays).
    final enough = whole
        ? strongCount > 0 && noiseCount >= 2
        : trailing && (strongCount >= 2 || aloneAtEnd);
    if (enough) {
      remove.add((tokens[i].start, tokens[last].end));
    }
    i = j;
  }
  if (remove.isEmpty) return null;

  var result = text;
  for (final (start, end) in remove.reversed) {
    result = result.replaceRange(start, end, ' ');
  }
  return _tidy(result);
}

String _capitaliseFirst(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

const _parkOpen = '\uE000';
const _parkBase = 0xE100;
final _parked = RegExp('\uE000[\uE100-\uEFFF]');

String _restore(String text, List<String> kept) => text.replaceAllMapped(
  _parked,
  (m) => kept[m.group(0)!.codeUnitAt(1) - _parkBase],
);

/// Collapses spaces and trims separators and punctuation left at the ends.
String _tidy(String text) {
  var t = text.replaceAll(_spaces, ' ').trim();
  final edge = RegExp(r'^[\s\-–—|~/:,;]+|[\s\-–—|~/:,;]+$');
  String previous;
  do {
    previous = t;
    t = t.replaceAll(edge, '').trim();
    // A separator left between two removed parts: "Song -  - Live".
    t = t.replaceAll(RegExp(r'\s[-–—|]\s+[-–—|]\s'), ' - ');
  } while (t != previous);
  return t.replaceAll(RegExp(r'\(\s+'), '(').replaceAll(RegExp(r'\s+\)'), ')');
}

bool _sameName(String a, String b) {
  final na = normalizeForMatch(a);
  return na.isNotEmpty && na == normalizeForMatch(b);
}

List<String> _dedupe(Iterable<String> names) {
  final seen = <String>{};
  return [
    for (final name in names)
      if (seen.add(normalizeForMatch(name))) name,
  ];
}

String _decodeEntities(String text) => text
    .replaceAll('&amp;', '&')
    .replaceAll('&#39;', "'")
    .replaceAll('&#039;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>');

const _folds = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'ç': 'c',
  'č': 'c',
  'ć': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ě': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'ñ': 'n',
  'ń': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'ō': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ů': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'š': 's',
  'ś': 's',
  'ž': 'z',
  'ź': 'z',
  'ż': 'z',
  'ł': 'l',
  'ř': 'r',
  'œ': 'oe',
  'æ': 'ae',
  'ß': 'ss',
};
