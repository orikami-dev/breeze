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
import 'package:musify/ongaku/storage/storage_breakdown.dart';

/// Strings of the « Optimiser » section of the Stockage page (Breeze 2.2).
/// Falls back to English for languages not listed here.
class OptimiserStrings {
  const OptimiserStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static OptimiserStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static OptimiserStrings forLanguage(String code) => _all.containsKey(code)
      ? OptimiserStrings._(code, _all[code]!)
      : OptimiserStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String size(int bytes) => formatBytes(bytes, language: language);

  String get group => _t('group');

  String get economy => _t('economy');
  String perHour(int bytes) => _t('perHour').replaceAll('{size}', size(bytes));

  String get freeUp => _t('freeUp');
  String get freeUpDescription => _t('freeUpDescription');
  String get duplicates => _t('duplicates');
  String get neverPlayed => _t('neverPlayed');
  String get notPlayed3Months => _t('notPlayed3Months');
  String get listenCache => _t('listenCache');
  String get artworkCache => _t('artworkCache');
  String songs(int count) =>
      _t(count == 1 ? 'song' : 'songs').replaceAll('{count}', '$count');
  String freeButton(int bytes) =>
      _t('freeButton').replaceAll('{size}', size(bytes));
  String get nothingToFree => _t('nothingToFree');
  String get looking => _t('looking');
  String freed(int bytes) => _t('freed').replaceAll('{size}', size(bytes));

  String get lighten => _t('lighten');
  String lightenDescription(int bytes) =>
      _t('lightenDescription').replaceAll('{size}', size(bytes));
  String get lightenNone => _t('lightenNone');
  String lightenProgress(int done, int total, int saved) =>
      _t('lightenProgress')
          .replaceAll('{done}', '$done')
          .replaceAll('{total}', '$total')
          .replaceAll('{size}', size(saved));
  String get lightenWaiting => _t('lightenWaiting');
  String lightenDone(int saved) =>
      _t('lightenDone').replaceAll('{size}', size(saved));
  String lightenQuestion(int count, int bytes) =>
      _t('lightenQuestion')
          .replaceAll('{count}', '$count')
          .replaceAll('{size}', size(bytes));
  String get lightenStart => _t('lightenStart');
  String get stop => _t('stop');

  String get cap => _t('cap');
  String get capDescription => _t('capDescription');
  String get off => _t('off');
  String get cleanupOff => _t('cleanupOff');
  String get custom => _t('custom');
  String get customCapTitle => _t('customCapTitle');
  String get customCapHint => _t('customCapHint');
  String get invalidCap => _t('invalidCap');
  String get ok => _t('ok');
  String get cancel => _t('cancel');

  String get cleanup => _t('cleanup');
  String get cleanupDescription => _t('cleanupDescription');
  String months(int count) =>
      _t(count == 1 ? 'month' : 'months').replaceAll('{count}', '$count');

  String removeTitle(int count, int bytes) =>
      _t('removeTitle')
          .replaceAll('{count}', '$count')
          .replaceAll('{size}', size(bytes));
  String get removeNote => _t('removeNote');
  String get removeAndTurnOn => _t('removeAndTurnOn');
  String andMore(int count) => _t('andMore').replaceAll('{count}', '$count');

  static const _all = <String, Map<String, String>>{
    'en': {
      'group': 'Optimise',
      'economy': 'Economy',
      'perHour': '≈ {size}/h',
      'freeUp': 'Free up space',
      'freeUpDescription': 'See what can go.',
      'duplicates': 'Duplicates',
      'neverPlayed': 'Never played',
      'notPlayed3Months': 'Not played for 3 months',
      'listenCache': 'Listening cache',
      'artworkCache': 'Artwork cache',
      'song': '{count} song',
      'songs': '{count} songs',
      'freeButton': 'Free {size}',
      'nothingToFree': 'Nothing to free.',
      'looking': 'Looking…',
      'freed': '{size} freed',
      'lighten': 'Lighten downloads',
      'lightenDescription': 'About {size} to gain, on Wi-Fi.',
      'lightenNone': 'Your downloads are already light.',
      'lightenProgress': '{done} of {total} · {size} saved',
      'lightenWaiting': 'Waiting for Wi-Fi',
      'lightenDone': '{size} saved',
      'lightenQuestion':
          'Download {count} songs again in Economy quality? About {size} '
          'saved. Wi-Fi only.',
      'lightenStart': 'Lighten',
      'stop': 'Stop',
      'cap': 'Downloads limit',
      'capDescription': 'Least played go first. Liked songs stay.',
      'off': 'Off',
      'cleanupOff': 'Off',
      'custom': 'Custom',
      'customCapTitle': 'Limit in GB',
      'customCapHint': 'For example 3',
      'invalidCap': 'Enter a size between 0.1 and 2,000 GB.',
      'ok': 'OK',
      'cancel': 'Cancel',
      'cleanup': 'Auto cleanup',
      'cleanupDescription': 'Removes unplayed downloads. Liked songs stay.',
      'month': '{count} month',
      'months': '{count} months',
      'removeTitle': '{count} downloads will be removed ({size})',
      'removeNote': 'Liked songs stay.',
      'removeAndTurnOn': 'Remove and turn on',
      'andMore': 'and {count} more',
    },
    'fr': {
      'group': 'Optimiser',
      'economy': 'Économe',
      'perHour': '≈ {size}/h',
      'freeUp': 'Libérer de la place',
      'freeUpDescription': 'Voir ce qui peut partir.',
      'duplicates': 'Doublons',
      'neverPlayed': 'Jamais écoutés',
      'notPlayed3Months': 'Pas écoutés depuis 3 mois',
      'listenCache': "Cache d'écoute",
      'artworkCache': 'Cache des pochettes',
      'song': '{count} titre',
      'songs': '{count} titres',
      'freeButton': 'Libérer {size}',
      'nothingToFree': 'Rien à libérer.',
      'looking': 'Recherche…',
      'freed': '{size} libérés',
      'lighten': 'Alléger les téléchargements',
      'lightenDescription': 'Environ {size} à gagner, en Wi-Fi.',
      'lightenNone': 'Vos téléchargements sont déjà légers.',
      'lightenProgress': '{done} sur {total} · {size} gagnés',
      'lightenWaiting': 'En attente du Wi-Fi',
      'lightenDone': '{size} gagnés',
      'lightenQuestion':
          'Retélécharger {count} titres en qualité Économe ? Environ {size} '
          'gagnés. En Wi-Fi uniquement.',
      'lightenStart': 'Alléger',
      'stop': 'Arrêter',
      'cap': 'Limite des téléchargements',
      'capDescription': 'Les moins écoutés partent d’abord. Favoris gardés.',
      'off': 'Désactivée',
      'cleanupOff': 'Désactivé',
      'custom': 'Personnalisée',
      'customCapTitle': 'Limite en Go',
      'customCapHint': 'Par exemple 3',
      'invalidCap': 'Indiquez une taille entre 0,1 et 2 000 Go.',
      'ok': 'OK',
      'cancel': 'Annuler',
      'cleanup': 'Nettoyage automatique',
      'cleanupDescription':
          'Retire les téléchargements non écoutés. Favoris gardés.',
      'month': '{count} mois',
      'months': '{count} mois',
      'removeTitle': '{count} téléchargements seront supprimés ({size})',
      'removeNote': 'Les favoris sont gardés.',
      'removeAndTurnOn': 'Supprimer et activer',
      'andMore': 'et {count} de plus',
    },
  };
}
