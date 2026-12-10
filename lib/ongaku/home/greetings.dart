/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

/// Breeze 2.3: the greetings of Home's large title, in French and English.
///
/// Pure: the time, the language, what the app knows ([GreetingContext]) and
/// the greeting shown last time go in, one greeting comes out. The same
/// inputs always give the same greeting (the random part is seeded with the
/// day and the part of the day), so the title does not change at each
/// rebuild. Other languages have no pool: [pickGreeting] returns null and
/// Home keeps its translated « good morning » of the hour.

/// Parts of the day, by local hour.
enum GreetingPeriod {
  /// 0–5 h.
  night,

  /// 5–8 h.
  earlyMorning,

  /// 8–12 h.
  morning,

  /// 12–14 h.
  lunch,

  /// 14–18 h.
  afternoon,

  /// 18–22 h.
  evening,

  /// 22–24 h.
  lateEvening;

  static GreetingPeriod of(DateTime time) {
    final h = time.hour;
    if (h < 5) return night;
    if (h < 8) return earlyMorning;
    if (h < 12) return morning;
    if (h < 14) return lunch;
    if (h < 18) return afternoon;
    if (h < 22) return evening;
    return lateEvening;
  }

  /// The hour this part of the day starts at.
  int get startHour => const [0, 5, 8, 12, 14, 18, 22][index];
}

/// The next time the part of the day changes after [time].
DateTime nextGreetingChange(DateTime time) {
  final period = GreetingPeriod.of(time);
  if (period == GreetingPeriod.lateEvening) {
    return DateTime(time.year, time.month, time.day + 1);
  }
  final next = GreetingPeriod.values[period.index + 1];
  return DateTime(time.year, time.month, time.day, next.startHour);
}

/// Things the app knows cheaply, each one only when it is fresh.
enum GreetingFlag {
  /// The first opening of the day.
  firstToday,

  /// Opened again later the same day.
  comingBack,

  /// Not opened for a long time.
  longAbsence,

  /// No connection (or offline mode).
  offline,

  /// Music heard several days in a row.
  streak,

  /// A lot of music heard this week.
  busyWeek,

  /// Today's « Mix du jour » is ready.
  mixReady,

  /// New releases from followed artists, not opened yet.
  newReleases,
}

/// Flags that win over the rest most of the time; the others only now and
/// then (they would otherwise come back every day).
const _strongFlags = {GreetingFlag.longAbsence, GreetingFlag.comingBack};

/// Chance that an active flag's greeting is chosen.
double _flagChance(GreetingFlag flag) => switch (flag) {
  GreetingFlag.longAbsence => 0.95,
  GreetingFlag.comingBack => 0.7,
  GreetingFlag.newReleases || GreetingFlag.mixReady => 0.45,
  GreetingFlag.streak || GreetingFlag.busyWeek => 0.35,
  GreetingFlag.offline => 0.4,
  GreetingFlag.firstToday => 0.25,
};

class GreetingContext {
  const GreetingContext([this.flags = const {}]);

  final Set<GreetingFlag> flags;
}

/// What a greeting is.
enum GreetingKind {
  /// The usual greeting of the hour: the most likely.
  classic,

  /// A day, a season, a mood: shown now and then.
  special,

  /// Tied to a [GreetingFlag]: wins when the flag is fresh.
  context,

  /// A date of the year (1 January, 21 June...): wins that day.
  date,
}

/// One greeting and when it may show. Empty sets mean « any ».
class Greeting {
  const Greeting(
    this.id,
    this.text, {
    this.kind = GreetingKind.special,
    this.periods = const {},
    this.weekdays = const {},
    this.months = const {},
    this.date,
    this.flag,
    this.weight = 1,
  });

  /// Stable id (`fr.bonjour`), to avoid showing the same one twice.
  final String id;
  final String text;
  final GreetingKind kind;
  final Set<GreetingPeriod> periods;

  /// [DateTime.monday] … [DateTime.sunday].
  final Set<int> weekdays;
  final Set<int> months;

  /// (month, first day, last day).
  final (int, int, int)? date;
  final GreetingFlag? flag;
  final int weight;

  bool fits(DateTime time, GreetingContext context) {
    if (periods.isNotEmpty && !periods.contains(GreetingPeriod.of(time))) {
      return false;
    }
    if (weekdays.isNotEmpty && !weekdays.contains(time.weekday)) return false;
    if (months.isNotEmpty && !months.contains(time.month)) return false;
    final date = this.date;
    if (date != null) {
      final (month, from, to) = date;
      if (time.month != month || time.day < from || time.day > to) {
        return false;
      }
    }
    if (flag != null && !context.flags.contains(flag)) return false;
    return true;
  }
}

/// Seed of the random part: the same for a whole part of a day.
int greetingSeed(DateTime time, String language) {
  final period = GreetingPeriod.of(time);
  var seed = time.year * 1000 + _dayOfYear(time);
  seed = seed * 10 + period.index;
  for (final unit in language.codeUnits) {
    seed = (seed * 31 + unit) & 0x7fffffff;
  }
  return seed;
}

int _dayOfYear(DateTime time) =>
    DateTime.utc(
      time.year,
      time.month,
      time.day,
    ).difference(DateTime.utc(time.year)).inDays +
    1;

/// The key of a part of a day (`2026-12-10/3`): a greeting stays the same
/// while it does not change.
String greetingSlot(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)}'
      '/${GreetingPeriod.of(time).index}';
}

/// The greetings of [language] (`fr`, `en`), or null.
List<Greeting>? greetingPool(String language) => switch (language) {
  'fr' => frenchGreetings,
  'en' => englishGreetings,
  _ => null,
};

/// The greeting for [time] in [language], or null when the language has
/// no pool. [avoid] (the id shown last time) is skipped when another one
/// fits. [seed] defaults to [greetingSeed].
Greeting? pickGreeting({
  required DateTime time,
  required String language,
  GreetingContext context = const GreetingContext(),
  String? avoid,
  int? seed,
}) {
  final pool = greetingPool(language);
  if (pool == null) return null;
  final random = math.Random(seed ?? greetingSeed(time, language));
  final fitting = [
    for (final g in pool)
      if (g.fits(time, context)) g,
  ];

  List<Greeting> kind(GreetingKind kind) => [
    for (final g in fitting)
      if (g.kind == kind) g,
  ];

  // A date of the year wins.
  final dates = kind(GreetingKind.date);
  if (dates.isNotEmpty) return _weighted(dates, random, avoid);

  // Fresh context: strong flags first, each with its own chance.
  final contexts = kind(GreetingKind.context);
  final flags = {for (final g in contexts) g.flag!}.toList()
    ..sort((a, b) {
      final strong =
          (_strongFlags.contains(b) ? 1 : 0) -
          (_strongFlags.contains(a) ? 1 : 0);
      return strong != 0 ? strong : a.index - b.index;
    });
  for (final flag in flags) {
    if (random.nextDouble() < _flagChance(flag)) {
      return _weighted(
        [
          for (final g in contexts)
            if (g.flag == flag) g,
        ],
        random,
        avoid,
      );
    }
  }

  // The greeting of the hour most of the time, a special one sometimes.
  final classics = kind(GreetingKind.classic);
  final specials = kind(GreetingKind.special);
  final special = specials.isNotEmpty && random.nextDouble() < 0.4;
  if (special || classics.isEmpty) {
    return _weighted(specials.isEmpty ? fitting : specials, random, avoid);
  }
  return _weighted(classics, random, avoid);
}

Greeting _weighted(List<Greeting> list, math.Random random, String? avoid) {
  final choices = list.length > 1
      ? [
          for (final g in list)
            if (g.id != avoid) g,
        ]
      : list;
  final total = choices.fold<int>(0, (sum, g) => sum + g.weight);
  var pick = random.nextInt(total);
  for (final g in choices) {
    pick -= g.weight;
    if (pick < 0) return g;
  }
  return choices.last;
}

// The pools. Short (a large title: 22 characters where possible, 28 at
// most), warm, never negative, nothing that guesses the user's life. French
// uses « vous » when a pronoun is needed and no adjective agreeing with the
// user.

const _night = {GreetingPeriod.night};
const _early = {GreetingPeriod.earlyMorning};
const _mornings = {GreetingPeriod.earlyMorning, GreetingPeriod.morning};
const _morning = {GreetingPeriod.morning};
const _lunch = {GreetingPeriod.lunch};
const _afternoon = {GreetingPeriod.afternoon};
const _evening = {GreetingPeriod.evening};
const _late = {GreetingPeriod.lateEvening};
const _evenings = {GreetingPeriod.evening, GreetingPeriod.lateEvening};
const _lateAndNight = {GreetingPeriod.lateEvening, GreetingPeriod.night};
const _daytime = {
  GreetingPeriod.morning,
  GreetingPeriod.lunch,
  GreetingPeriod.afternoon,
};
const _untilLunch = {
  GreetingPeriod.earlyMorning,
  GreetingPeriod.morning,
  GreetingPeriod.lunch,
};
const _awake = {
  GreetingPeriod.earlyMorning,
  GreetingPeriod.morning,
  GreetingPeriod.lunch,
  GreetingPeriod.afternoon,
  GreetingPeriod.evening,
};

const _winter = {12, 1, 2};
const _spring = {3, 4, 5};
const _summer = {6, 7, 8};
const _autumn = {9, 10, 11};
const _weekend = {DateTime.saturday, DateTime.sunday};

// dart format off
const frenchGreetings = <Greeting>[
  // Classic, by the hour.
  Greeting('fr.bonjour', 'Bonjour', kind: GreetingKind.classic, periods: _mornings, weight: 4),
  Greeting('fr.belle_matinee', 'Belle matinée', kind: GreetingKind.classic, periods: _morning),
  Greeting('fr.bonne_matinee', 'Bonne matinée', kind: GreetingKind.classic, periods: _morning),
  Greeting('fr.bon_appetit', 'Bon appétit', kind: GreetingKind.classic, periods: _lunch, weight: 2),
  Greeting('fr.bonjour_midi', 'Bonjour', kind: GreetingKind.classic, periods: _lunch),
  Greeting('fr.bon_apres_midi', 'Bon après-midi', kind: GreetingKind.classic, periods: _afternoon, weight: 3),
  Greeting('fr.bel_apres_midi', 'Bel après-midi', kind: GreetingKind.classic, periods: _afternoon),
  Greeting('fr.bonsoir', 'Bonsoir', kind: GreetingKind.classic, periods: _evenings, weight: 4),
  Greeting('fr.belle_soiree', 'Belle soirée', kind: GreetingKind.classic, periods: _evening),
  Greeting('fr.bonne_soiree', 'Bonne soirée', kind: GreetingKind.classic, periods: _evening),
  Greeting('fr.douce_soiree', 'Douce soirée', kind: GreetingKind.classic, periods: _late),
  Greeting('fr.bonsoir_nuit', 'Bonsoir', kind: GreetingKind.classic, periods: _night, weight: 2),
  Greeting('fr.douce_nuit', 'Douce nuit', kind: GreetingKind.classic, periods: _lateAndNight),

  // Now and then, by the hour.
  Greeting('fr.bien_dormi', 'Bien dormi ?', periods: _mornings),
  Greeting('fr.deja_debout', 'Déjà debout ?', periods: _early),
  Greeting('fr.son_du_matin', 'Le son du matin', periods: _mornings),
  Greeting('fr.doux_reveil', 'Doux réveil', periods: _early),
  Greeting('fr.cafe_titre', 'Un café, un titre ?', periods: _mornings),
  Greeting('fr.matin_musique', 'Matin en musique', periods: _morning),
  Greeting('fr.belle_journee', 'Belle journée à vous', periods: _morning),
  Greeting('fr.pause_musique', 'Pause musique ?', periods: {GreetingPeriod.lunch, GreetingPeriod.afternoon}),
  Greeting('fr.midi_musique', 'Midi en musique', periods: _lunch),
  Greeting('fr.petit_cafe', 'Un petit café ?', periods: _afternoon),
  Greeting('fr.suite_musique', 'La suite en musique', periods: _afternoon),
  Greeting('fr.encore_titre', 'Encore un titre ?', periods: {GreetingPeriod.afternoon, GreetingPeriod.lateEvening}),
  Greeting('fr.son_du_soir', 'Le son du soir', periods: _evening),
  Greeting('fr.soiree_musique', 'Soirée musique ?', periods: _evening),
  Greeting('fr.on_se_detend', 'On se détend ?', periods: _evenings),
  Greeting('fr.dernier_titre', 'Un dernier titre ?', periods: _late),
  Greeting('fr.peu_de_calme', 'Un peu de calme ?', periods: _late),
  Greeting('fr.nuit_blanche', 'Nuit blanche ?', periods: _night),
  Greeting('fr.encore_debout', 'Encore debout ?', periods: _night),
  Greeting('fr.musique_de_nuit', 'Musique de nuit', periods: _night),
  Greeting('fr.titre_nuit', 'Un titre pour la nuit', periods: _lateAndNight),

  // Now and then, any time of the day.
  Greeting('fr.un_peu_musique', 'Un peu de musique ?', periods: _awake),
  Greeting('fr.on_ecoute_quoi', 'On écoute quoi ?', periods: _awake),
  Greeting('fr.place_au_son', 'Place au son', periods: _awake),
  Greeting('fr.bon_tempo', 'Le bon tempo', periods: _daytime),
  Greeting('fr.montez_le_son', 'Montez le son', periods: _daytime),
  Greeting('fr.bonne_ecoute', 'Bonne écoute', periods: _awake),
  Greeting('fr.on_reprend', 'On reprend ?', periods: _awake),
  Greeting('fr.envie_musique', 'Envie de musique ?', periods: _awake),

  // Days of the week.
  Greeting('fr.bon_lundi', 'Bon lundi', periods: _untilLunch, weekdays: {DateTime.monday}, weight: 3),
  Greeting('fr.bonne_semaine', 'Bonne semaine', periods: _untilLunch, weekdays: {DateTime.monday}, weight: 2),
  Greeting('fr.bon_mardi', 'Bon mardi', periods: _untilLunch, weekdays: {DateTime.tuesday}, weight: 2),
  Greeting('fr.deja_mercredi', 'Déjà mercredi', periods: _daytime, weekdays: {DateTime.wednesday}, weight: 2),
  Greeting('fr.bon_jeudi', 'Bon jeudi', periods: _untilLunch, weekdays: {DateTime.thursday}, weight: 2),
  Greeting('fr.enfin_vendredi', 'Enfin vendredi', periods: _awake, weekdays: {DateTime.friday}, weight: 3),
  Greeting('fr.bon_vendredi', 'Bon vendredi', periods: _untilLunch, weekdays: {DateTime.friday}, weight: 2),
  Greeting('fr.bon_weekend', 'Bon week-end', periods: _evenings, weekdays: {DateTime.friday}, weight: 3),
  Greeting('fr.bon_samedi', 'Bon samedi', periods: _awake, weekdays: {DateTime.saturday}, weight: 3),
  Greeting('fr.samedi_musique', 'Samedi en musique', periods: _daytime, weekdays: {DateTime.saturday}, weight: 2),
  Greeting('fr.bon_dimanche', 'Bon dimanche', periods: _awake, weekdays: {DateTime.sunday}, weight: 3),
  Greeting('fr.dimanche_douceur', 'Dimanche en douceur', periods: _daytime, weekdays: {DateTime.sunday}, weight: 2),
  Greeting('fr.beau_weekend', 'Beau week-end', periods: _daytime, weekdays: _weekend),

  // Seasons.
  Greeting('fr.musique_au_chaud', 'Musique au chaud', periods: _awake, months: _winter),
  Greeting('fr.bel_hiver', 'Bel hiver', periods: _daytime, months: _winter),
  Greeting('fr.air_printemps', 'Un air de printemps', periods: _daytime, months: _spring),
  Greeting('fr.beau_printemps', 'Beau printemps', periods: _daytime, months: _spring),
  Greeting('fr.air_ete', 'Un air d’été', periods: _awake, months: _summer),
  Greeting('fr.bel_ete', 'Bel été', periods: _daytime, months: _summer),
  Greeting('fr.soir_ete', 'Douce soirée d’été', periods: _evenings, months: _summer),
  Greeting('fr.douceur_automne', 'Douceur d’automne', periods: _awake, months: _autumn),
  Greeting('fr.bel_automne', 'Bel automne', periods: _daytime, months: _autumn),
  Greeting('fr.fin_annee', 'Belle fin d’année', periods: _awake, date: (12, 15, 30)),

  // Dates of the year.
  Greeting('fr.bonne_annee', 'Bonne année', kind: GreetingKind.date, date: (1, 1, 3)),
  Greeting('fr.jour_en_plus', 'Un jour en plus', kind: GreetingKind.date, date: (2, 29, 29)),
  Greeting('fr.premier_printemps', 'Bonjour le printemps', kind: GreetingKind.date, periods: _awake, date: (3, 20, 20)),
  Greeting('fr.fete_musique', 'Fête de la musique', kind: GreetingKind.date, date: (6, 21, 21)),
  Greeting('fr.journee_musique', 'Journée de la musique', kind: GreetingKind.date, periods: _awake, date: (10, 1, 1)),
  Greeting('fr.dernier_jour', 'Dernier jour de l’an', kind: GreetingKind.date, periods: _daytime, date: (12, 31, 31)),
  Greeting('fr.bon_reveillon', 'Bon réveillon', kind: GreetingKind.date, periods: _evenings, date: (12, 31, 31)),

  // What the app knows.
  Greeting('fr.nouvelle_journee', 'Nouvelle journée', kind: GreetingKind.context, periods: _mornings, flag: GreetingFlag.firstToday),
  Greeting('fr.belle_journee_ctx', 'Belle journée', kind: GreetingKind.context, periods: _mornings, flag: GreetingFlag.firstToday),
  Greeting('fr.bon_retour', 'Bon retour', kind: GreetingKind.context, flag: GreetingFlag.comingBack),
  Greeting('fr.re_bonjour', 'Re-bonjour', kind: GreetingKind.context, periods: _daytime, flag: GreetingFlag.comingBack),
  Greeting('fr.re_bonsoir', 'Re-bonsoir', kind: GreetingKind.context, periods: _evenings, flag: GreetingFlag.comingBack),
  Greeting('fr.de_retour', 'De retour en musique', kind: GreetingKind.context, flag: GreetingFlag.comingBack),
  Greeting('fr.longtemps', 'Ça faisait longtemps', kind: GreetingKind.context, flag: GreetingFlag.longAbsence, weight: 2),
  Greeting('fr.vous_revoila', 'Vous revoilà', kind: GreetingKind.context, flag: GreetingFlag.longAbsence),
  Greeting('fr.hors_ligne', 'Musique hors ligne', kind: GreetingKind.context, flag: GreetingFlag.offline),
  Greeting('fr.vos_titres', 'Vos titres, partout', kind: GreetingKind.context, flag: GreetingFlag.offline),
  Greeting('fr.fidele', 'Fidèle au rendez-vous', kind: GreetingKind.context, flag: GreetingFlag.streak),
  Greeting('fr.en_rythme', 'Toujours en rythme', kind: GreetingKind.context, flag: GreetingFlag.streak),
  Greeting('fr.belle_semaine', 'Semaine en musique', kind: GreetingKind.context, flag: GreetingFlag.busyWeek),
  Greeting('fr.quelle_semaine', 'Quelle semaine !', kind: GreetingKind.context, flag: GreetingFlag.busyWeek),
  Greeting('fr.mix_attend', 'Votre mix vous attend', kind: GreetingKind.context, flag: GreetingFlag.mixReady),
  Greeting('fr.nouveau_mix', 'Nouveau mix du jour', kind: GreetingKind.context, flag: GreetingFlag.mixReady),
  Greeting('fr.du_nouveau', 'Du nouveau pour vous', kind: GreetingKind.context, flag: GreetingFlag.newReleases),
  Greeting('fr.quoi_de_neuf', 'Quoi de neuf ?', kind: GreetingKind.context, flag: GreetingFlag.newReleases),
];

const englishGreetings = <Greeting>[
  // Classic, by the hour.
  Greeting('en.good_morning', 'Good morning', kind: GreetingKind.classic, periods: _mornings, weight: 4),
  Greeting('en.morning', 'Morning', kind: GreetingKind.classic, periods: _morning),
  Greeting('en.hello_lunch', 'Hello', kind: GreetingKind.classic, periods: _lunch, weight: 2),
  Greeting('en.enjoy_lunch', 'Enjoy your lunch', kind: GreetingKind.classic, periods: _lunch),
  Greeting('en.good_afternoon', 'Good afternoon', kind: GreetingKind.classic, periods: _afternoon, weight: 4),
  Greeting('en.afternoon', 'Afternoon', kind: GreetingKind.classic, periods: _afternoon),
  Greeting('en.good_evening', 'Good evening', kind: GreetingKind.classic, periods: _evenings, weight: 4),
  Greeting('en.evening', 'Evening', kind: GreetingKind.classic, periods: _evening),
  Greeting('en.hello_night', 'Hello', kind: GreetingKind.classic, periods: _night, weight: 2),
  Greeting('en.night_owl', 'Hello, night owl', kind: GreetingKind.classic, periods: _night),

  // Now and then, by the hour.
  Greeting('en.sleep_well', 'Sleep well?', periods: _mornings),
  Greeting('en.up_early', 'Up early?', periods: _early),
  Greeting('en.rise_shine', 'Rise and shine', periods: _early),
  Greeting('en.first_light', 'First light', periods: _early),
  Greeting('en.coffee_song', 'Coffee and a song?', periods: _mornings),
  Greeting('en.morning_tunes', 'Morning tunes', periods: _morning),
  Greeting('en.lovely_morning', 'Lovely morning', periods: _morning),
  Greeting('en.music_break', 'Music break?', periods: {GreetingPeriod.lunch, GreetingPeriod.afternoon}),
  Greeting('en.midday_music', 'Midday music', periods: _lunch),
  Greeting('en.tea_tune', 'Tea and a tune?', periods: _afternoon),
  Greeting('en.afternoon_tunes', 'Afternoon tunes', periods: _afternoon),
  Greeting('en.keep_going', 'Keep it going', periods: _afternoon),
  Greeting('en.one_more', 'One more song?', periods: {GreetingPeriod.afternoon, GreetingPeriod.lateEvening}),
  Greeting('en.evening_tunes', 'Evening tunes', periods: _evening),
  Greeting('en.unwind', 'Time to unwind?', periods: _evenings),
  Greeting('en.lovely_evening', 'Lovely evening', periods: _evening),
  Greeting('en.one_last', 'One last song?', periods: _late),
  Greeting('en.winding_down', 'Winding down?', periods: _late),
  Greeting('en.soft_sounds', 'Soft sounds tonight', periods: _late),
  Greeting('en.still_up', 'Still up?', periods: _night),
  Greeting('en.late_tunes', 'Late night tunes', periods: _lateAndNight),
  Greeting('en.quiet_hours', 'Quiet hours', periods: _night),
  Greeting('en.midnight_music', 'Midnight music', periods: _night),

  // Now and then, any time of the day.
  Greeting('en.whats_playing', 'What’s playing?', periods: _awake),
  Greeting('en.turn_it_up', 'Turn it up', periods: _daytime),
  Greeting('en.press_play', 'Press play', periods: _awake),
  Greeting('en.music_time', 'Music time', periods: _awake),
  Greeting('en.your_sound', 'Find your sound', periods: _daytime),
  Greeting('en.hey_there', 'Hey there', periods: _awake),
  Greeting('en.mood_music', 'Feel like music?', periods: _awake),
  Greeting('en.enjoy', 'Enjoy the music', periods: _awake),

  // Days of the week.
  Greeting('en.happy_monday', 'Happy Monday', periods: _untilLunch, weekdays: {DateTime.monday}, weight: 3),
  Greeting('en.fresh_week', 'A fresh week', periods: _untilLunch, weekdays: {DateTime.monday}, weight: 2),
  Greeting('en.happy_tuesday', 'Happy Tuesday', periods: _untilLunch, weekdays: {DateTime.tuesday}, weight: 2),
  Greeting('en.midweek', 'Midweek already', periods: _daytime, weekdays: {DateTime.wednesday}, weight: 2),
  Greeting('en.happy_thursday', 'Happy Thursday', periods: _untilLunch, weekdays: {DateTime.thursday}, weight: 2),
  Greeting('en.friday_last', 'Friday at last', periods: _awake, weekdays: {DateTime.friday}, weight: 3),
  Greeting('en.happy_friday', 'Happy Friday', periods: _untilLunch, weekdays: {DateTime.friday}, weight: 2),
  Greeting('en.good_weekend', 'Have a good weekend', periods: _evenings, weekdays: {DateTime.friday}, weight: 3),
  Greeting('en.happy_saturday', 'Happy Saturday', periods: _awake, weekdays: {DateTime.saturday}, weight: 3),
  Greeting('en.saturday_sounds', 'Saturday sounds', periods: _daytime, weekdays: {DateTime.saturday}, weight: 2),
  Greeting('en.happy_sunday', 'Happy Sunday', periods: _awake, weekdays: {DateTime.sunday}, weight: 3),
  Greeting('en.slow_sunday', 'Slow Sunday', periods: _daytime, weekdays: {DateTime.sunday}, weight: 2),
  Greeting('en.weekend_mode', 'Weekend mode', periods: _daytime, weekdays: _weekend),

  // Seasons.
  Greeting('en.cosy_tunes', 'Cosy winter tunes', periods: _awake, months: _winter),
  Greeting('en.hello_winter', 'Hello, winter', periods: _daytime, months: _winter),
  Greeting('en.hello_spring', 'Hello, spring', periods: _daytime, months: _spring),
  Greeting('en.spring_air', 'Spring is in the air', periods: _daytime, months: _spring),
  Greeting('en.summer_sounds', 'Summer sounds', periods: _awake, months: _summer),
  Greeting('en.summer_evening', 'Summer evening', periods: _evenings, months: _summer),
  Greeting('en.autumn_tunes', 'Autumn tunes', periods: _awake, months: _autumn),
  Greeting('en.golden_autumn', 'Golden autumn', periods: _daytime, months: _autumn),
  Greeting('en.year_end', 'Nearly a new year', periods: _awake, date: (12, 15, 30)),

  // Dates of the year.
  Greeting('en.new_year', 'Happy New Year', kind: GreetingKind.date, date: (1, 1, 3)),
  Greeting('en.bonus_day', 'A bonus day', kind: GreetingKind.date, date: (2, 29, 29)),
  Greeting('en.first_spring', 'First day of spring', kind: GreetingKind.date, periods: _awake, date: (3, 20, 20)),
  Greeting('en.music_day', 'World Music Day', kind: GreetingKind.date, date: (6, 21, 21)),
  Greeting('en.intl_music_day', 'Happy Music Day', kind: GreetingKind.date, periods: _awake, date: (10, 1, 1)),
  Greeting('en.last_day', 'Last day of the year', kind: GreetingKind.date, periods: _daytime, date: (12, 31, 31)),
  Greeting('en.new_years_eve', 'New Year’s Eve', kind: GreetingKind.date, periods: _evenings, date: (12, 31, 31)),

  // What the app knows.
  Greeting('en.brand_new_day', 'A brand new day', kind: GreetingKind.context, periods: _mornings, flag: GreetingFlag.firstToday),
  Greeting('en.welcome_back', 'Welcome back', kind: GreetingKind.context, flag: GreetingFlag.comingBack),
  Greeting('en.back_for_more', 'Back for more?', kind: GreetingKind.context, flag: GreetingFlag.comingBack),
  Greeting('en.hello_again', 'Hello again', kind: GreetingKind.context, flag: GreetingFlag.comingBack),
  Greeting('en.long_time', 'Long time no see', kind: GreetingKind.context, flag: GreetingFlag.longAbsence, weight: 2),
  Greeting('en.been_a_while', 'It’s been a while', kind: GreetingKind.context, flag: GreetingFlag.longAbsence),
  Greeting('en.offline', 'Your music, offline', kind: GreetingKind.context, flag: GreetingFlag.offline),
  Greeting('en.on_a_roll', 'On a roll', kind: GreetingKind.context, flag: GreetingFlag.streak),
  Greeting('en.keeping_beat', 'Keeping the beat', kind: GreetingKind.context, flag: GreetingFlag.streak),
  Greeting('en.big_week', 'Big week of music', kind: GreetingKind.context, flag: GreetingFlag.busyWeek),
  Greeting('en.what_a_week', 'What a week!', kind: GreetingKind.context, flag: GreetingFlag.busyWeek),
  Greeting('en.mix_ready', 'Your mix is ready', kind: GreetingKind.context, flag: GreetingFlag.mixReady),
  Greeting('en.fresh_mix', 'A fresh mix for you', kind: GreetingKind.context, flag: GreetingFlag.mixReady),
  Greeting('en.new_music', 'New music for you', kind: GreetingKind.context, flag: GreetingFlag.newReleases),
  Greeting('en.fresh_releases', 'Fresh releases', kind: GreetingKind.context, flag: GreetingFlag.newReleases),
];
// dart format on

/// Builds the flags from plain facts, so it is tested without the app.
///
/// [lastOpen] is the previous opening of the app (null the first time);
/// [daySeconds] the seconds heard on each of the last days, today first.
Set<GreetingFlag> greetingFlags({
  required DateTime now,
  DateTime? lastOpen,
  bool offline = false,
  List<int> daySeconds = const [],
  bool mixReady = false,
  int newReleases = 0,
}) {
  final flags = <GreetingFlag>{};
  if (lastOpen != null) {
    final away = now.difference(lastOpen);
    final sameDay =
        lastOpen.year == now.year &&
        lastOpen.month == now.month &&
        lastOpen.day == now.day;
    if (away >= greetingLongAbsence) {
      flags.add(GreetingFlag.longAbsence);
    } else if (!sameDay) {
      flags.add(GreetingFlag.firstToday);
    } else if (away >= greetingComingBackAfter) {
      flags.add(GreetingFlag.comingBack);
    }
  } else {
    flags.add(GreetingFlag.firstToday);
  }
  if (offline) flags.add(GreetingFlag.offline);
  // Days in a row with music, counted from yesterday (today may not have
  // started yet).
  var streak = 0;
  for (var i = 1; i < daySeconds.length; i++) {
    if (daySeconds[i] < greetingStreakDaySeconds) break;
    streak++;
  }
  if (streak >= greetingStreakDays) flags.add(GreetingFlag.streak);
  final week = daySeconds.take(7).fold<int>(0, (sum, s) => sum + s);
  if (week >= greetingBusyWeekSeconds) flags.add(GreetingFlag.busyWeek);
  if (mixReady) flags.add(GreetingFlag.mixReady);
  if (newReleases > 0) flags.add(GreetingFlag.newReleases);
  return flags;
}

/// Away this long: « Ça faisait longtemps ».
const greetingLongAbsence = Duration(days: 12);

/// Opened again the same day after this long: « Bon retour ».
const greetingComingBackAfter = Duration(hours: 3);

/// A day counts in a streak from 10 minutes of music.
const greetingStreakDaySeconds = 600;

/// Days in a row (before today) for a streak.
const greetingStreakDays = 4;

/// Music heard in the last 7 days for « Belle semaine d'écoute ».
const greetingBusyWeekSeconds = 8 * 3600;
