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
      'usedByApp': 'Used by Lumora',
      'freeOf': '{free} free of {total} on this phone',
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
      'ask_listenCache':
          'Songs kept after listening will be deleted. They will stream '
          'again.',
      'ask_downloads':
          'All downloaded songs ({count}) will be removed from this phone.',
      'ask_artwork': 'Artwork will be downloaded again when shown.',
      'ask_lyrics': 'Saved lyrics will be deleted and looked up again.',
      'ask_other':
          'Temporary data (stream addresses, searches, playlists) will be '
          'deleted.',
      'groupCache': 'Listening cache',
      'cacheMax': 'Maximum cache size',
      'cacheDescription':
          'Songs heard on Wi-Fi are kept to play again without network. '
          'The least played leave first.',
      'groupData': 'Data and quality',
      'dataSaver': 'Data saver',
      'dataSaverDescription':
          'On mobile data: lower quality, next songs not loaded in advance.',
      'qualityWifi': 'Quality on Wi-Fi',
      'qualityMobile': 'Quality on mobile data',
      'qualityDownload': 'Download quality',
      'sameAsWifi': 'Same as on Wi-Fi',
      'onMobileData': 'On mobile data now',
      'onWifi': 'On Wi-Fi now',
      'groupDownloads': 'Downloads',
      'location': 'Location',
      'internalStorage': 'Internal storage',
      'sdCard': 'SD card',
      'moveQuestion': 'Move the downloaded songs to {place}?',
      'move': 'Move',
      'moving': 'Moving downloads…',
      'moved': '{count} files moved',
      'moveBusy': 'Wait until the current downloads finish.',
      'moveNoSpace': 'Not enough space there.',
      'moveFailed': 'The downloads could not be moved.',
      'moveSomeFailed': '{count} files stayed where they were.',
      'smartDownloads': 'Smart downloads',
      'smartDownloadsDescription':
          'Liked songs and your 50 most played, on Wi-Fi only, within the '
          'maximum cache size.',
      'waiting': '{count} waiting',
      'groupArtwork': 'Artwork',
      'clipCovers': 'Album covers for videos',
      'clipCoversDescription':
          'Looks up the real cover on iTunes, then MusicBrainz (sends the '
          'artist and title).',
    },
    'fr': {
      'title': 'Stockage',
      'entryDescription': 'Cache, téléchargements, qualité',
      'usedByApp': 'Utilisé par Lumora',
      'freeOf': '{free} libres sur {total} dans le téléphone',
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
          'Les titres gardés après écoute seront supprimés. Ils seront de '
          'nouveau lus en ligne.',
      'ask_downloads':
          'Tous les titres téléchargés ({count}) seront supprimés de ce '
          'téléphone.',
      'ask_artwork':
          'Les pochettes seront téléchargées de nouveau à '
          'l’affichage.',
      'ask_lyrics':
          'Les paroles gardées seront supprimées puis recherchées de nouveau.',
      'ask_other':
          'Les données temporaires (adresses de lecture, recherches, '
          'playlists) seront supprimées.',
      'groupCache': 'Cache d’écoute',
      'cacheMax': 'Taille maximale du cache',
      'cacheDescription':
          'Les titres écoutés en Wi-Fi sont gardés pour être rejoués sans '
          'réseau. Les moins écoutés partent en premier.',
      'groupData': 'Données et qualité',
      'dataSaver': 'Économie de données',
      'dataSaverDescription':
          'Sur données mobiles : qualité réduite, titres suivants non '
          'préchargés.',
      'qualityWifi': 'Qualité en Wi-Fi',
      'qualityMobile': 'Qualité sur données mobiles',
      'qualityDownload': 'Qualité des téléchargements',
      'sameAsWifi': 'Comme en Wi-Fi',
      'onMobileData': 'Sur données mobiles en ce moment',
      'onWifi': 'En Wi-Fi en ce moment',
      'groupDownloads': 'Téléchargements',
      'location': 'Emplacement',
      'internalStorage': 'Mémoire interne',
      'sdCard': 'Carte SD',
      'moveQuestion': 'Déplacer les titres téléchargés vers : {place} ?',
      'move': 'Déplacer',
      'moving': 'Déplacement des téléchargements…',
      'moved': '{count} fichiers déplacés',
      'moveBusy': 'Attendez la fin des téléchargements en cours.',
      'moveNoSpace': 'Pas assez d’espace à cet endroit.',
      'moveFailed': 'Les téléchargements n’ont pas pu être déplacés.',
      'moveSomeFailed': '{count} fichiers sont restés à leur place.',
      'smartDownloads': 'Téléchargements intelligents',
      'smartDownloadsDescription':
          'Titres aimés et vos 50 plus écoutés, en Wi-Fi uniquement, dans la '
          'limite de la taille maximale du cache.',
      'waiting': '{count} en attente',
      'groupArtwork': 'Pochettes',
      'clipCovers': 'Pochettes d’album pour les clips',
      'clipCoversDescription':
          'Cherche la vraie pochette sur iTunes, puis MusicBrainz (envoie '
          'l’artiste et le titre).',
    },
    'es': {
      'title': 'Almacenamiento',
      'entryDescription': 'Caché, descargas, calidad',
      'usedByApp': 'Usado por Lumora',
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
      'dataSaver': 'Ahorro de datos',
      'dataSaverDescription':
          'Con datos móviles: menor calidad, sin precargar las siguientes.',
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
