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

/// Strings of the podcasts (Breeze 2.1). Kept out of upstream's ARB files;
/// falls back to English for languages not listed here.
class PodcastStrings {
  const PodcastStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static PodcastStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static PodcastStrings forLanguage(String code) => _all.containsKey(code)
      ? PodcastStrings._(code, _all[code]!)
      : PodcastStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get podcasts => _t('podcasts');
  String get newEpisodes => _t('newEpisodes');
  String get subscriptions => _t('subscriptions');
  String get popular => _t('popular');
  String get searchHint => _t('searchHint');
  String get addByLink => _t('addByLink');
  String get linkHint => _t('linkHint');
  String get add => _t('add');
  String get cancel => _t('cancel');
  String get subscribe => _t('subscribe');
  String get unsubscribe => _t('unsubscribe');
  String get subscribed => _t('subscribed');
  String get unsubscribed => _t('unsubscribed');
  String get episodes => _t('episodes');
  String get play => _t('play');
  String get resume => _t('resume');
  String get playNext => _t('playNext');
  String get addedToQueue => _t('addedToQueue');
  String get markPlayed => _t('markPlayed');
  String get markUnplayed => _t('markUnplayed');
  String get played => _t('played');
  String get download => _t('download');
  String get downloaded => _t('downloaded');
  String get removeDownload => _t('removeDownload');
  String get downloadFailed => _t('downloadFailed');
  String get cancelDownload => _t('cancelDownload');
  String get empty => _t('empty');
  String get emptyHint => _t('emptyHint');
  String get noNewEpisodes => _t('noNewEpisodes');
  String get notFeed => _t('notFeed');
  String get unreachable => _t('unreachable');
  String get busy => _t('busy');
  String get offline => _t('offline');
  String get noResults => _t('noResults');
  String get more => _t('more');
  String get less => _t('less');
  String get refresh => _t('refresh');
  String get feedCut => _t('feedCut');
  String get plainHttp => _t('plainHttp');
  String get back15 => _t('back15');
  String get forward30 => _t('forward30');
  String get today => _t('today');
  String get yesterday => _t('yesterday');
  String get noEpisodes => _t('noEpisodes');

  String minutesLeft(int minutes) =>
      _t('left').replaceAll('{time}', length(Duration(minutes: minutes)));

  String episodeCount(int count) => count == 1
      ? _t('oneEpisode')
      : _t('episodeCount').replaceAll('{count}', '$count');

  /// "45 min", "1 h 05".
  String length(Duration duration) {
    final minutes = (duration.inSeconds / 60).round();
    if (minutes < 60) return '${minutes < 1 ? 1 : minutes} min';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')}';
  }

  /// "Aujourd'hui", "Hier", "8 déc.", "8 déc. 2025".
  String date(DateTime date, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final local = date.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final start = DateTime(today.year, today.month, today.day);
    final diff = start.difference(day).inDays;
    if (diff == 0) return this.today;
    if (diff == 1) return yesterday;
    final months = _months[language] ?? _months['en']!;
    final month = months[local.month - 1];
    final base = language == 'en'
        ? '$month ${local.day}'
        : '${local.day} $month';
    return local.year == today.year ? base : '$base ${local.year}';
  }

  static const _months = {
    'en': [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ],
    'fr': [
      'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
      'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
    ],
  };

  static const _all = <String, Map<String, String>>{
    'en': {
      'podcasts': 'Podcasts',
      'newEpisodes': 'New Episodes',
      'subscriptions': 'Subscriptions',
      'popular': 'Popular',
      'searchHint': 'Search podcasts',
      'addByLink': 'Add by link',
      'linkHint': 'RSS feed link',
      'add': 'Add',
      'cancel': 'Cancel',
      'subscribe': 'Subscribe',
      'unsubscribe': 'Unsubscribe',
      'subscribed': 'Subscribed',
      'unsubscribed': 'Unsubscribed',
      'episodes': 'Episodes',
      'play': 'Play',
      'resume': 'Resume',
      'playNext': 'Play next',
      'addedToQueue': 'Added to the queue',
      'markPlayed': 'Mark as played',
      'markUnplayed': 'Mark as unplayed',
      'played': 'Played',
      'download': 'Download',
      'downloaded': 'Downloaded',
      'removeDownload': 'Remove download',
      'downloadFailed': 'Download failed',
      'cancelDownload': 'Stop download',
      'empty': 'No podcasts yet',
      'emptyHint': 'Search for a show or add its link.',
      'noNewEpisodes': 'No new episodes',
      'notFeed': 'This link is not a podcast.',
      'unreachable': 'Podcast out of reach. Try again later.',
      'busy': 'Too many searches. Wait a minute.',
      'offline': 'Not available offline.',
      'noResults': 'No podcasts found',
      'more': 'More',
      'less': 'Less',
      'refresh': 'Refresh',
      'feedCut': 'Older episodes are not shown.',
      'plainHttp': 'This feed is not secure (HTTP, no HTTPS).',
      'back15': 'Back 15 seconds',
      'forward30': 'Forward 30 seconds',
      'today': 'Today',
      'yesterday': 'Yesterday',
      'noEpisodes': 'No episodes',
      'left': '{time} left',
      'oneEpisode': '1 episode',
      'episodeCount': '{count} episodes',
    },
    'fr': {
      'podcasts': 'Podcasts',
      'newEpisodes': 'Nouveaux épisodes',
      'subscriptions': 'Abonnements',
      'popular': 'Populaires',
      'searchHint': 'Rechercher des podcasts',
      'addByLink': 'Ajouter par lien',
      'linkHint': 'Lien du flux RSS',
      'add': 'Ajouter',
      'cancel': 'Annuler',
      'subscribe': "S'abonner",
      'unsubscribe': 'Se désabonner',
      'subscribed': 'Abonnement ajouté',
      'unsubscribed': 'Abonnement retiré',
      'episodes': 'Épisodes',
      'play': 'Lire',
      'resume': 'Reprendre',
      'playNext': 'Lire à la suite',
      'addedToQueue': "Ajouté à la file d'attente",
      'markPlayed': 'Marquer comme écouté',
      'markUnplayed': 'Marquer comme non écouté',
      'played': 'Écouté',
      'download': 'Télécharger',
      'downloaded': 'Téléchargé',
      'removeDownload': 'Supprimer le téléchargement',
      'downloadFailed': 'Échec du téléchargement',
      'cancelDownload': 'Arrêter le téléchargement',
      'empty': 'Aucun podcast',
      'emptyHint': 'Recherchez une émission ou ajoutez son lien.',
      'noNewEpisodes': 'Aucun nouvel épisode',
      'notFeed': "Ce lien n'est pas un podcast.",
      'unreachable': 'Podcast injoignable. Réessayez plus tard.',
      'busy': 'Trop de recherches. Patientez une minute.',
      'offline': 'Indisponible hors ligne.',
      'noResults': 'Aucun podcast trouvé',
      'more': 'Plus',
      'less': 'Moins',
      'refresh': 'Actualiser',
      'feedCut': 'Les épisodes plus anciens ne sont pas affichés.',
      'plainHttp': 'Ce flux n\'est pas sécurisé (HTTP, sans HTTPS).',
      'back15': 'Reculer de 15 secondes',
      'forward30': 'Avancer de 30 secondes',
      'today': "Aujourd'hui",
      'yesterday': 'Hier',
      'noEpisodes': 'Aucun épisode',
      'left': 'Reste {time}',
      'oneEpisode': '1 épisode',
      'episodeCount': '{count} épisodes',
    },
  };
}
