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
      'clipVideosDesc': "Tap a song's artwork to watch its video, ad-free.",
      'skipSegments': 'Skip non-music parts',
      'skipSegmentsDesc':
          'Skips sponsors, reminders and talk (via SponsorBlock).',
      'showVideo': 'Watch video',
      'showArtwork': 'Show artwork',
      'clipChip': 'Video',
      'exitFullScreen': 'Exit full screen',
      'fullScreen': 'Full screen',
      'close': 'Close',
      'videoUnavailable': 'No video for this song',
      'liveVideo': 'Live video',
      'liveVideoSearching': 'Finding live video…',
      'live': 'LIVE',
    },
    'fr': {
      'groupClips': 'Clips',
      'clipVideos': 'Clips vidéo',
      'clipVideosDesc': 'Touchez la pochette pour voir le clip, sans pubs.',
      'skipSegments': 'Sauter les passages hors musique',
      'skipSegmentsDesc':
          'Saute sponsors, rappels et blabla (via SponsorBlock).',
      'showVideo': 'Voir le clip',
      'showArtwork': 'Voir la pochette',
      'clipChip': 'Clip',
      'exitFullScreen': 'Quitter le plein écran',
      'fullScreen': 'Plein écran',
      'close': 'Fermer',
      'videoUnavailable': 'Pas de vidéo pour ce titre',
      'liveVideo': 'Vidéo en direct',
      'liveVideoSearching': 'Recherche de la vidéo…',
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
