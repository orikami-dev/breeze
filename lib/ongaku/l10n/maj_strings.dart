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
import 'package:musify/ongaku/maj/update_check.dart' show breezeUpdateSize;

/// Strings of the update pop-up and « Quoi de neuf » (Breeze 2.3). Kept
/// out of upstream's ARB files; falls back to English.
class MajStrings {
  const MajStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static MajStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static MajStrings forLanguage(String code) => _all.containsKey(code)
      ? MajStrings._(code, _all[code]!)
      : MajStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String size(int bytes) => breezeUpdateSize(bytes, language);

  String available(String version) =>
      _t('available').replaceAll('{version}', version);
  String availableShort(String version) =>
      _t('availableShort').replaceAll('{version}', version);
  String get major => _t('major');
  String date(DateTime day) {
    final months = _t('months').split(',');
    return _t(
      'date',
    ).replaceAll('{date}', '${day.day} ${months[day.month - 1]} ${day.year}');
  }

  String get whatsNew => _t('whatsNew');
  String get seeNotes => _t('seeNotes');
  String get update => _t('update');
  String get later => _t('later');
  String get tonight => _t('tonight');
  String get tomorrow => _t('tomorrow');
  String get nextWeek => _t('nextWeek');
  String get ignore => _t('ignore');
  String get metered => _t('metered');
  String meteredBody(int? bytes) => bytes == null
      ? _t('meteredBodyNoSize')
      : _t('meteredBody').replaceAll('{size}', size(bytes));
  String get downloadAnyway => _t('downloadAnyway');
  String get waitWifi => _t('waitWifi');
  String get waitWifiDone => _t('waitWifiDone');
  String get downloading => _t('downloading');
  String progress(int done, int? total) => total == null
      ? size(done)
      : _t('progress')
            .replaceAll('{done}', size(done))
            .replaceAll('{total}', size(total));
  String get cancel => _t('cancel');
  String get verifying => _t('verifying');
  String get failed => _t('failed');
  String get retry => _t('retry');
  String get refused => _t('refused');
  String get ready => _t('ready');
  String readyBody(String version) =>
      _t('readyBody').replaceAll('{version}', version);
  String get install => _t('install');
  String get allowInstall => _t('allowInstall');
  String get installFailed => _t('installFailed');
  String get upToDate => _t('upToDate');
  String get checking => _t('checking');
  String get checkFailed => _t('checkFailed');
  String whatsNewIn(String version) =>
      _t('whatsNewIn').replaceAll('{version}', version);
  String get ok => _t('ok');
  String get notificationBody => _t('notificationBody');
  String get channelName => _t('channelName');
  String get channelDescription => _t('channelDescription');

  static const Map<String, Map<String, String>> _all = {
    'en': {
      'available': 'Breeze {version} is available',
      'availableShort': 'Breeze {version} available',
      'major': 'Major update',
      'date': 'Released {date}',
      'months': 'Jan,Feb,Mar,Apr,May,Jun,Jul,Aug,Sep,Oct,Nov,Dec',
      'whatsNew': 'What\'s new',
      'seeNotes': 'See what\'s new',
      'update': 'Update',
      'later': 'Later',
      'tonight': 'Tonight',
      'tomorrow': 'Tomorrow',
      'nextWeek': 'In a week',
      'ignore': 'Skip this version',
      'metered': 'Mobile data',
      'meteredBody': 'The download uses {size} of mobile data.',
      'meteredBodyNoSize': 'The download uses mobile data.',
      'downloadAnyway': 'Download anyway',
      'waitWifi': 'Wait for Wi-Fi',
      'waitWifiDone': 'Downloads on the next Wi-Fi.',
      'downloading': 'Downloading…',
      'progress': '{done} of {total}',
      'cancel': 'Cancel',
      'verifying': 'Verifying…',
      'failed': 'Download interrupted.',
      'retry': 'Retry',
      'refused': 'Update refused: verification failed.',
      'ready': 'Ready to install',
      'readyBody': 'Breeze {version} is downloaded and verified.',
      'install': 'Install',
      'allowInstall': 'Allow Breeze to install updates, then tap Install.',
      'installFailed': 'Couldn\'t open the installer.',
      'upToDate': 'Breeze is up to date',
      'checking': 'Checking…',
      'checkFailed': 'Couldn\'t check. Try again later.',
      'whatsNewIn': 'What\'s new in {version}',
      'ok': 'OK',
      'notificationBody': 'Tap to see what\'s new.',
      'channelName': 'Updates',
      'channelDescription': 'A new version of Breeze.',
    },
    'fr': {
      'available': 'Breeze {version} est disponible',
      'availableShort': 'Breeze {version} disponible',
      'major': 'Grande mise à jour',
      'date': 'Publiée le {date}',
      'months':
          'janv.,févr.,mars,avr.,mai,juin,juil.,août,sept.,oct.,nov.,déc.',
      'whatsNew': 'Nouveautés',
      'seeNotes': 'Voir les nouveautés',
      'update': 'Mettre à jour',
      'later': 'Plus tard',
      'tonight': 'Ce soir',
      'tomorrow': 'Demain',
      'nextWeek': 'Dans une semaine',
      'ignore': 'Ignorer cette version',
      'metered': 'Données mobiles',
      'meteredBody': 'Le téléchargement utilise {size} de données mobiles.',
      'meteredBodyNoSize': 'Le téléchargement utilise vos données mobiles.',
      'downloadAnyway': 'Télécharger quand même',
      'waitWifi': 'Attendre le Wi-Fi',
      'waitWifiDone': 'Téléchargement au prochain Wi-Fi.',
      'downloading': 'Téléchargement…',
      'progress': '{done} sur {total}',
      'cancel': 'Annuler',
      'verifying': 'Vérification…',
      'failed': 'Téléchargement interrompu.',
      'retry': 'Réessayer',
      'refused': 'Mise à jour refusée : vérification échouée.',
      'ready': 'Prête à installer',
      'readyBody': 'Breeze {version} est téléchargée et vérifiée.',
      'install': 'Installer',
      'allowInstall': 'Autorisez Breeze à installer des mises à jour, puis appuyez sur Installer.',
      'installFailed': 'Impossible d\'ouvrir l\'installateur.',
      'upToDate': 'Breeze est à jour',
      'checking': 'Recherche…',
      'checkFailed': 'Vérification impossible. Réessayez plus tard.',
      'whatsNewIn': 'Quoi de neuf dans la {version}',
      'ok': 'OK',
      'notificationBody': 'Touchez pour voir les nouveautés.',
      'channelName': 'Mises à jour',
      'channelDescription': 'Nouvelle version de Breeze.',
    },
  };
}
