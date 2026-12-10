/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';

/// Strings of Breeze 2.3's statistics: « Récap du mois », « Vos écoutes »
/// of an artist and the Last.fm import. Kept out of upstream's ARB files;
/// English for languages not listed here.
class StatsStrings {
  const StatsStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static StatsStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static StatsStrings forLanguage(String code) => _all.containsKey(code)
      ? StatsStrings._(code, _all[code]!)
      : StatsStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String _n(String key, int n) {
    final one = language == 'fr' ? n < 2 : n == 1;
    return _t('$key${one ? 'One' : 'Many'}').replaceAll('{n}', '$n');
  }

  // Month recap.
  /// [month] is the month's name ("novembre", "November").
  String monthTitle(String month) {
    if (language == 'fr' && RegExp('^[aeiouyéèâîô]').hasMatch(month)) {
      return _t('monthTitleVowel').replaceAll('{month}', month);
    }
    return _t('monthTitle').replaceAll('{month}', month);
  }

  String get monthEntry => _t('monthEntry');
  String get monthEntryBody => _t('monthEntryBody');
  String get view => _t('view');
  String get hide => _t('hide');
  String partialSince(String date) =>
      _t('partialSince').replaceAll('{date}', date);
  String get running => _t('running');
  String get sinceVersion => _t('sinceVersion');
  String get minutesTitle => _t('minutesTitle');
  String change(int percent, String month) {
    final key = percent == 0 ? 'changeSame' : 'change';
    final sign = percent > 0 ? '+' : '−';
    return _t(key)
        .replaceAll('{p}', '$sign${percent.abs()}')
        .replaceAll('{month}', month);
  }

  String get topSongTitle => _t('topSongTitle');
  String plays(int n) => _n('plays', n);
  String get topSongsTitle => _t('topSongsTitle');
  String get topArtistsTitle => _t('topArtistsTitle');
  String get topAlbumTitle => _t('topAlbumTitle');
  String get momentTitle => _t('momentTitle');
  String busiestDay(String date) => _t('busiestDay').replaceAll('{date}', date);
  String partOfDay(String part) => _t('part_$part');
  String get discoveriesTitle => _t('discoveriesTitle');
  String newSongs(int n) => _n('newSongs', n);
  String newArtists(int n) => _n('newArtists', n);
  String get outroTitle => _t('outroTitle');
  String get statMinutes => _t('statMinutes');
  String get statSongs => _t('statSongs');
  String get statArtists => _t('statArtists');
  String get statTopSong => _t('statTopSong');
  String get notEnoughTitle => _t('notEnoughTitle');
  String get notEnoughBody => _t('notEnoughBody');
  String shareText(String month) =>
      _t('shareText').replaceAll('{month}', month);
  String minutes(int n) => _t('minutes').replaceAll('{n}', '$n');

  /// "3 h 20 min", "45 min".
  String duration(int seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return this.minutes(minutes);
    return _t('hoursMinutes')
        .replaceAll('{h}', '${minutes ~/ 60}')
        .replaceAll('{m}', '${minutes % 60}');
  }

  // Artist.
  String get yourListening => _t('yourListening');
  String firstHeard(String date) => _t('firstHeard').replaceAll('{date}', date);
  String rank(int n) => _t('rank').replaceAll('{n}', '$n');
  String rankShort(int n) => _t('rankShort').replaceAll('{n}', '$n');
  String get yourSongs => _t('yourSongs');
  String get perMonth => _t('perMonth');
  String get yourArtists => _t('yourArtists');
  String get yourArtistsBody => _t('yourArtistsBody');
  String get openArtist => _t('openArtist');
  String get timeLabel => _t('timeLabel');
  String get playsLabel => _t('playsLabel');
  String get rankLabel => _t('rankLabel');
  String get noArtists => _t('noArtists');

  // Last.fm import.
  String get importTitle => _t('importTitle');
  String get importDescription => _t('importDescription');
  String get userLabel => _t('userLabel');
  String get needKey => _t('needKey');
  String get keyLink => _t('keyLink');
  String get keySettings => _t('keySettings');
  String get start => _t('start');
  String get cancel => _t('cancel');
  String get stepArtists => _t('stepArtists');
  String get stepTracks => _t('stepTracks');
  String get stepLoved => _t('stepLoved');
  String done(int artists, int tracks, int loved) =>
      _t('done')
          .replaceAll('{a}', '$artists')
          .replaceAll('{t}', '$tracks')
          .replaceAll('{l}', '$loved');
  String get neverWrites => _t('neverWrites');
  String importedOn(String date, String user) =>
      _t('importedOn').replaceAll('{date}', date).replaceAll('{user}', user);
  String get remove => _t('remove');
  String get removeQuestion => _t('removeQuestion');
  String get removeBody => _t('removeBody');
  String get removed => _t('removed');
  String get createPlaylist => _t('createPlaylist');
  String get playlistName => _t('playlistName');
  String matching(int done, int total) =>
      _t('matching')
          .replaceAll('{done}', '$done')
          .replaceAll('{total}', '$total');
  String playlistCreated(int n) => _n('playlistCreated', n);
  String get unmatched => _t('unmatched');
  String get youtubeLimited => _t('youtubeLimited');
  String get errorUser => _t('errorUser');
  String get errorUserFormat => _t('errorUserFormat');
  String get errorKey => _t('errorKey');
  String get errorNetwork => _t('errorNetwork');
  String get errorRate => _t('errorRate');
  String get cancelled => _t('cancelled');
  String get noLoved => _t('noLoved');
  String get importedSource => _t('importedSource');

  static const _all = <String, Map<String, String>>{
    'en': {
      'monthTitle': 'Your {month}',
      'monthTitleVowel': 'Your {month}',
      'monthEntry': 'Month recap',
      'monthEntryBody': 'Your month in cards.',
      'view': 'View',
      'hide': 'Hide',
      'partialSince': 'Since {date}',
      'running': 'Month so far',
      'sinceVersion': 'Counted since version 2.3.',
      'minutesTitle': 'Minutes listened',
      'change': '{p}% vs {month}',
      'changeSame': 'As much as in {month}',
      'topSongTitle': 'Your #1 song',
      'playsOne': '{n} play',
      'playsMany': '{n} plays',
      'topSongsTitle': 'Your top songs',
      'topArtistsTitle': 'Your top artists',
      'topAlbumTitle': 'Album of the month',
      'momentTitle': 'Your moment',
      'busiestDay': 'Biggest day: {date}',
      'part_morning': 'Mostly in the morning',
      'part_afternoon': 'Mostly in the afternoon',
      'part_evening': 'Mostly in the evening',
      'part_night': 'Mostly at night',
      'discoveriesTitle': 'Discoveries',
      'newSongsOne': '{n} new song',
      'newSongsMany': '{n} new songs',
      'newArtistsOne': '{n} new artist',
      'newArtistsMany': '{n} new artists',
      'outroTitle': 'Your month in short',
      'statMinutes': 'minutes',
      'statSongs': 'songs',
      'statArtists': 'artists',
      'statTopSong': '#1 song',
      'notEnoughTitle': 'Not enough listening yet',
      'notEnoughBody': 'Play some music: the recap fills up as you listen.',
      'shareText': 'My {month} in music',
      'minutes': '{n} min',
      'hoursMinutes': '{h} h {m} min',
      'yourListening': 'Your listening',
      'firstHeard': 'First listened {date}',
      'rank': '#{n} of your artists',
      'rankShort': '#{n}',
      'yourSongs': 'Your songs',
      'perMonth': 'Plays per month',
      'yourArtists': 'Your artists',
      'yourArtistsBody': 'By listening time.',
      'openArtist': 'Open artist',
      'timeLabel': 'Time',
      'playsLabel': 'Plays',
      'rankLabel': 'Rank',
      'noArtists': 'No artists yet.',
      'importTitle': 'Import from Last.fm',
      'importDescription': 'Your Last.fm history seeds your tastes.',
      'userLabel': 'Last.fm username',
      'needKey':
          'A Last.fm API key is needed: create one, then add it in Scrobbling.',
      'keyLink': 'Create a key',
      'keySettings': 'Scrobbling',
      'start': 'Import',
      'cancel': 'Cancel',
      'stepArtists': 'Top artists…',
      'stepTracks': 'Top songs…',
      'stepLoved': 'Loved tracks…',
      'done': '{a} artists, {t} songs and {l} loved tracks imported.',
      'neverWrites': 'Read only: nothing is changed on Last.fm.',
      'importedOn': 'Imported on {date} ({user})',
      'remove': 'Remove import',
      'removeQuestion': 'Remove the Last.fm import?',
      'removeBody': 'Your tastes will no longer use it.',
      'removed': 'Import removed',
      'createPlaylist': 'Create a "Last.fm – Loved" playlist',
      'playlistName': 'Last.fm – Loved',
      'matching': 'Finding songs… {done}/{total}',
      'playlistCreatedOne': 'Playlist created: {n} song.',
      'playlistCreatedMany': 'Playlist created: {n} songs.',
      'unmatched': 'Not found',
      'youtubeLimited': 'YouTube is limiting searches. Try again later.',
      'errorUser': 'User not found.',
      'errorUserFormat': 'Not a valid username.',
      'errorKey': 'Last.fm refused the API key.',
      'errorNetwork': 'Last.fm is not answering.',
      'errorRate': 'Too many requests. Try again in a moment.',
      'cancelled': 'Import cancelled.',
      'noLoved': 'No loved tracks.',
      'importedSource': 'Last.fm',
    },
    'fr': {
      'monthTitle': 'Votre mois de {month}',
      'monthTitleVowel': "Votre mois d'{month}",
      'monthEntry': 'Récap du mois',
      'monthEntryBody': 'Votre mois en cartes.',
      'view': 'Voir',
      'hide': 'Masquer',
      'partialSince': 'Depuis le {date}',
      'running': 'Mois en cours',
      'sinceVersion': 'Comptés depuis la version 2.3.',
      'minutesTitle': 'Minutes écoutées',
      'change': '{p} % par rapport à {month}',
      'changeSame': "Autant qu'en {month}",
      'topSongTitle': 'Votre titre n° 1',
      'playsOne': '{n} écoute',
      'playsMany': '{n} écoutes',
      'topSongsTitle': 'Vos titres du mois',
      'topArtistsTitle': 'Vos artistes du mois',
      'topAlbumTitle': 'Album du mois',
      'momentTitle': 'Votre moment',
      'busiestDay': 'Grand jour : {date}',
      'part_morning': 'Plutôt le matin',
      'part_afternoon': "Plutôt l'après-midi",
      'part_evening': 'Plutôt le soir',
      'part_night': 'Plutôt la nuit',
      'discoveriesTitle': 'Découvertes',
      'newSongsOne': '{n} nouveau titre',
      'newSongsMany': '{n} nouveaux titres',
      'newArtistsOne': '{n} nouvel artiste',
      'newArtistsMany': '{n} nouveaux artistes',
      'outroTitle': 'Votre mois en bref',
      'statMinutes': 'minutes',
      'statSongs': 'titres',
      'statArtists': 'artistes',
      'statTopSong': 'titre n° 1',
      'notEnoughTitle': "Pas encore assez d'écoutes",
      'notEnoughBody': 'Écoutez de la musique : le récap se remplira.',
      'shareText': 'Mon mois de {month} en musique',
      'minutes': '{n} min',
      'hoursMinutes': '{h} h {m} min',
      'yourListening': 'Vos écoutes',
      'firstHeard': 'Première écoute le {date}',
      'rank': 'N° {n} de vos artistes',
      'rankShort': 'n° {n}',
      'yourSongs': 'Vos titres',
      'perMonth': 'Écoutes par mois',
      'yourArtists': 'Vos artistes',
      'yourArtistsBody': "Classés par temps d'écoute.",
      'openArtist': "Voir l'artiste",
      'timeLabel': 'Durée',
      'playsLabel': 'Écoutes',
      'rankLabel': 'Rang',
      'noArtists': "Pas encore d'artiste.",
      'importTitle': 'Importer depuis Last.fm',
      'importDescription': 'Votre historique Last.fm nourrit vos goûts.',
      'userLabel': "Nom d'utilisateur Last.fm",
      'needKey': 'Une clé API Last.fm est nécessaire : créez-la, puis ajoutez-la dans Scrobbling.',
      'keyLink': 'Créer une clé',
      'keySettings': 'Scrobbling',
      'start': 'Importer',
      'cancel': 'Annuler',
      'stepArtists': 'Artistes favoris…',
      'stepTracks': 'Titres favoris…',
      'stepLoved': 'Coups de cœur…',
      'done': '{a} artistes, {t} titres et {l} coups de cœur importés.',
      'neverWrites': 'Lecture seule : rien ne change sur Last.fm.',
      'importedOn': 'Importé le {date} ({user})',
      'remove': "Retirer l'import",
      'removeQuestion': "Retirer l'import Last.fm ?",
      'removeBody': "Vos goûts n'en tiendront plus compte.",
      'removed': 'Import retiré',
      'createPlaylist': 'Créer une playlist « Last.fm – Coups de cœur »',
      'playlistName': 'Last.fm – Coups de cœur',
      'matching': 'Recherche des titres… {done}/{total}',
      'playlistCreatedOne': 'Playlist créée : {n} titre.',
      'playlistCreatedMany': 'Playlist créée : {n} titres.',
      'unmatched': 'Non trouvés',
      'youtubeLimited': 'YouTube limite les recherches. Réessayez plus tard.',
      'errorUser': 'Utilisateur introuvable.',
      'errorUserFormat': "Nom d'utilisateur non valide.",
      'errorKey': 'Last.fm refuse la clé API.',
      'errorNetwork': 'Last.fm ne répond pas.',
      'errorRate': 'Trop de demandes. Réessayez dans un moment.',
      'cancelled': 'Import annulé.',
      'noLoved': 'Aucun coup de cœur.',
      'importedSource': 'Last.fm',
    },
  };
}
