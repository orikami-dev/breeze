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
import 'package:musify/ongaku/invite/guest_session.dart';

/// Strings of « Mode invité » (Breeze 2.5). Kept out of upstream's ARB
/// files; falls back to English.
class InviteStrings {
  const InviteStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static InviteStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static InviteStrings forLanguage(String code) => _all.containsKey(code)
      ? InviteStrings._(code, _all[code]!)
      : InviteStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');
  String get chip => _t('chip');
  String get description => _t('description');
  String get sentence => _t('sentence');
  String get explicit => _t('explicit');
  String get length => _t('length');
  String lengthLabel(GuestLength l) => _t('len_${l.name}');
  String get start => _t('start');
  String get leave => _t('leave');
  String untilTime(String time) => _t('until').replaceAll('{time}', time);
  String get untilStop => _t('untilStop');
  String get on => _t('on');
  String get ended => _t('ended');
  String get refused => _t('refused');
  List<String> get terms => _t('terms').split(',');

  static const Map<String, Map<String, String>> _all = {
    'en': {
      'title': 'Guest Mode',
      'chip': 'Guest',
      'description': 'What a guest plays does not count.',
      'sentence':
          'What is played now changes nothing: no history, statistics, '
          'recommendations or scrobbles.',
      'explicit': 'Favourites, playlists and downloads still work.',
      'length': 'Ends',
      'len_twoHours': 'In 2 h',
      'len_sixHours': 'In 6 h',
      'len_untilStop': 'When the app closes',
      'start': 'Turn On Guest Mode',
      'leave': 'Leave Guest Mode',
      'until': 'Until {time}',
      'untilStop': 'Until the app closes',
      'on': 'On',
      'ended': 'Guest mode is off.',
      'refused': 'Not in guest mode.',
      'terms': 'guest,party,friend,invite,private',
    },
    'fr': {
      'title': 'Mode invité',
      'chip': 'Invité',
      'description': "Ce qu'un invité écoute ne compte pas.",
      'sentence':
          "Ce qui est écouté maintenant ne change rien : ni l'historique, "
          'ni les statistiques, ni les recommandations, ni le scrobbling.',
      'explicit':
          'Les favoris, les playlists et les téléchargements restent '
          'actifs.',
      'length': 'Fin',
      'len_twoHours': 'Dans 2 h',
      'len_sixHours': 'Dans 6 h',
      'len_untilStop': "Jusqu'à l'arrêt",
      'start': 'Activer le mode invité',
      'leave': 'Quitter le mode invité',
      'until': "Jusqu'à {time}",
      'untilStop': "Jusqu'à la fermeture de l'app",
      'on': 'Activé',
      'ended': 'Mode invité terminé.',
      'refused': 'Indisponible en mode invité.',
      'terms': 'invité,soirée,fête,ami,privé,guest,party',
    },
  };
}
