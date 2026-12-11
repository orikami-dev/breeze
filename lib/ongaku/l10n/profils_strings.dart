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

/// Strings of « Profils » (Breeze 3.0). Kept out of upstream's ARB
/// files; falls back to English.
class ProfilsStrings {
  const ProfilsStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static ProfilsStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static ProfilsStrings forLanguage(String code) => _all.containsKey(code)
      ? ProfilsStrings._(code, _all[code]!)
      : ProfilsStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;
  String get title => _t('title');
  String get note => _t('note');
  String get current => _t('current');
  String get add => _t('add');
  String get edit => _t('edit');
  String get name => _t('name');
  String get color => _t('color');
  String get emoji => _t('emoji');
  String get initial => _t('initial');
  String get save => _t('save');
  String get create => _t('create');
  String get delete => _t('delete');
  String deleteQuestion(String name) =>
      _t('deleteQuestion').replaceAll('{name}', name);
  String get deleteBody => _t('deleteBody');
  String get deleteActive => _t('deleteActive');
  String get cancel => _t('cancel');
  String get switching => _t('switching');
  String switched(String name) => _t('switched').replaceAll('{name}', name);
  String get blockedGuest => _t('blockedGuest');
  String get blockedDownloads => _t('blockedDownloads');
  String get blockedBusy => _t('blockedBusy');
  String get failed => _t('failed');
  String get full => _t('full');
  String get settingsDesc => _t('settingsDesc');
  String settingsCount(int count, String name) =>
      _t('settingsCount')
          .replaceAll('{count}', '$count')
          .replaceAll('{name}', name);
  List<String> get terms => _t('terms').split(',');
  String get button => _t('button');

  static const Map<String, Map<String, String>> _all = {
    'en': {
      'title': 'Profiles',
      'note': 'Each one has their own library, tastes, theme and sound.',
      'current': 'In use',
      'add': 'Add Profile',
      'edit': 'Edit',
      'name': 'Name',
      'color': 'Colour',
      'emoji': 'Picture',
      'initial': 'Initial',
      'save': 'Save',
      'create': 'Create',
      'delete': 'Delete Profile',
      'deleteQuestion': 'Delete “{name}”?',
      'deleteBody': 'Its library, history and settings leave this device. Downloads another profile uses stay.',
      'deleteActive': 'Switch profile to delete this one.',
      'cancel': 'Cancel',
      'switching': 'Switching…',
      'switched': 'Profile: {name}',
      'blockedGuest': 'Turn off Guest Mode first.',
      'blockedDownloads': 'Wait for downloads to finish.',
      'blockedBusy': 'One moment…',
      'failed': 'The profile could not change.',
      'full': '8 profiles at most.',
      'settingsDesc': 'Share the app with your family.',
      'settingsCount': '{count} profiles · {name}',
      'terms': 'profile,profiles,family,user,account,switch',
      'button': 'Profiles',
    },
    'fr': {
      'title': 'Profils',
      'note': 'Chacun garde sa bibliothèque, ses goûts, son thème et ses réglages de son.',
      'current': 'En cours',
      'add': 'Ajouter un profil',
      'edit': 'Modifier',
      'name': 'Nom',
      'color': 'Couleur',
      'emoji': 'Image',
      'initial': 'Initiale',
      'save': 'Enregistrer',
      'create': 'Créer',
      'delete': 'Supprimer le profil',
      'deleteQuestion': 'Supprimer « {name} » ?',
      'deleteBody': 'Sa bibliothèque, son historique et ses réglages quittent cet appareil. Les téléchargements utilisés par un autre profil restent.',
      'deleteActive': 'Changez de profil pour supprimer celui-ci.',
      'cancel': 'Annuler',
      'switching': 'Changement…',
      'switched': 'Profil : {name}',
      'blockedGuest': 'Quittez d\'abord le mode invité.',
      'blockedDownloads': 'Attendez la fin des téléchargements.',
      'blockedBusy': 'Un instant…',
      'failed': 'Le profil n\'a pas pu changer.',
      'full': '8 profils au plus.',
      'settingsDesc': 'Partagez l\'app en famille.',
      'settingsCount': '{count} profils · {name}',
      'terms': 'profil,profils,famille,utilisateur,compte,changer',
      'button': 'Profils',
    },
  };
}
