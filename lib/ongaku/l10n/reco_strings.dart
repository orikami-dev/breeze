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
import 'package:musify/ongaku/reco/taste_signals.dart' show DayPart;

/// Strings of the recommendations: "Découvertes de la semaine", the song
/// actions and the "Tes goûts" page. Kept out of upstream's ARB files;
/// falls back to English for languages not listed here.
class RecoStrings {
  const RecoStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static RecoStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static RecoStrings forLanguage(String code) => _all.containsKey(code)
      ? RecoStrings._(code, _all[code]!)
      : RecoStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // Home.
  String get discoveries => _t('discoveries');
  String get discoveriesSubtitle => _t('discoveriesSubtitle');

  // Song actions.
  String get lessLikeThis => _t('lessLikeThis');
  String get lessLikeThisDesc => _t('lessLikeThisDesc');
  String noMoreArtist(String artist) =>
      _t('noMoreArtist').replaceAll('{artist}', artist);
  String get noMoreArtistDesc => _t('noMoreArtistDesc');
  String get lessDone => _t('lessDone');
  String artistBlocked(String artist) =>
      _t('artistBlocked').replaceAll('{artist}', artist);

  // Tes goûts.
  String get tasteTitle => _t('tasteTitle');
  String get entryDescription => _t('entryDescription');
  String get personalize => _t('personalize');
  String get personalizeDesc => _t('personalizeDesc');
  String get statsOff => _t('statsOff');
  String get privacy => _t('privacy');
  String get groupPersonal => _t('groupPersonal');
  String get groupFavorites => _t('groupFavorites');
  String get noFavorites => _t('noFavorites');
  String get personalOff => _t('personalOff');
  String get groupBalance => _t('groupBalance');
  String get familiar => _t('familiar');
  String get discovery => _t('discovery');
  String balanceValue(int percent) =>
      _t('balanceValue').replaceAll('{n}', '$percent');
  String get balanceDesc => _t('balanceDesc');
  String get groupHidden => _t('groupHidden');
  String get hiddenArtists => _t('hiddenArtists');
  String get hiddenSongs => _t('hiddenSongs');
  String get nothingHidden => _t('nothingHidden');
  String get restore => _t('restore');
  String get groupReset => _t('groupReset');
  String get reset => _t('reset');
  String get resetDesc => _t('resetDesc');
  String get resetQuestion => _t('resetQuestion');
  String get resetBody => _t('resetBody');
  String get resetDone => _t('resetDone');
  String get cancel => _t('cancel');
  String get undo => _t('undo');
  String signals(int n) =>
      _t(n == 1 ? 'signalsOne' : 'signalsMany').replaceAll('{n}', '$n');
  String get noMore => _t('noMore');

  /// "Surtout le soir", "Surtout le week-end", "Le soir, le week-end".
  String heardWhen({DayPart? part, bool? weekend}) {
    final parts = [
      if (part != null) _t('part_${part.name}'),
      if (weekend == true) _t('weekend'),
      if (weekend == false) _t('weekdays'),
    ];
    if (parts.isEmpty) return '';
    return _t('mostly').replaceAll('{when}', parts.join(', '));
  }

  static const _all = <String, Map<String, String>>{
    'en': {
      'discoveries': 'Discover Weekly',
      'discoveriesSubtitle': 'New artists for you, every Monday',
      'lessLikeThis': 'Less like this',
      'lessLikeThisDesc': 'Hidden from your mixes and radio',
      'noMoreArtist': "Don't recommend {artist}",
      'noMoreArtistDesc': 'Hidden from your mixes and discoveries',
      'lessDone': 'Got it',
      'artistBlocked': "{artist} won't be recommended any more",
      'tasteTitle': 'Your taste',
      'entryDescription': 'What Breeze learns from your listening',
      'personalize': 'Personalised picks',
      'personalizeDesc': 'Learns from what you play, skip and like.',
      'statsOff': 'Listening stats are off: nothing new is learned.',
      'privacy': 'Everything stays on this phone.',
      'groupPersonal': 'Personalisation',
      'groupFavorites': 'Favourite artists',
      'noFavorites': 'Play a few songs to see them here.',
      'personalOff': 'Personalisation off',
      'groupBalance': 'In your mixes',
      'familiar': 'Familiar',
      'discovery': 'Discovery',
      'balanceValue': '{n} % discoveries',
      'balanceDesc': 'Known songs, or new artists you may like.',
      'groupHidden': 'Set aside',
      'hiddenArtists': 'Excluded artists',
      'hiddenSongs': 'Songs set aside',
      'nothingHidden': 'Nothing set aside yet.',
      'restore': 'Restore',
      'groupReset': 'Start over',
      'reset': 'Reset my taste',
      'resetDesc': 'Forget everything learned and set aside.',
      'resetQuestion': 'Reset your taste?',
      'resetBody': 'Breeze forgets what it learned and what you set aside. Favourites, playlists and stats stay.',
      'resetDone': 'Taste reset',
      'cancel': 'Cancel',
      'undo': 'Undo',
      'signalsOne': '{n} signal on this phone',
      'signalsMany': '{n} signals on this phone',
      'noMore': "Don't recommend",
      'mostly': 'Mostly {when}',
      'part_morning': 'in the morning',
      'part_afternoon': 'in the afternoon',
      'part_evening': 'in the evening',
      'part_night': 'at night',
      'weekend': 'at the weekend',
      'weekdays': 'on weekdays',
    },
    'fr': {
      'discoveries': 'Découvertes de la semaine',
      'discoveriesSubtitle': 'De nouveaux artistes pour vous, chaque lundi',
      'lessLikeThis': 'Moins comme ça',
      'lessLikeThisDesc': 'Écarté de vos mixes et de la radio',
      'noMoreArtist': 'Ne plus recommander {artist}',
      'noMoreArtistDesc': 'Écarté de vos mixes et découvertes',
      'lessDone': 'C’est noté',
      'artistBlocked': '{artist} ne sera plus recommandé',
      'tasteTitle': 'Vos goûts',
      'entryDescription': 'Ce que Breeze apprend de vos écoutes',
      'personalize': 'Recommandations personnalisées',
      'personalizeDesc': 'Apprend de ce que vous écoutez, passez et aimez.',
      'statsOff': 'Statistiques d’écoute coupées : plus rien n’est appris.',
      'privacy': 'Tout reste sur ce téléphone. Rien n’est envoyé.',
      'groupPersonal': 'Personnalisation',
      'groupFavorites': 'Artistes favoris',
      'noFavorites': 'Écoutez quelques titres pour les voir ici.',
      'personalOff': 'Personnalisation coupée',
      'groupBalance': 'Dans vos mixes',
      'familiar': 'Familier',
      'discovery': 'Découverte',
      'balanceValue': '{n} % de découvertes',
      'balanceDesc': 'Titres connus ou nouveaux artistes à découvrir.',
      'groupHidden': 'Écartés',
      'hiddenArtists': 'Artistes exclus',
      'hiddenSongs': 'Titres écartés',
      'nothingHidden': 'Rien d’écarté pour l’instant.',
      'restore': 'Rétablir',
      'groupReset': 'Repartir de zéro',
      'reset': 'Réinitialiser mes goûts',
      'resetDesc': 'Oublier tout ce qui a été appris et écarté.',
      'resetQuestion': 'Réinitialiser vos goûts ?',
      'resetBody': 'Breeze oublie ce qu’il a appris et ce que vous avez écarté. Favoris, playlists et statistiques restent.',
      'resetDone': 'Goûts réinitialisés',
      'cancel': 'Annuler',
      'undo': 'Annuler',
      'signalsOne': '{n} écoute retenue sur ce téléphone',
      'signalsMany': '{n} écoutes retenues sur ce téléphone',
      'noMore': 'Ne plus recommander',
      'mostly': 'Surtout {when}',
      'part_morning': 'le matin',
      'part_afternoon': 'l’après-midi',
      'part_evening': 'le soir',
      'part_night': 'la nuit',
      'weekend': 'le week-end',
      'weekdays': 'en semaine',
    },
    'es': {
      'discoveries': 'Descubrimientos de la semana',
      'discoveriesSubtitle':
          'Nuevos artistas cercanos a tus favoritos, cada lunes',
      'lessLikeThis': 'Menos como esto',
      'lessLikeThisDesc': 'Esta canción sale de tus mixes y de la radio',
      'noMoreArtist': 'No recomendar más a {artist}',
      'noMoreArtistDesc': 'Sus canciones salen de tus mixes y descubrimientos',
      'lessDone': 'Entendido: menos canciones como esta',
      'artistBlocked': '{artist} ya no se recomendará',
      'tasteTitle': 'Tus gustos',
      'entryDescription': 'Lo que Breeze aprende de lo que escuchas',
      'personalize': 'Personalizar mis recomendaciones',
      'personalizeDesc':
          'Breeze aprende de lo que escuchas, saltas y te gusta para tus '
          'mixes, descubrimientos y radio.',
      'statsOff':
          'Las estadísticas de escucha están desactivadas: no se registra '
          'lo que escuchas. Tus recomendaciones usan lo aprendido antes.',
      'privacy': 'Todo se calcula en este teléfono. No se envía nada.',
      'groupPersonal': 'Personalización',
      'groupFavorites': 'Artistas favoritos',
      'noFavorites':
          'Escucha algunas canciones: tus artistas favoritos aparecerán aquí.',
      'personalOff': 'La personalización está desactivada.',
      'groupBalance': 'En tus mixes',
      'familiar': 'Conocido',
      'discovery': 'Descubrimiento',
      'balanceValue': '{n} % de descubrimientos',
      'balanceDesc':
          'Canciones que conoces, o nuevas de artistas que te pueden gustar.',
      'groupHidden': 'Descartados',
      'hiddenArtists': 'Artistas no recomendados',
      'hiddenSongs': 'Canciones descartadas',
      'nothingHidden':
          'Nada descartado. Usa «Menos como esto» en el menú de una canción.',
      'restore': 'Restaurar',
      'groupReset': 'Empezar de cero',
      'reset': 'Restablecer mis gustos',
      'resetDesc':
          'Olvidar lo aprendido, las canciones descartadas y los artistas '
          'no recomendados.',
      'resetQuestion': '¿Restablecer tus gustos?',
      'resetBody':
          'Breeze olvidará lo que aprendió de tus escuchas, las canciones '
          'descartadas y los artistas no recomendados. Tus favoritos, '
          'listas y estadísticas no cambian.',
      'resetDone': 'Tus gustos se han restablecido',
      'cancel': 'Cancelar',
      'undo': 'Deshacer',
      'signalsOne': '{n} escucha guardada en este teléfono',
      'signalsMany': '{n} escuchas guardadas en este teléfono',
      'noMore': 'No recomendar',
      'mostly': 'Sobre todo {when}',
      'part_morning': 'por la mañana',
      'part_afternoon': 'por la tarde',
      'part_evening': 'al anochecer',
      'part_night': 'de noche',
      'weekend': 'el fin de semana',
      'weekdays': 'entre semana',
    },
  };
}
