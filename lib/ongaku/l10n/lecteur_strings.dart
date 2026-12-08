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

/// Strings of the player, the queue, the sound settings and playback
/// errors (Ondéa 2.0). Same model as `OngakuStrings`: kept out of the ARB
/// files, English when a language is missing.
class LecteurStrings {
  const LecteurStrings._(this._values);

  final Map<String, String> _values;

  static LecteurStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  /// For places without a [BuildContext] (playback errors).
  static LecteurStrings forLanguage(String code) =>
      LecteurStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // Player
  String get lyrics => _t('lyrics');
  String get queue => _t('queue');
  String get audioOutput => _t('audioOutput');
  String get thisPhone => _t('thisPhone');
  String get sleepTimer => _t('sleepTimer');
  String sleepLeft(int minutes) =>
      _t('sleepLeft').replaceAll('{n}', '$minutes');
  String get sleepEndOfSong => _t('sleepEndOfSong');
  String get speed => _t('speed');
  String get pitch => _t('pitch');
  String get speedAndPitch => _t('speedAndPitch');
  String get normal => _t('normal');
  String get reset => _t('reset');
  String semitones(int n) =>
      _t(n.abs() == 1 ? 'semitoneOne' : 'semitoneMany')
          .replaceAll('{n}', n > 0 ? '+$n' : '$n');
  String get pitchHelp => _t('pitchHelp');
  String get soundSettings => _t('soundSettings');
  String get moreOptions => _t('moreOptions');
  String get shareImage => _t('shareImage');
  String get goToArtist => _t('goToArtist');
  String get goToAlbum => _t('goToAlbum');
  String get findingAlbum => _t('findingAlbum');
  String get albumNotFound => _t('albumNotFound');
  String get shareImageFailed => _t('shareImageFailed');
  String get shareListening => _t('shareListening');
  String get openLyrics => _t('openLyrics');
  String get sleepOff => _t('sleepOff');
  String sleepRemaining(int minutes) =>
      _t('sleepRemaining').replaceAll('{n}', '$minutes');
  String get sleepAtEnd => _t('sleepAtEnd');
  String get sleepEndShort => _t('sleepEndShort');
  String get sleepSet => _t('sleepSet');
  String get sleepCancelled => _t('sleepCancelled');
  String get outputHint => _t('outputHint');
  String playingOn(String name) => _t('playingOn').replaceAll('{name}', name);
  String get download => _t('download');
  String get removeDownload => _t('removeDownload');
  String get addToPlaylist => _t('addToPlaylist');
  String get favorite => _t('favorite');
  String get shareCardMaking => _t('shareCardMaking');
  String get downloading => _t('downloading');
  String get downloaded => _t('downloaded');
  String get downloadFailed => _t('downloadFailed');
  String get downloadRemoved => _t('downloadRemoved');

  /// 1.25 → "1.25×" (English) or "1,25×" (French).
  String speedValue(double speed) {
    var text = speed.toStringAsFixed(2);
    text = text.replaceFirst(RegExp(r'0$'), '');
    text = text.replaceFirst(RegExp(r'\.0$'), '');
    return '${_t('decimal') == ',' ? text.replaceAll('.', ',') : text}×';
  }

  // Queue
  String get upNext => _t('upNext');
  String get history => _t('history');
  String get clear => _t('clear');
  String get queueCleared => _t('queueCleared');
  String get queueEmpty => _t('queueEmpty');
  String get autoplay => _t('autoplay');
  String get autoplayDesc => _t('autoplayDesc');
  String get autoplayOffline => _t('autoplayOffline');
  String get shuffle => _t('shuffle');
  String get repeat => _t('repeat');
  String get repeatOne => _t('repeatOne');
  String get reorderHint => _t('reorderHint');
  String get removeFromQueue => _t('removeFromQueue');

  // Playback errors
  String errorSkipped(String title) =>
      _t('errorSkipped').replaceAll('{title}', title);
  String errorNotPlayable(String title) =>
      _t('errorNotPlayable').replaceAll('{title}', title);
  String get errorStopped => _t('errorStopped');

  // Sound
  String get soundTitle => _t('soundTitle');
  String get soundEntryDesc => _t('soundEntryDesc');
  String get calibrated => _t('calibrated');
  String get calibratedDesc => _t('calibratedDesc');
  String get equalizer => _t('equalizer');
  String get equalizerDesc => _t('equalizerDesc');
  String get equalizerOn => _t('equalizerOn');
  String get equalizerStacks => _t('equalizerStacks');
  String get equalizerUnavailable => _t('equalizerUnavailable');
  String get presets => _t('presets');
  String get flat => _t('flat');
  String get bands => _t('bands');
  String get groupTone => _t('groupTone');
  String get groupVolume => _t('groupVolume');
  String get groupTransitions => _t('groupTransitions');
  String get groupPlayback => _t('groupPlayback');
  String get normalize => _t('normalize');
  String get normalizeDesc => _t('normalizeDesc');
  String get skipSilence => _t('skipSilence');
  String get skipSilenceDesc => _t('skipSilenceDesc');
  String get smartFade => _t('smartFade');
  String get smartFadeDesc => _t('smartFadeDesc');
  String get on => _t('on');
  String get off => _t('off');
  String get androidOnly => _t('androidOnly');

  static const _all = <String, Map<String, String>>{
    'en': {
      'lyrics': 'Lyrics',
      'queue': 'Playing Next',
      'audioOutput': 'Audio output',
      'thisPhone': 'This phone',
      'sleepTimer': 'Sleep timer',
      'sleepLeft': '{n} min',
      'sleepEndOfSong': 'End of song',
      'speed': 'Speed',
      'pitch': 'Pitch',
      'speedAndPitch': 'Speed and pitch',
      'normal': 'Normal',
      'reset': 'Reset',
      'semitoneOne': '{n} semitone',
      'semitoneMany': '{n} semitones',
      'pitchHelp': 'Pitch changes the key without changing the speed.',
      'soundSettings': 'Sound settings',
      'moreOptions': 'More',
      'shareImage': 'Share as image',
      'goToArtist': 'Go to artist',
      'goToAlbum': 'Go to album',
      'findingAlbum': 'Looking for the album…',
      'albumNotFound': 'No album found for this song.',
      'shareImageFailed': 'The image could not be made.',
      'shareListening': 'Listening on',
      'openLyrics': 'Open the lyrics',
      'sleepOff': 'Turn off',
      'sleepRemaining': '{n} min left',
      'sleepAtEnd': 'Stops at the end of this song',
      'sleepEndShort': 'End',
      'sleepSet': 'Sleep timer set',
      'sleepCancelled': 'Sleep timer off',
      'outputHint':
          'Choose where the music plays from Android’s quick settings.',
      'playingOn': 'Playing on {name}',
      'download': 'Download',
      'removeDownload': 'Remove download',
      'addToPlaylist': 'Add to a playlist',
      'favorite': 'Favourite',
      'shareCardMaking': 'Making the image…',
      'decimal': '.',
      'downloading': 'Downloading…',
      'downloaded': 'Downloaded',
      'downloadFailed': 'The download failed.',
      'downloadRemoved': 'Download removed',
      'upNext': 'Up Next',
      'history': 'History',
      'clear': 'Clear',
      'queueCleared': 'Up Next cleared',
      'queueEmpty': 'Nothing up next',
      'autoplay': 'Autoplay',
      'autoplayDesc': 'When the queue ends, similar songs keep playing.',
      'autoplayOffline': 'Not available in offline mode.',
      'shuffle': 'Shuffle',
      'repeat': 'Repeat',
      'repeatOne': 'Repeat one',
      'reorderHint': 'Drag to reorder',
      'removeFromQueue': 'Remove',
      'errorSkipped': 'Couldn’t play “{title}”. Playing the next song.',
      'errorNotPlayable': 'Couldn’t play “{title}”.',
      'errorStopped':
          'Playback stopped: several songs in a row couldn’t be played.',
      'soundTitle': 'Sound',
      'soundEntryDesc': 'Calibrated sound, equalizer, volume, transitions',
      'calibrated': 'Calibrated sound',
      'calibratedDesc': 'A profile for each output: speaker, earbuds, car',
      'equalizer': 'Equalizer',
      'equalizerDesc': 'Bass, mids and treble, by hand or with a preset',
      'equalizerOn': 'Equalizer',
      'equalizerStacks': 'Adds to the calibrated sound when both are on.',
      'equalizerUnavailable': 'The equalizer starts with the first song. Play something, then come back.',
      'presets': 'Presets',
      'flat': 'Flat',
      'bands': 'Bands',
      'groupTone': 'Tone',
      'groupVolume': 'Volume',
      'groupTransitions': 'Transitions',
      'groupPlayback': 'Playback',
      'normalize': 'Even volume',
      'normalizeDesc': 'Quiet songs are lifted and loud ones held back, so you don’t reach for the volume between songs.',
      'skipSilence': 'Skip silences',
      'skipSilenceDesc':
          'Skips the blanks at the start, the end and inside songs.',
      'smartFade': 'Smart transitions',
      'smartFadeDesc': 'Seamless mix fades on the music, not on the silence at the end or start of a song.',
      'on': 'On',
      'off': 'Off',
      'androidOnly': 'Available on Android.',
    },
    'fr': {
      'lyrics': 'Paroles',
      'queue': 'File d’attente',
      'audioOutput': 'Sortie audio',
      'thisPhone': 'Ce téléphone',
      'sleepTimer': 'Minuteur',
      'sleepLeft': '{n} min',
      'sleepEndOfSong': 'Fin du titre',
      'speed': 'Vitesse',
      'pitch': 'Tonalité',
      'speedAndPitch': 'Vitesse et tonalité',
      'normal': 'Normale',
      'reset': 'Réinitialiser',
      'semitoneOne': '{n} demi-ton',
      'semitoneMany': '{n} demi-tons',
      'pitchHelp': 'La tonalité change la hauteur sans changer la vitesse.',
      'soundSettings': 'Réglages du son',
      'moreOptions': 'Plus',
      'shareImage': 'Partager en image',
      'goToArtist': 'Voir l’artiste',
      'goToAlbum': 'Voir l’album',
      'findingAlbum': 'Recherche de l’album…',
      'albumNotFound': 'Aucun album trouvé pour ce titre.',
      'shareImageFailed': 'L’image n’a pas pu être créée.',
      'shareListening': 'En écoute sur',
      'openLyrics': 'Ouvrir les paroles',
      'sleepOff': 'Désactiver',
      'sleepRemaining': 'Encore {n} min',
      'sleepAtEnd': 'S’arrête à la fin de ce titre',
      'sleepEndShort': 'Fin',
      'sleepSet': 'Minuteur réglé',
      'sleepCancelled': 'Minuteur désactivé',
      'outputHint':
          'Choisissez où joue la musique dans les réglages rapides d’Android.',
      'playingOn': 'Lecture sur {name}',
      'download': 'Télécharger',
      'removeDownload': 'Retirer le téléchargement',
      'addToPlaylist': 'Ajouter à une playlist',
      'favorite': 'Favori',
      'shareCardMaking': 'Création de l’image…',
      'decimal': ',',
      'downloading': 'Téléchargement…',
      'downloaded': 'Téléchargé',
      'downloadFailed': 'Le téléchargement a échoué.',
      'downloadRemoved': 'Téléchargement retiré',
      'upNext': 'À suivre',
      'history': 'Historique',
      'clear': 'Effacer',
      'queueCleared': 'File d’attente effacée',
      'queueEmpty': 'Rien à suivre',
      'autoplay': 'Lecture automatique',
      'autoplayDesc':
          'Quand la file se termine, des titres similaires prennent le relais.',
      'autoplayOffline': 'Indisponible en mode hors ligne.',
      'shuffle': 'Aléatoire',
      'repeat': 'Répéter',
      'repeatOne': 'Répéter le titre',
      'reorderHint': 'Glisser pour réorganiser',
      'removeFromQueue': 'Retirer',
      'errorSkipped': '« {title} » n’a pas pu être lu. Titre suivant.',
      'errorNotPlayable': '« {title} » n’a pas pu être lu.',
      'errorStopped':
          'Lecture arrêtée : plusieurs titres d’affilée n’ont pas pu être lus.',
      'soundTitle': 'Son',
      'soundEntryDesc': 'Son calibré, égaliseur, volume, transitions',
      'calibrated': 'Son calibré',
      'calibratedDesc':
          'Un profil par sortie : haut-parleur, écouteurs, voiture',
      'equalizer': 'Égaliseur',
      'equalizerDesc': 'Graves, médiums et aigus, à la main ou par préréglage',
      'equalizerOn': 'Égaliseur',
      'equalizerStacks': 'S’ajoute au Son calibré quand les deux sont activés.',
      'equalizerUnavailable': 'L’égaliseur démarre avec le premier titre. Lancez la lecture, puis revenez.',
      'presets': 'Préréglages',
      'flat': 'À plat',
      'bands': 'Bandes',
      'groupTone': 'Timbre',
      'groupVolume': 'Volume',
      'groupTransitions': 'Transitions',
      'groupPlayback': 'Lecture',
      'normalize': 'Volume homogène',
      'normalizeDesc': 'Les titres trop doux sont relevés et les plus forts retenus : plus besoin de toucher au volume d’un titre à l’autre.',
      'skipSilence': 'Sauter les silences',
      'skipSilenceDesc':
          'Passe les blancs au début, à la fin et au milieu des titres.',
      'smartFade': 'Transitions intelligentes',
      'smartFadeDesc': 'L’Enchaînement fond sur la musique, pas sur le silence de fin ou de début d’un titre.',
      'on': 'Activé',
      'off': 'Désactivé',
      'androidOnly': 'Disponible sur Android.',
    },
  };
}
