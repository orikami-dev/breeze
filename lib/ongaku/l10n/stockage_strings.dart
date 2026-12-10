/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/storage/storage_breakdown.dart';

/// Strings of the Stockage page and its settings. Kept out of upstream's
/// ARB files; falls back to English for languages not listed here.
class StockageStrings {
  const StockageStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static StockageStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static StockageStrings forLanguage(String code) => _all.containsKey(code)
      ? StockageStrings._(code, _all[code]!)
      : StockageStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// [bytes] written for this language ("1,2 Go", "1.2 GB").
  String size(int bytes) => formatBytes(bytes, language: language);

  String get title => _t('title');
  String get entryDescription => _t('entryDescription');
  String get usedByApp => _t('usedByApp');
  String freeOf(int free, int total) =>
      _t('freeOf')
          .replaceAll('{free}', size(free))
          .replaceAll('{total}', size(total));
  String get measuring => _t('measuring');
  String get clear => _t('clear');
  String get nothingToClear => _t('nothingToClear');
  String freed(int bytes) => _t('freed').replaceAll('{size}', size(bytes));
  String get clearFailed => _t('clearFailed');

  String category(StorageCategory category) => _t('cat_${category.name}');
  String clearQuestion(StorageCategory category, {int songs = 0}) =>
      _t('ask_${category.name}').replaceAll('{count}', '$songs');

  String get groupCache => _t('groupCache');
  String get cacheMax => _t('cacheMax');
  String get cacheDescription => _t('cacheDescription');

  String get groupData => _t('groupData');
  String get dataSaver => _t('dataSaver');
  String get dataSaverDescription => _t('dataSaverDescription');
  String get qualityWifi => _t('qualityWifi');
  String get qualityMobile => _t('qualityMobile');
  String get qualityDownload => _t('qualityDownload');
  String get sameAsWifi => _t('sameAsWifi');
  String get onMobileData => _t('onMobileData');
  String get onWifi => _t('onWifi');

  String get groupDownloads => _t('groupDownloads');
  String get location => _t('location');
  String get internalStorage => _t('internalStorage');
  String get sdCard => _t('sdCard');
  String moveQuestion(String place) =>
      _t('moveQuestion').replaceAll('{place}', place);
  String get move => _t('move');
  String get moving => _t('moving');
  String moved(int count) => _t('moved').replaceAll('{count}', '$count');
  String get moveBusy => _t('moveBusy');
  String get moveNoSpace => _t('moveNoSpace');
  String get moveFailed => _t('moveFailed');
  String moveSomeFailed(int count) =>
      _t('moveSomeFailed').replaceAll('{count}', '$count');
  String get smartDownloads => _t('smartDownloads');
  String get smartDownloadsDescription => _t('smartDownloadsDescription');
  String waiting(int count) => _t('waiting').replaceAll('{count}', '$count');

  String get groupArtwork => _t('groupArtwork');
  String get clipCovers => _t('clipCovers');
  String get clipCoversDescription => _t('clipCoversDescription');

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Storage',
      'entryDescription': 'Cache, downloads, quality',
      'usedByApp': 'Used by Breeze',
      'freeOf': '{free} free of {total}',
      'measuring': 'Measuring…',
      'clear': 'Clear',
      'nothingToClear': 'Nothing to clear',
      'freed': '{size} freed',
      'clearFailed': 'Could not clear',
      'cat_listenCache': 'Listening cache',
      'cat_downloads': 'Downloads',
      'cat_artwork': 'Artwork',
      'cat_lyrics': 'Lyrics',
      'cat_other': 'Other',
      'ask_listenCache': 'Cached songs will be deleted and stream again.',
      'ask_downloads': 'All downloaded songs ({count}) will be deleted.',
      'ask_artwork': 'Artwork will reload when shown.',
      'ask_lyrics': 'Saved lyrics will be deleted.',
      'ask_other': 'Temporary data will be deleted.',
      'groupCache': 'Listening cache',
      'cacheMax': 'Max cache size',
      'cacheDescription': 'Keeps songs heard on Wi-Fi for offline play.',
      'groupData': 'Data and quality',
      'dataSaver': 'Save data',
      'dataSaverDescription':
          'On mobile data: lower quality, no clips, no HD artwork.',
      'qualityWifi': 'Wi-Fi quality',
      'qualityMobile': 'Mobile data quality',
      'qualityDownload': 'Download quality',
      'sameAsWifi': 'Same as on Wi-Fi',
      'onMobileData': 'On mobile data now',
      'onWifi': 'On Wi-Fi now',
      'groupDownloads': 'Downloads',
      'location': 'Location',
      'internalStorage': 'Internal storage',
      'sdCard': 'SD card',
      'moveQuestion': 'Move downloads to {place}?',
      'move': 'Move',
      'moving': 'Moving downloads…',
      'moved': '{count} files moved',
      'moveBusy': 'Wait for downloads to finish.',
      'moveNoSpace': 'Not enough space.',
      'moveFailed': 'Couldn’t move downloads.',
      'moveSomeFailed': '{count} files not moved',
      'smartDownloads': 'Smart downloads',
      'smartDownloadsDescription':
          'Liked songs and your top 50, on Wi-Fi, within the cache limit.',
      'waiting': '{count} waiting',
      'groupArtwork': 'Artwork',
      'clipCovers': 'Video covers',
      'clipCoversDescription':
          'Fetched from iTunes and MusicBrainz (sends artist and title).',
    },
    'fr': {
      'title': 'Stockage',
      'entryDescription': 'Cache, téléchargements, qualité',
      'usedByApp': 'Utilisé par Breeze',
      'freeOf': '{free} libres sur {total}',
      'measuring': 'Calcul…',
      'clear': 'Vider',
      'nothingToClear': 'Rien à vider',
      'freed': '{size} libérés',
      'clearFailed': 'Impossible de vider',
      'cat_listenCache': 'Cache d’écoute',
      'cat_downloads': 'Téléchargements',
      'cat_artwork': 'Pochettes',
      'cat_lyrics': 'Paroles',
      'cat_other': 'Autres',
      'ask_listenCache':
          'Les titres en cache seront supprimés et relus en ligne.',
      'ask_downloads':
          'Tous les titres téléchargés ({count}) seront supprimés.',
      'ask_artwork': 'Les pochettes seront rechargées à l’affichage.',
      'ask_lyrics': 'Les paroles enregistrées seront supprimées.',
      'ask_other': 'Les données temporaires seront supprimées.',
      'groupCache': 'Cache d’écoute',
      'cacheMax': 'Taille max. du cache',
      'cacheDescription':
          'Garde les titres écoutés en Wi-Fi pour l\'écoute hors ligne.',
      'groupData': 'Données et qualité',
      'dataSaver': 'Économiser les données',
      'dataSaverDescription':
          'Sur données mobiles : qualité réduite, sans clips ni pochettes HD.',
      'qualityWifi': 'Qualité en Wi-Fi',
      'qualityMobile': 'Qualité sur données mobiles',
      'qualityDownload': 'Qualité des téléchargements',
      'sameAsWifi': 'Comme en Wi-Fi',
      'onMobileData': 'Sur données mobiles',
      'onWifi': 'En Wi-Fi',
      'groupDownloads': 'Téléchargements',
      'location': 'Emplacement',
      'internalStorage': 'Mémoire interne',
      'sdCard': 'Carte SD',
      'moveQuestion': 'Déplacer les téléchargements vers : {place} ?',
      'move': 'Déplacer',
      'moving': 'Déplacement…',
      'moved': '{count} fichiers déplacés',
      'moveBusy': 'Attendez la fin des téléchargements.',
      'moveNoSpace': 'Espace insuffisant.',
      'moveFailed': 'Déplacement impossible.',
      'moveSomeFailed': '{count} fichiers non déplacés',
      'smartDownloads': 'Téléchargements intelligents',
      'smartDownloadsDescription':
          'Titres favoris et top 50, en Wi-Fi, dans la limite du cache.',
      'waiting': '{count} en attente',
      'groupArtwork': 'Pochettes',
      'clipCovers': 'Pochettes des clips',
      'clipCoversDescription':
          'Via iTunes et MusicBrainz (envoie artiste et titre).',
    },
    'es': {
      'title': 'Almacenamiento',
      'entryDescription': 'Caché, descargas, calidad',
      'usedByApp': 'Usado por Breeze',
      'freeOf': '{free} libres de {total} en este teléfono',
      'measuring': 'Calculando…',
      'clear': 'Vaciar',
      'nothingToClear': 'Nada que vaciar',
      'freed': '{size} liberados',
      'clearFailed': 'No se pudo vaciar',
      'cat_listenCache': 'Caché de escucha',
      'cat_downloads': 'Descargas',
      'cat_artwork': 'Portadas',
      'cat_lyrics': 'Letras',
      'cat_other': 'Otros',
      'ask_listenCache':
          'Se borrarán las canciones guardadas tras escucharlas. Volverán a '
          'reproducirse en línea.',
      'ask_downloads':
          'Todas las canciones descargadas ({count}) se borrarán de este '
          'teléfono.',
      'ask_artwork': 'Las portadas se descargarán de nuevo al mostrarse.',
      'ask_lyrics': 'Las letras guardadas se borrarán y se buscarán de nuevo.',
      'ask_other':
          'Se borrarán los datos temporales (direcciones, búsquedas, listas).',
      'groupCache': 'Caché de escucha',
      'cacheMax': 'Tamaño máximo de la caché',
      'cacheDescription':
          'Las canciones escuchadas con Wi-Fi se guardan para volver a '
          'sonar sin red. Las menos escuchadas salen primero.',
      'groupData': 'Datos y calidad',
      'dataSaver': 'Ahorrar datos',
      'dataSaverDescription':
          'Con datos móviles: menor calidad, sin vídeos ni carátulas HD.',
      'qualityWifi': 'Calidad con Wi-Fi',
      'qualityMobile': 'Calidad con datos móviles',
      'qualityDownload': 'Calidad de las descargas',
      'sameAsWifi': 'Igual que con Wi-Fi',
      'onMobileData': 'Con datos móviles ahora',
      'onWifi': 'Con Wi-Fi ahora',
      'groupDownloads': 'Descargas',
      'location': 'Ubicación',
      'internalStorage': 'Memoria interna',
      'sdCard': 'Tarjeta SD',
      'moveQuestion': '¿Mover las canciones descargadas a {place}?',
      'move': 'Mover',
      'moving': 'Moviendo las descargas…',
      'moved': '{count} archivos movidos',
      'moveBusy': 'Espera a que terminen las descargas en curso.',
      'moveNoSpace': 'No hay espacio suficiente allí.',
      'moveFailed': 'No se pudieron mover las descargas.',
      'moveSomeFailed': '{count} archivos se quedaron donde estaban.',
      'smartDownloads': 'Descargas inteligentes',
      'smartDownloadsDescription':
          'Canciones que te gustan y tus 50 más escuchadas, solo con Wi-Fi, '
          'dentro del tamaño máximo de la caché.',
      'waiting': '{count} en espera',
      'groupArtwork': 'Portadas',
      'clipCovers': 'Portadas de álbum para los vídeos',
      'clipCoversDescription':
          'Busca la portada real en iTunes y luego en MusicBrainz (envía el '
          'artista y el título).',
    },
  };
}
