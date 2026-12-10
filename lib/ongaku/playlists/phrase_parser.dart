/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/storage/title_cleaner.dart' show foldText;

/// Breeze 2.3 « Playlist par phrase »: reads a phrase such as « rock des
/// années 80 pour courir, 1 heure » or "chill japanese music for work" on
/// the device (no AI service): length, era, genres, moods, language,
/// artists, « ma bibliothèque ». Pure: [parsePlaylistPhrase] and
/// [PhraseRequest.searchQueries].

/// Most songs and minutes asked.
const phraseMaxSongs = 100;
const phraseMaxMinutes = 600;

/// Songs when the phrase gives no length.
const phraseDefaultSongs = 30;

/// What a phrase asks for.
class PhraseRequest {
  const PhraseRequest({
    required this.phrase,
    this.songCount,
    this.minutes,
    this.decade,
    this.year,
    this.genres = const [],
    this.moods = const [],
    this.language,
    this.similarTo = const [],
    this.byArtists = const [],
    this.libraryOnly = false,
    this.live = false,
    this.covers = false,
    this.rest = const [],
    this.labels = const {},
  });

  /// The phrase as typed (trimmed).
  final String phrase;

  /// « 20 titres ».
  final int? songCount;

  /// « 1 heure », « 45 min ».
  final int? minutes;

  /// 1980 for « années 80 ».
  final int? decade;

  /// « de 2015 ».
  final int? year;

  /// Search words of the genres (« rock », "lo-fi").
  final List<String> genres;

  /// Search words of the moods and moments ("workout", "sleep").
  final List<String> moods;

  /// Search word of a language or country ("japanese").
  final String? language;

  /// « comme X », "like X": songs close to theirs.
  final List<String> similarTo;

  /// « du X », "by X": their songs.
  final List<String> byArtists;

  /// « mes titres », « ma bibliothèque »: only the listener's songs.
  final bool libraryOnly;

  /// Live versions or covers were asked for (left out otherwise).
  final bool live;
  final bool covers;

  /// Words not understood, kept for the search.
  final List<String> rest;

  /// The listener's own words for each genre, mood and language found
  /// (« courir » for "running"), to show what was understood.
  final Map<String, String> labels;

  /// [word] as the listener wrote it.
  String labelOf(String word) => labels[word] ?? word;

  /// Whether anything was recognised.
  bool get understood =>
      songCount != null ||
      minutes != null ||
      decade != null ||
      year != null ||
      genres.isNotEmpty ||
      moods.isNotEmpty ||
      language != null ||
      similarTo.isNotEmpty ||
      byArtists.isNotEmpty ||
      libraryOnly;

  /// Songs wanted when only minutes are given: about 3.5 min each.
  int get targetSongs {
    final count = songCount;
    if (count != null) return count;
    final total = minutes;
    if (total != null) return (total / 3.5).ceil().clamp(1, phraseMaxSongs);
    return phraseDefaultSongs;
  }

  /// "80s", "2010s", or the year.
  String? get eraWord {
    final d = decade;
    if (d != null) return d >= 2000 ? '${d}s' : '${d % 100}s';
    return year?.toString();
  }

  /// YouTube Music searches for the request, best first (at most 5). With
  /// nothing recognised, the phrase itself.
  List<String> searchQueries() {
    if (!understood || (_onlyLength && rest.isEmpty)) {
      return phrase.trim().isEmpty ? const [] : [phrase.trim()];
    }
    final era = eraWord;
    final extra = [if (live) 'live', if (covers) 'cover'];
    final queries = <String>[];
    void add(Iterable<String?> words) {
      final query = words
          .whereType<String>()
          .map((w) => w.trim())
          .where((w) => w.isNotEmpty)
          .join(' ');
      if (query.isNotEmpty && !queries.contains(query)) queries.add(query);
    }

    for (final artist in byArtists) {
      add([artist, ...genres, ...moods, era, ...extra]);
      if (genres.isEmpty && moods.isEmpty) add([artist, 'best songs']);
    }
    final hasStyle =
        genres.isNotEmpty ||
        moods.isNotEmpty ||
        language != null ||
        era != null ||
        rest.isNotEmpty;
    if (hasStyle) {
      add([
        language,
        ...genres,
        era,
        ...moods,
        ...rest,
        ...extra,
        if (genres.isEmpty) 'music',
      ]);
      if (era != null) {
        add([
          'best',
          era,
          language,
          if (genres.isEmpty) 'music' else genres.first,
          'hits',
        ]);
      }
      for (final mood in moods) {
        add([mood, language, if (genres.isEmpty) 'music' else genres.first]);
      }
      for (final genre in genres.skip(1)) {
        add([language, genre, era]);
      }
      if (language != null && genres.isEmpty && moods.isEmpty) {
        add([language, 'songs', 'hits']);
      }
      if (rest.isNotEmpty && byArtists.isEmpty) add([phrase]);
    }
    return queries.take(5).toList();
  }

  bool get _onlyLength =>
      decade == null &&
      year == null &&
      genres.isEmpty &&
      moods.isEmpty &&
      language == null &&
      similarTo.isEmpty &&
      byArtists.isEmpty &&
      !libraryOnly;
}

// ---------------------------------------------------------------------------
// Vocabulary (folded words: lower case, no accents).

enum _Kind { genre, mood, language, live, cover }

typedef _Entry = (_Kind, String);

/// Single words and short phrases (space separated), FR and EN.
const Map<String, _Entry> _vocabulary = {
  // Genres.
  'rock': (_Kind.genre, 'rock'),
  'pop': (_Kind.genre, 'pop'),
  'rap': (_Kind.genre, 'rap'),
  'hip hop': (_Kind.genre, 'hip hop'),
  'hip-hop': (_Kind.genre, 'hip hop'),
  'hiphop': (_Kind.genre, 'hip hop'),
  'trap': (_Kind.genre, 'trap'),
  'drill': (_Kind.genre, 'drill'),
  'jazz': (_Kind.genre, 'jazz'),
  'blues': (_Kind.genre, 'blues'),
  'metal': (_Kind.genre, 'metal'),
  'hard rock': (_Kind.genre, 'hard rock'),
  'punk': (_Kind.genre, 'punk'),
  'grunge': (_Kind.genre, 'grunge'),
  'reggae': (_Kind.genre, 'reggae'),
  'dub': (_Kind.genre, 'dub'),
  'ska': (_Kind.genre, 'ska'),
  'electro': (_Kind.genre, 'electro'),
  'electronique': (_Kind.genre, 'electronic'),
  'electronic': (_Kind.genre, 'electronic'),
  'edm': (_Kind.genre, 'edm'),
  'house': (_Kind.genre, 'house'),
  'deep house': (_Kind.genre, 'deep house'),
  'techno': (_Kind.genre, 'techno'),
  'trance': (_Kind.genre, 'trance'),
  'drum and bass': (_Kind.genre, 'drum and bass'),
  'dnb': (_Kind.genre, 'drum and bass'),
  'dubstep': (_Kind.genre, 'dubstep'),
  'disco': (_Kind.genre, 'disco'),
  'funk': (_Kind.genre, 'funk'),
  'soul': (_Kind.genre, 'soul'),
  'r&b': (_Kind.genre, 'r&b'),
  'rnb': (_Kind.genre, 'r&b'),
  'classique': (_Kind.genre, 'classical'),
  'musique classique': (_Kind.genre, 'classical'),
  'classical': (_Kind.genre, 'classical'),
  'opera': (_Kind.genre, 'opera'),
  'piano': (_Kind.genre, 'piano'),
  'guitare': (_Kind.genre, 'guitar'),
  'guitar': (_Kind.genre, 'guitar'),
  'country': (_Kind.genre, 'country'),
  'folk': (_Kind.genre, 'folk'),
  'indie': (_Kind.genre, 'indie'),
  'inde': (_Kind.genre, 'indie'),
  'lo-fi': (_Kind.genre, 'lofi'),
  'lofi': (_Kind.genre, 'lofi'),
  'lo fi': (_Kind.genre, 'lofi'),
  'ambient': (_Kind.genre, 'ambient'),
  'k-pop': (_Kind.genre, 'k-pop'),
  'kpop': (_Kind.genre, 'k-pop'),
  'k pop': (_Kind.genre, 'k-pop'),
  'j-pop': (_Kind.genre, 'j-pop'),
  'jpop': (_Kind.genre, 'j-pop'),
  'j pop': (_Kind.genre, 'j-pop'),
  'j-rock': (_Kind.genre, 'j-rock'),
  'city pop': (_Kind.genre, 'city pop'),
  'anime': (_Kind.genre, 'anime'),
  'reggaeton': (_Kind.genre, 'reggaeton'),
  'salsa': (_Kind.genre, 'salsa'),
  'bossa nova': (_Kind.genre, 'bossa nova'),
  'afro': (_Kind.genre, 'afrobeats'),
  'afrobeat': (_Kind.genre, 'afrobeats'),
  'afrobeats': (_Kind.genre, 'afrobeats'),
  'gospel': (_Kind.genre, 'gospel'),
  'variete': (_Kind.genre, 'variété française'),
  'variete francaise': (_Kind.genre, 'variété française'),
  'chanson francaise': (_Kind.genre, 'chanson française'),
  'zouk': (_Kind.genre, 'zouk'),
  'synthwave': (_Kind.genre, 'synthwave'),
  'new wave': (_Kind.genre, 'new wave'),
  'film': (_Kind.genre, 'soundtrack'),
  'films': (_Kind.genre, 'soundtrack'),
  'bande originale': (_Kind.genre, 'soundtrack'),
  'soundtrack': (_Kind.genre, 'soundtrack'),
  'jeux video': (_Kind.genre, 'video game music'),
  'jeu video': (_Kind.genre, 'video game music'),
  'video game': (_Kind.genre, 'video game music'),
  'gaming': (_Kind.genre, 'video game music'),
  'monde': (_Kind.genre, 'world music'),
  'world': (_Kind.genre, 'world music'),
  // Moods and moments.
  'chill': (_Kind.mood, 'chill'),
  'chill out': (_Kind.mood, 'chill'),
  'detente': (_Kind.mood, 'chill'),
  'relax': (_Kind.mood, 'chill'),
  'relaxant': (_Kind.mood, 'chill'),
  'relaxante': (_Kind.mood, 'chill'),
  'relaxing': (_Kind.mood, 'chill'),
  'calme': (_Kind.mood, 'calm'),
  'calm': (_Kind.mood, 'calm'),
  'doux': (_Kind.mood, 'soft'),
  'douce': (_Kind.mood, 'soft'),
  'triste': (_Kind.mood, 'sad'),
  'tristes': (_Kind.mood, 'sad'),
  'sad': (_Kind.mood, 'sad'),
  'melancolique': (_Kind.mood, 'melancholic'),
  'melancholic': (_Kind.mood, 'melancholic'),
  'joyeux': (_Kind.mood, 'happy'),
  'joyeuse': (_Kind.mood, 'happy'),
  'joyeuses': (_Kind.mood, 'happy'),
  'gai': (_Kind.mood, 'happy'),
  'happy': (_Kind.mood, 'happy'),
  'bonne humeur': (_Kind.mood, 'feel good'),
  'feel good': (_Kind.mood, 'feel good'),
  'energique': (_Kind.mood, 'energetic'),
  'energiques': (_Kind.mood, 'energetic'),
  'energie': (_Kind.mood, 'energetic'),
  'energetic': (_Kind.mood, 'energetic'),
  'pechu': (_Kind.mood, 'energetic'),
  'motivation': (_Kind.mood, 'motivation'),
  'motivant': (_Kind.mood, 'motivation'),
  'sport': (_Kind.mood, 'workout'),
  'courir': (_Kind.mood, 'running'),
  'course': (_Kind.mood, 'running'),
  'running': (_Kind.mood, 'running'),
  'run': (_Kind.mood, 'running'),
  'jogging': (_Kind.mood, 'running'),
  'workout': (_Kind.mood, 'workout'),
  'muscu': (_Kind.mood, 'workout'),
  'musculation': (_Kind.mood, 'workout'),
  'gym': (_Kind.mood, 'workout'),
  'travail': (_Kind.mood, 'focus'),
  'travailler': (_Kind.mood, 'focus'),
  'bosser': (_Kind.mood, 'focus'),
  'concentration': (_Kind.mood, 'focus'),
  'concentrer': (_Kind.mood, 'focus'),
  'etudier': (_Kind.mood, 'study'),
  'reviser': (_Kind.mood, 'study'),
  'study': (_Kind.mood, 'study'),
  'studying': (_Kind.mood, 'study'),
  'focus': (_Kind.mood, 'focus'),
  'work': (_Kind.mood, 'focus'),
  'working': (_Kind.mood, 'focus'),
  'soiree': (_Kind.mood, 'party'),
  'fete': (_Kind.mood, 'party'),
  'party': (_Kind.mood, 'party'),
  'danser': (_Kind.mood, 'dance'),
  'dance': (_Kind.mood, 'dance'),
  'dancing': (_Kind.mood, 'dance'),
  'dormir': (_Kind.mood, 'sleep'),
  'sommeil': (_Kind.mood, 'sleep'),
  'endormir': (_Kind.mood, 'sleep'),
  'sleep': (_Kind.mood, 'sleep'),
  'sleeping': (_Kind.mood, 'sleep'),
  'romantique': (_Kind.mood, 'romantic'),
  'romantic': (_Kind.mood, 'romantic'),
  'amour': (_Kind.mood, 'love'),
  'love': (_Kind.mood, 'love'),
  'voiture': (_Kind.mood, 'driving'),
  'conduire': (_Kind.mood, 'driving'),
  'road trip': (_Kind.mood, 'road trip'),
  'driving': (_Kind.mood, 'driving'),
  'meditation': (_Kind.mood, 'meditation'),
  'mediter': (_Kind.mood, 'meditation'),
  'yoga': (_Kind.mood, 'yoga'),
  'matin': (_Kind.mood, 'morning'),
  'morning': (_Kind.mood, 'morning'),
  'pluie': (_Kind.mood, 'rainy day'),
  'rainy': (_Kind.mood, 'rainy day'),
  'ete': (_Kind.mood, 'summer'),
  'summer': (_Kind.mood, 'summer'),
  'noel': (_Kind.mood, 'christmas'),
  'christmas': (_Kind.mood, 'christmas'),
  'cuisiner': (_Kind.mood, 'cooking'),
  'cuisine': (_Kind.mood, 'cooking'),
  'cooking': (_Kind.mood, 'cooking'),
  'epique': (_Kind.mood, 'epic'),
  'epic': (_Kind.mood, 'epic'),
  'nostalgique': (_Kind.mood, 'nostalgic'),
  'nostalgie': (_Kind.mood, 'nostalgic'),
  'nostalgic': (_Kind.mood, 'nostalgic'),
  'instrumental': (_Kind.mood, 'instrumental'),
  'instrumentale': (_Kind.mood, 'instrumental'),
  'instrumentaux': (_Kind.mood, 'instrumental'),
  // Languages and countries.
  'japonais': (_Kind.language, 'japanese'),
  'japonaise': (_Kind.language, 'japanese'),
  'japon': (_Kind.language, 'japanese'),
  'japanese': (_Kind.language, 'japanese'),
  'francais': (_Kind.language, 'french'),
  'francaise': (_Kind.language, 'french'),
  'francaises': (_Kind.language, 'french'),
  'france': (_Kind.language, 'french'),
  'french': (_Kind.language, 'french'),
  'quebecois': (_Kind.language, 'québécois'),
  'anglais': (_Kind.language, 'english'),
  'english': (_Kind.language, 'english'),
  'americain': (_Kind.language, 'american'),
  'american': (_Kind.language, 'american'),
  'britannique': (_Kind.language, 'british'),
  'british': (_Kind.language, 'british'),
  'espagnol': (_Kind.language, 'spanish'),
  'espagnole': (_Kind.language, 'spanish'),
  'spanish': (_Kind.language, 'spanish'),
  'latino': (_Kind.language, 'latin'),
  'latin': (_Kind.language, 'latin'),
  'coreen': (_Kind.language, 'korean'),
  'coreenne': (_Kind.language, 'korean'),
  'korean': (_Kind.language, 'korean'),
  'chinois': (_Kind.language, 'chinese'),
  'chinese': (_Kind.language, 'chinese'),
  'italien': (_Kind.language, 'italian'),
  'italienne': (_Kind.language, 'italian'),
  'italian': (_Kind.language, 'italian'),
  'allemand': (_Kind.language, 'german'),
  'allemande': (_Kind.language, 'german'),
  'german': (_Kind.language, 'german'),
  'portugais': (_Kind.language, 'portuguese'),
  'portuguese': (_Kind.language, 'portuguese'),
  'bresilien': (_Kind.language, 'brazilian'),
  'bresilienne': (_Kind.language, 'brazilian'),
  'brazilian': (_Kind.language, 'brazilian'),
  'arabe': (_Kind.language, 'arabic'),
  'arabic': (_Kind.language, 'arabic'),
  'africain': (_Kind.language, 'african'),
  'africaine': (_Kind.language, 'african'),
  'african': (_Kind.language, 'african'),
  'indien': (_Kind.language, 'indian'),
  'indienne': (_Kind.language, 'indian'),
  'indian': (_Kind.language, 'indian'),
  'bollywood': (_Kind.language, 'bollywood'),
  'turc': (_Kind.language, 'turkish'),
  'turkish': (_Kind.language, 'turkish'),
  'russe': (_Kind.language, 'russian'),
  'russian': (_Kind.language, 'russian'),
  'grec': (_Kind.language, 'greek'),
  'greek': (_Kind.language, 'greek'),
  'irlandais': (_Kind.language, 'irish'),
  'irish': (_Kind.language, 'irish'),
  // Versions.
  'live': (_Kind.live, 'live'),
  'en concert': (_Kind.live, 'live'),
  'concert': (_Kind.live, 'live'),
  'cover': (_Kind.cover, 'cover'),
  'covers': (_Kind.cover, 'cover'),
  'reprise': (_Kind.cover, 'cover'),
  'reprises': (_Kind.cover, 'cover'),
};

/// Longest phrase of [_vocabulary], in words.
const _maxPhraseWords = 3;

/// « mes titres », "my library"...
const _libraryPhrases = {
  'mes titres',
  'mes titres aimes',
  'mes chansons',
  'mes morceaux',
  'ma musique',
  'ma bibliotheque',
  'ma biblio',
  'mes favoris',
  'mes likes',
  'mes playlists',
  'my library',
  'my songs',
  'my music',
  'my tracks',
  'my favorites',
  'my favourites',
  'my likes',
  'my liked songs',
};

const _numberWords = {
  'un': 1,
  'une': 1,
  'a': 1,
  'an': 1,
  'one': 1,
  'deux': 2,
  'two': 2,
  'trois': 3,
  'three': 3,
  'quatre': 4,
  'four': 4,
  'cinq': 5,
  'five': 5,
  'six': 6,
  'sept': 7,
  'seven': 7,
  'huit': 8,
  'eight': 8,
  'neuf': 9,
  'nine': 9,
  'dix': 10,
  'ten': 10,
  'douze': 12,
  'twelve': 12,
  'quinze': 15,
  'fifteen': 15,
  'vingt': 20,
  'twenty': 20,
  'trente': 30,
  'thirty': 30,
  'quarante': 40,
  'forty': 40,
  'cinquante': 50,
  'fifty': 50,
  'soixante': 60,
  'sixty': 60,
  'cent': 100,
  'hundred': 100,
};

const _songUnits = {
  'titre',
  'titres',
  'chanson',
  'chansons',
  'morceau',
  'morceaux',
  'son',
  'sons',
  'song',
  'songs',
  'track',
  'tracks',
};
const _hourUnits = {'h', 'heure', 'heures', 'hour', 'hours', 'hr', 'hrs'};
const _minuteUnits = {'min', 'mins', 'minute', 'minutes', 'mn'};

const _decadeWords = {
  'fifties': 1950,
  'sixties': 1960,
  'seventies': 1970,
  'eighties': 1980,
  'nineties': 1990,
};

/// Words that end an artist's name.
const _stopWords = {
  'pour',
  'for',
  'avec',
  'with',
  'en',
  'in',
  'des',
  'des annees',
  'pendant',
  'during',
  'sur',
  'on',
  'mais',
  'but',
  'sans',
  'without',
  'qui',
  'that',
  'quand',
  'when',
  'a',
  'au',
  'aux',
  'to',
};

/// Words that are neither kept for the search nor an artist.
const _fillers = {
  'de',
  'du',
  'des',
  'd',
  'le',
  'la',
  'les',
  'l',
  'un',
  'une',
  'et',
  'ou',
  'pour',
  'avec',
  'en',
  'a',
  'au',
  'aux',
  'mes',
  'ma',
  'mon',
  'moi',
  'je',
  'veux',
  'voudrais',
  'aimerais',
  'quelque',
  'chose',
  'truc',
  'trucs',
  'genre',
  'style',
  'ambiance',
  'vibe',
  'vibes',
  'musique',
  'musiques',
  'music',
  'playlist',
  'mix',
  'titres',
  'titre',
  'chansons',
  'chanson',
  'morceaux',
  'morceau',
  'sons',
  'son',
  'songs',
  'song',
  'tracks',
  'track',
  'annees',
  'annee',
  'the',
  'of',
  'and',
  'or',
  'for',
  'with',
  'in',
  'some',
  'my',
  'me',
  'i',
  'want',
  'like',
  'comme',
  'by',
  'par',
  'from',
  'to',
  'tres',
  'very',
  'bien',
  'good',
  'bon',
  'bonne',
  'best',
  'meilleurs',
  'meilleures',
  'meilleur',
  'top',
  'quoi',
  'tout',
  'tous',
  'toutes',
  'plus',
  'peu',
  'environ',
  'about',
  'around',
  'pendant',
  'during',
  'sur',
  'on',
  'qui',
  'that',
  'when',
  'quand',
  'faire',
  'fait',
  'ecouter',
  'listen',
  'old',
  'vieux',
  'vieilles',
  'nouveaux',
  'new',
  'durant',
  'demi',
  'half',
  'et demie',
};

class _Token {
  _Token(this.raw, this.key);

  final String raw;
  final String key;
  bool used = false;

  /// A comma, a full stop: ends an artist's name.
  bool get isBreak => key == ',';
}

final _splitter = RegExp(r'[\s/|+!?;:"«»()\[\]{}…]+');
final _elision = RegExp(r"^(?:l|d|j|qu|m|t|s|n|c)'(.+)$");

List<_Token> _tokenize(String phrase) {
  final tokens = <_Token>[];
  final text = phrase.replaceAll('’', "'").replaceAll('‘', "'");
  for (var part in text.split(_splitter)) {
    // "rock," "80s." → the word, then a break.
    var trailingBreak = false;
    while (part.isNotEmpty && (part.endsWith(',') || part.endsWith('.'))) {
      part = part.substring(0, part.length - 1);
      trailingBreak = true;
    }
    while (part.startsWith(',') || part.startsWith('.')) {
      part = part.substring(1);
    }
    if (part.isNotEmpty) {
      var key = foldText(part);
      var raw = part;
      final elided = _elision.firstMatch(key);
      if (elided != null) {
        // « d'Adele » → « de Adele »; « l'amour » → « amour ».
        if (key.startsWith('d')) tokens.add(_Token('de', 'de'));
        final cut = part.indexOf("'") + 1;
        raw = part.substring(cut);
        key = elided.group(1)!;
      }
      tokens.add(_Token(raw, key));
    }
    if (trailingBreak) tokens.add(_Token(',', ','));
  }
  return tokens;
}

int? _number(String key) => int.tryParse(key) ?? _numberWords[key];

final _compactHours = RegExp(r'^(\d{1,2})h(\d{1,2})?$');
final _compactMinutes = RegExp(r'^(\d{1,3})(?:min|mins|mn)$');
final _decadeToken = RegExp(r"^(\d{2}|\d{4})'?s$");

/// Reads [phrase]. Never throws: with nothing recognised, [PhraseRequest]
/// holds the words for a plain search.
PhraseRequest parsePlaylistPhrase(String phrase) {
  final text = phrase.trim();
  final tokens = _tokenize(text.length > 300 ? text.substring(0, 300) : text);
  int? count;
  int? minutes;
  int? decade;
  int? year;
  final genres = <String>[];
  final moods = <String>[];
  String? language;
  final similar = <String>[];
  final byArtists = <String>[];
  var library = false;
  var live = false;
  var covers = false;
  final labels = <String, String>{};

  String keyAt(int i) => i < tokens.length ? tokens[i].key : '';
  String phraseAt(int i, int n) =>
      [for (var k = i; k < i + n && k < tokens.length; k++) tokens[k].key]
          .join(' ');
  bool isVocabAt(int i) {
    for (var n = 1; n <= _maxPhraseWords; n++) {
      if (_vocabulary.containsKey(phraseAt(i, n))) return true;
    }
    return false;
  }

  void use(int i, int n) {
    for (var k = i; k < i + n && k < tokens.length; k++) {
      tokens[k].used = true;
    }
  }

  // « ma bibliothèque », "my songs".
  for (var i = 0; i < tokens.length; i++) {
    for (final n in [3, 2]) {
      if (_libraryPhrases.contains(phraseAt(i, n))) {
        library = true;
        use(i, n);
        break;
      }
    }
  }

  // Length: « 20 titres », « 1 heure », « 1h30 », « 45 min », « une
  // demi-heure », "half an hour".
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i].used) continue;
    final key = tokens[i].key;
    final hours = _compactHours.firstMatch(key);
    if (hours != null) {
      minutes =
          int.parse(hours.group(1)!) * 60 +
          (hours.group(2) == null ? 0 : int.parse(hours.group(2)!));
      use(i, 1);
      continue;
    }
    final mins = _compactMinutes.firstMatch(key);
    if (mins != null) {
      minutes = int.parse(mins.group(1)!);
      use(i, 1);
      continue;
    }
    if (key == 'demi-heure' ||
        (key == 'demi' && keyAt(i + 1) == 'heure') ||
        (key == 'half' && keyAt(i + 1) == 'an' && keyAt(i + 2) == 'hour')) {
      minutes = 30;
      final n = key == 'demi-heure' ? 1 : (key == 'demi' ? 2 : 3);
      use(i, n);
      if (i > 0 && (keyAt(i - 1) == 'une' || keyAt(i - 1) == 'a')) {
        use(i - 1, 1);
      }
      continue;
    }
    final value = _number(key);
    if (value == null || value <= 0) continue;
    final unit = keyAt(i + 1);
    if (_songUnits.contains(unit)) {
      count = value;
      use(i, 2);
    } else if (_hourUnits.contains(unit)) {
      var total = value * 60;
      var n = 2;
      // « 1 heure 30 », « 2 h et demie », "1 hour and a half".
      final next = _number(keyAt(i + 2));
      if (next != null && next < 60 && !_songUnits.contains(keyAt(i + 3))) {
        total += next;
        n = _minuteUnits.contains(keyAt(i + 3)) ? 4 : 3;
      } else if ((keyAt(i + 2) == 'et' && keyAt(i + 3) == 'demie') ||
          (keyAt(i + 2) == 'and' &&
              keyAt(i + 3) == 'a' &&
              keyAt(i + 4) == 'half')) {
        total += 30;
        n = keyAt(i + 2) == 'et' ? 4 : 5;
      }
      minutes = total;
      use(i, n);
    } else if (_minuteUnits.contains(unit)) {
      minutes = value;
      use(i, 2);
    }
  }

  // Era: « années 80 », « années 1980 », "80s", "90's", "the eighties",
  // « de 2015 ».
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i].used) continue;
    final key = tokens[i].key;
    if ((key == 'annees' || key == 'annee') && i + 1 < tokens.length) {
      final d = _decadeOf(keyAt(i + 1));
      if (d != null) {
        decade = d;
        use(i, 2);
        continue;
      }
    }
    final match = _decadeToken.firstMatch(key);
    if (match != null) {
      final d = _decadeOf(match.group(1)!);
      if (d != null) {
        decade = d;
        use(i, 1);
        continue;
      }
    }
    if (_decadeWords.containsKey(key)) {
      decade = _decadeWords[key];
      use(i, 1);
      continue;
    }
    final asYear = int.tryParse(key);
    if (key.length == 4 && asYear != null && asYear >= 1950 && asYear <= 2039) {
      year = asYear;
      use(i, 1);
    }
  }

  // Artists: « comme X », "like X", « du X », "by X".
  for (var i = 0; i < tokens.length - 1; i++) {
    final key = tokens[i].key;
    final isSimilar =
        key == 'comme' ||
        key == 'like' ||
        (key == 'style' && keyAt(i + 1) != 'de') ||
        (key == 'de' && i > 0 && keyAt(i - 1) == 'style');
    final isBy = key == 'du' || key == 'de' || key == 'by' || key == 'par';
    if (!isSimilar && !isBy) continue;
    // « du rock », "by the sea"... : a genre or a mood is not a name.
    if (i + 1 < tokens.length &&
        isVocabAt(i + 1) &&
        (isBy || !_startsUpper(tokens[i + 1].raw))) {
      continue;
    }
    final name = <String>[];
    var k = i + 1;
    // « comme les Beatles », "like the Beatles": the article stays.
    while (k < tokens.length && name.length < 5) {
      final t = tokens[k];
      final upper = _startsUpper(t.raw);
      if (t.used || t.isBreak) break;
      if (_stopWords.contains(t.key) && !upper) break;
      if (int.tryParse(t.key) != null) break;
      // « comme Adele triste »: a lower-case genre or mood ends the name,
      // « Daft Punk » keeps its capital.
      if (name.isNotEmpty && !upper && isVocabAt(k)) break;
      if ((t.key == 'et' || t.key == 'and' || t.key == '&') &&
          !_startsUpper(keyAt(k + 1).isEmpty ? '' : tokens[k + 1].raw)) {
        break;
      }
      name.add(t.raw);
      k++;
    }
    // Only articles or filler words: not a name (« du coup »...).
    final meaningful = name
        .where((w) => !_fillers.contains(foldText(w)))
        .toList();
    if (meaningful.isEmpty) continue;
    // « de » before a lower-case word is not a name (« de quoi »).
    if (key == 'de' && !isSimilar && !_startsUpper(name.first)) continue;
    final artist = name.join(' ');
    (isSimilar ? similar : byArtists).add(artist);
    tokens[i].used = true;
    use(i + 1, name.length);
    i = k - 1;
  }

  // Genres, moods, languages, versions: longest phrases first.
  for (var n = _maxPhraseWords; n >= 1; n--) {
    for (var i = 0; i + n <= tokens.length; i++) {
      if (tokens.skip(i).take(n).any((t) => t.used)) continue;
      final entry = _vocabulary[phraseAt(i, n)];
      if (entry == null) continue;
      final (kind, word) = entry;
      labels.putIfAbsent(
        word,
        () => [for (final t in tokens.skip(i).take(n)) t.raw].join(' '),
      );
      switch (kind) {
        case _Kind.genre:
          if (!genres.contains(word)) genres.add(word);
        case _Kind.mood:
          if (!moods.contains(word)) moods.add(word);
        case _Kind.language:
          language ??= word;
        case _Kind.live:
          live = true;
        case _Kind.cover:
          covers = true;
      }
      use(i, n);
    }
  }

  final rest = [
    for (final t in tokens)
      if (!t.used &&
          !t.isBreak &&
          !_fillers.contains(t.key) &&
          t.key.length > 1)
        t.raw,
  ];

  return PhraseRequest(
    phrase: text,
    songCount: count?.clamp(1, phraseMaxSongs),
    minutes: minutes?.clamp(5, phraseMaxMinutes),
    decade: decade,
    year: decade == null ? year : null,
    genres: genres,
    moods: moods,
    language: language,
    similarTo: similar,
    byArtists: byArtists,
    libraryOnly: library,
    live: live,
    covers: covers,
    rest: rest,
    labels: labels,
  );
}

bool _startsUpper(String word) {
  if (word.isEmpty) return false;
  final first = word.substring(0, 1);
  return first != first.toLowerCase() || RegExp(r'^\d').hasMatch(word);
}

/// 1980 for "80", "1980", "1985"; null for anything else.
int? _decadeOf(String key) {
  final n = int.tryParse(key);
  if (n == null) return null;
  if (key.length == 2) return (n >= 30 ? 1900 : 2000) + n - n % 10;
  if (key.length == 4 && n >= 1900 && n <= 2039) return n - n % 10;
  return null;
}
