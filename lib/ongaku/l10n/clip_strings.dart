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

/// Strings of the clips (music videos) and of the radios' live video.
class ClipStrings {
  const ClipStrings._(this._values);

  final Map<String, String> _values;

  static ClipStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static ClipStrings forLanguage(String code) =>
      ClipStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get groupClips => _t('groupClips');
  String get clipVideos => _t('clipVideos');
  String get clipVideosDesc => _t('clipVideosDesc');
  String get skipSegments => _t('skipSegments');
  String get skipSegmentsDesc => _t('skipSegmentsDesc');
  String get showVideo => _t('showVideo');
  String get showArtwork => _t('showArtwork');
  String get clipChip => _t('clipChip');
  String get exitFullScreen => _t('exitFullScreen');
  String get fullScreen => _t('fullScreen');
  String get close => _t('close');
  String get videoUnavailable => _t('videoUnavailable');
  String get liveVideo => _t('liveVideo');
  String get liveVideoSearching => _t('liveVideoSearching');
  String get live => _t('live');

  static const _all = {
    'en': {
      'groupClips': 'Music videos',
      'clipVideos': 'Music videos',
      'clipVideosDesc':
          'Tap the artwork of a song that comes from a music video to watch '
          'it, without ads. It follows the music in the mini player, the '
          'player and full screen.',
      'skipSegments': 'Skip sponsors and non-music parts',
      'skipSegmentsDesc':
          'Sponsored parts, reminders and talk in music videos are skipped. '
          'Segments from SponsorBlock.',
      'showVideo': 'Watch the music video',
      'showArtwork': 'Show the artwork',
      'clipChip': 'Video',
      'exitFullScreen': 'Exit full screen',
      'fullScreen': 'Full screen',
      'close': 'Close',
      'videoUnavailable': 'Video unavailable for this song',
      'liveVideo': 'Live video',
      'liveVideoSearching': 'Looking for the live video…',
      'live': 'LIVE',
    },
    'fr': {
      'groupClips': 'Clips',
      'clipVideos': 'Clips vidéo',
      'clipVideosDesc':
          'Touchez la pochette d’un son tiré d’un clip pour le regarder, sans '
          'pubs. Il suit la musique dans le mini lecteur, le lecteur et en '
          'plein écran.',
      'skipSegments': 'Passer les sponsors et passages hors musique',
      'skipSegmentsDesc':
          'Passages sponsorisés, rappels d’abonnement et blabla des clips '
          'sont sautés. Segments fournis par SponsorBlock.',
      'showVideo': 'Regarder le clip',
      'showArtwork': 'Afficher la pochette',
      'clipChip': 'Clip',
      'exitFullScreen': 'Quitter le plein écran',
      'fullScreen': 'Plein écran',
      'close': 'Fermer',
      'videoUnavailable': 'Vidéo indisponible pour ce son',
      'liveVideo': 'Vidéo en direct',
      'liveVideoSearching': 'Recherche de la vidéo en direct…',
      'live': 'DIRECT',
    },
    'es': {
      'groupClips': 'Videoclips',
      'clipVideos': 'Videoclips',
      'clipVideosDesc':
          'Toca la portada de una canción que viene de un videoclip para '
          'verlo, sin anuncios. Sigue la música en el minirreproductor, el '
          'reproductor y a pantalla completa.',
      'skipSegments': 'Saltar patrocinios y partes sin música',
      'skipSegmentsDesc':
          'Se saltan las partes patrocinadas, recordatorios y charla de los '
          'videoclips. Segmentos de SponsorBlock.',
      'showVideo': 'Ver el videoclip',
      'showArtwork': 'Mostrar la portada',
      'clipChip': 'Vídeo',
      'exitFullScreen': 'Salir de pantalla completa',
      'fullScreen': 'Pantalla completa',
      'close': 'Cerrar',
      'videoUnavailable': 'Vídeo no disponible para esta canción',
      'liveVideo': 'Vídeo en directo',
      'liveVideoSearching': 'Buscando el vídeo en directo…',
      'live': 'DIRECTO',
    },
  };
}
