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

/// Breeze 2.5: strings of « Réveil » (the music alarm). Kept out of
/// upstream's ARB files; falls back to English for other languages.
class ReveilStrings {
  const ReveilStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static ReveilStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static ReveilStrings forLanguage(String code) => _all.containsKey(code)
      ? ReveilStrings._(code, _all[code]!)
      : ReveilStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');
  String get entryDescription => _t('entryDescription');
  String get none => _t('none');
  String get add => _t('add');
  String get emptyBody => _t('emptyBody');
  String get offlineNote => _t('offlineNote');

  // Days.
  String get once => _t('once');
  String get everyDay => _t('everyDay');
  String get weekdays => _t('weekdays');
  String get weekend => _t('weekend');
  String get today => _t('today');
  String get tomorrow => _t('tomorrow');

  /// One letter, Monday first ([index] 0 to 6).
  String dayLetter(int index) => _t('letters').split(' ')[index % 7];
  String dayShort(int index) => _t('shortDays').split(' ')[index % 7];
  String dayName(int index) => _t('longDays').split(' ')[index % 7];

  /// « lun. mer. ven. », « En semaine », « Une fois ».
  String days(int days) {
    if (days == 0) return once;
    if (days == 127) return everyDay;
    if (days == 31) return weekdays;
    if (days == 96) return weekend;
    return [
      for (var i = 0; i < 7; i++)
        if (days & (1 << i) != 0) dayShort(i),
    ].join(' ');
  }

  /// « 07:00 » (24 hours) or « 7:00 AM ».
  String clock(int hour, int minute, {bool use24 = true}) {
    final mm = minute.toString().padLeft(2, '0');
    if (use24) return '${hour.toString().padLeft(2, '0')}:$mm';
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h:$mm ${hour < 12 ? 'AM' : 'PM'}';
  }

  /// « 7 h 30 », « 45 min », « 2 j ».
  String span(Duration left) {
    final minutes = (left.inSeconds / 60).ceil();
    if (minutes < 1) return _t('lessThanMinute');
    final days = minutes ~/ (24 * 60);
    final hours = minutes ~/ 60 % 24;
    final rest = minutes % 60;
    if (days > 0) {
      return _t('spanDays')
          .replaceAll('{d}', '$days')
          .replaceAll('{h}', '$hours');
    }
    if (hours > 0) {
      return _t('spanHours')
          .replaceAll('{h}', '$hours')
          .replaceAll('{m}', rest.toString().padLeft(2, '0'));
    }
    return _t('spanMinutes').replaceAll('{m}', '$rest');
  }

  String ringsIn(Duration left) => _t('ringsIn').replaceAll('{t}', span(left));
  String alarmIn(Duration left) => _t('alarmIn').replaceAll('{t}', span(left));

  /// « demain 07:00 », « lundi 07:00 », seen from [now].
  String when(DateTime at, DateTime now, {bool use24 = true}) {
    final time = clock(at.hour, at.minute, use24: use24);
    final day = DateTime(at.year, at.month, at.day);
    final gap = day.difference(DateTime(now.year, now.month, now.day)).inHours;
    if (gap < 12) return '$today $time';
    if (gap < 36) return '$tomorrow $time';
    return '${dayName(at.weekday - 1)} $time';
  }

  String next(String when) => _t('next').replaceAll('{when}', when);

  // Editor.
  String get newAlarm => _t('newAlarm');
  String get editAlarm => _t('editAlarm');
  String get time => _t('time');
  String get hours => _t('hours');
  String get minutes => _t('minutes');
  String get repeatDays => _t('repeatDays');
  String get music => _t('music');
  String get ramp => _t('ramp');
  String get volume => _t('volume');
  String get snooze => _t('snooze');
  String get snoozeOff => _t('snoozeOff');
  String get test => _t('test');
  String get testBody => _t('testBody');
  String get delete => _t('delete');
  String get save => _t('save');
  String get cancel => _t('cancel');
  String get on => _t('on');

  /// « 30 s », « 1 min ».
  String length(int seconds) => seconds < 60
      ? _t('seconds').replaceAll('{s}', '$seconds')
      : minutesShort(seconds ~/ 60);
  String minutesShort(int minutes) =>
      _t('minutesShort').replaceAll('{m}', '$minutes');
  String percent(int value) => _t('percent').replaceAll('{p}', '$value');

  // Music.
  String get favorites => _t('favorites');
  String get downloads => _t('downloads');
  String get dailyMix => _t('dailyMix');
  String get playlist => _t('playlist');
  String get radio => _t('radio');
  String get chooseMusic => _t('chooseMusic');
  String get noPlaylist => _t('noPlaylist');
  String get noRadio => _t('noRadio');

  // Reliability.
  String get exactOff => _t('exactOff');
  String get exactOffBody => _t('exactOffBody');
  String get notificationsOff => _t('notificationsOff');
  String get notificationsOffBody => _t('notificationsOffBody');
  String get fullScreenOff => _t('fullScreenOff');
  String get fullScreenOffBody => _t('fullScreenOffBody');
  String get allow => _t('allow');
  String get tips => _t('tips');
  String get tipsBody => _t('tipsBody');
  String get tipsBattery => _t('tipsBattery');
  String get tipsVolume => _t('tipsVolume');
  String get tipsOffline => _t('tipsOffline');
  String get appSettings => _t('appSettings');
  String get askNotifications => _t('askNotifications');
  String get askNotificationsBody => _t('askNotificationsBody');
  String get continueLabel => _t('continue');
  String get later => _t('later');
  String get androidOnly => _t('androidOnly');

  // Ringing.
  String get stop => _t('stop');
  String snoozeFor(int minutes) =>
      _t('snoozeFor').replaceAll('{m}', '$minutes');
  String get phoneSound => _t('phoneSound');
  String get starting => _t('starting');

  /// A call is under way: the music waits for its end.
  String get held => _t('held');
  String get missed => _t('missed');
  String get backup => _t('backup');
  String get stopped => _t('stopped');
  String snoozed(int minutes) => _t('snoozed').replaceAll('{m}', '$minutes');
  String get deleted => _t('deleted');
  String get tooMany => _t('tooMany');

  /// Words of the Android notification, kept by the alarm itself.
  Map<String, String> get nativeLabels => {
    'title': title,
    'stop': stop,
    'snooze': snooze,
    'missed': missed,
    'backup': backup,
  };

  List<String> get terms => [
    title,
    entryDescription,
    'réveil',
    'alarme',
    'alarm',
    'wake',
    'matin',
    'sonnerie',
  ];

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Alarm',
      'entryDescription': 'Wake up to your music.',
      'none': 'No alarm',
      'add': 'Add',
      'emptyBody': 'Your music rises gently at the time you choose.',
      'offlineNote':
          'With no network, a downloaded song or the phone’s alarm sound '
          'plays.',
      'once': 'Once',
      'everyDay': 'Every day',
      'weekdays': 'Weekdays',
      'weekend': 'Weekend',
      'today': 'Today',
      'tomorrow': 'Tomorrow',
      'letters': 'M T W T F S S',
      'shortDays': 'Mon Tue Wed Thu Fri Sat Sun',
      'longDays': 'Monday Tuesday Wednesday Thursday Friday Saturday Sunday',
      'lessThanMinute': 'less than a minute',
      'spanDays': '{d} d {h} h',
      'spanHours': '{h} h {m} min',
      'spanMinutes': '{m} min',
      'ringsIn': 'Rings in {t}',
      'alarmIn': 'Alarm in {t}',
      'next': 'Next: {when}',
      'newAlarm': 'New alarm',
      'editAlarm': 'Edit alarm',
      'time': 'Time',
      'hours': 'Hours',
      'minutes': 'Minutes',
      'repeatDays': 'Days',
      'music': 'Music',
      'ramp': 'Volume rise',
      'volume': 'End volume',
      'snooze': 'Snooze',
      'snoozeOff': 'Off',
      'test': 'Try it',
      'testBody': 'Rings now, as it will.',
      'delete': 'Delete',
      'save': 'Save',
      'cancel': 'Cancel',
      'on': 'On',
      'seconds': '{s} s',
      'minutesShort': '{m} min',
      'percent': '{p}%',
      'favorites': 'Favourites',
      'downloads': 'Downloads',
      'dailyMix': 'Daily mix',
      'playlist': 'Playlist',
      'radio': 'Radio',
      'chooseMusic': 'Alarm music',
      'noPlaylist': 'No playlist yet',
      'noRadio': 'No favourite station yet',
      'exactOff': 'Exact alarms are off',
      'exactOffBody': 'The alarm may ring a few minutes late.',
      'notificationsOff': 'Notifications are off',
      'notificationsOffBody': 'The alarm rings, but shows no Stop button.',
      'fullScreenOff': 'Full screen is off',
      'fullScreenOffBody': 'The alarm shows as a notification only.',
      'allow': 'Allow',
      'tips': 'Reliability tips',
      'tipsBody':
          'The alarm rings with the app closed, in battery saver and after '
          'a restart.',
      'tipsBattery':
          'On Samsung, keep Breeze out of “Deep sleeping apps” '
          '(Settings > Battery > Background usage limits).',
      'tipsVolume':
          'It uses the alarm volume, not the media volume, and plays on '
          'the speaker even with headphones connected.',
      'tipsOffline':
          'With no network it plays a downloaded song, else the phone’s '
          'alarm sound.',
      'appSettings': 'App settings',
      'askNotifications': 'Notifications',
      'askNotificationsBody':
          'The alarm shows in a notification, with Stop and Snooze.',
      'continue': 'Continue',
      'later': 'Later',
      'androidOnly': 'Alarms ring on Android phones only.',
      'stop': 'Stop',
      'snoozeFor': 'Snooze · {m} min',
      'phoneSound': 'Phone alarm sound',
      'starting': 'Starting…',
      'held': 'After the call',
      'missed': 'Missed alarm',
      'backup': 'Alarm (backup)',
      'stopped': 'Alarm stopped',
      'snoozed': 'Rings again in {m} min',
      'deleted': 'Alarm deleted',
      'tooMany': 'That is enough alarms.',
    },
    'fr': {
      'title': 'Réveil',
      'entryDescription': 'Réveillez-vous en musique.',
      'none': 'Aucun réveil',
      'add': 'Ajouter',
      'emptyBody': "Votre musique monte doucement à l'heure choisie.",
      'offlineNote':
          'Sans réseau, un titre téléchargé ou la sonnerie du téléphone '
          'prend le relais.',
      'once': 'Une fois',
      'everyDay': 'Tous les jours',
      'weekdays': 'En semaine',
      'weekend': 'Le week-end',
      'today': "Aujourd'hui",
      'tomorrow': 'Demain',
      'letters': 'L M M J V S D',
      'shortDays': 'lun. mar. mer. jeu. ven. sam. dim.',
      'longDays': 'Lundi Mardi Mercredi Jeudi Vendredi Samedi Dimanche',
      'lessThanMinute': "moins d'une minute",
      'spanDays': '{d} j {h} h',
      'spanHours': '{h} h {m}',
      'spanMinutes': '{m} min',
      'ringsIn': 'Sonne dans {t}',
      'alarmIn': 'Réveil dans {t}',
      'next': 'Prochain : {when}',
      'newAlarm': 'Nouveau réveil',
      'editAlarm': 'Modifier le réveil',
      'time': 'Heure',
      'hours': 'Heures',
      'minutes': 'Minutes',
      'repeatDays': 'Jours',
      'music': 'Musique',
      'ramp': 'Montée du volume',
      'volume': 'Volume final',
      'snooze': 'Répéter',
      'snoozeOff': 'Non',
      'test': 'Essayer',
      'testBody': 'Sonne maintenant, comme prévu.',
      'delete': 'Supprimer',
      'save': 'Enregistrer',
      'cancel': 'Annuler',
      'on': 'Activé',
      'seconds': '{s} s',
      'minutesShort': '{m} min',
      'percent': '{p} %',
      'favorites': 'Favoris',
      'downloads': 'Téléchargements',
      'dailyMix': 'Mix du jour',
      'playlist': 'Playlist',
      'radio': 'Radio',
      'chooseMusic': 'Musique du réveil',
      'noPlaylist': 'Aucune playlist',
      'noRadio': 'Aucune radio en favori',
      'exactOff': 'Alarmes exactes désactivées',
      'exactOffBody': 'Le réveil peut sonner quelques minutes en retard.',
      'notificationsOff': 'Notifications désactivées',
      'notificationsOffBody': 'Le réveil sonne, mais sans bouton Arrêter.',
      'fullScreenOff': 'Plein écran désactivé',
      'fullScreenOffBody': "Le réveil s'affiche seulement en notification.",
      'allow': 'Autoriser',
      'tips': 'Conseils de fiabilité',
      'tipsBody':
          "Le réveil sonne avec l'app fermée, en économie d'énergie et "
          'après un redémarrage.',
      'tipsBattery':
          'Sur Samsung, gardez Breeze hors des « Applications en veille '
          'prolongée » (Paramètres > Batterie > Limites d’utilisation en '
          'arrière-plan).',
      'tipsVolume':
          "Il utilise le volume d'alarme, pas le volume multimédia, et "
          'sonne sur le haut-parleur même avec un casque connecté.',
      'tipsOffline':
          'Sans réseau, il joue un titre téléchargé, sinon la sonnerie du '
          'téléphone.',
      'appSettings': "Paramètres de l'app",
      'askNotifications': 'Notifications',
      'askNotificationsBody':
          "Le réveil s'affiche dans une notification, avec Arrêter et "
          'Répéter.',
      'continue': 'Continuer',
      'later': 'Plus tard',
      'androidOnly': 'Le réveil sonne seulement sur un téléphone Android.',
      'stop': 'Arrêter',
      'snoozeFor': 'Répéter · {m} min',
      'phoneSound': 'Sonnerie du téléphone',
      'starting': 'Démarrage…',
      'held': 'Après l’appel',
      'missed': 'Réveil manqué',
      'backup': 'Réveil (secours)',
      'stopped': 'Réveil arrêté',
      'snoozed': 'Sonne à nouveau dans {m} min',
      'deleted': 'Réveil supprimé',
      'tooMany': 'Cela fait assez de réveils.',
    },
  };
}
