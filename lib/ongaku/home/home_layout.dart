/*
 *     Ondéa — a music app based on Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';

/// The sections of Accueil the user can show, hide and move.
enum HomeSection {
  moods,
  recap,
  resume,
  mixes,
  discoveries,
  // Breeze 3.1: the releases of the followed artists and of those heard
  // most, one section (2.3 to 3.0 had a second one, `sorties`, see
  // [HomeLayout.read]).
  releases,
  because,
  recent,
  replay,
  radios,
  // Breeze 2.1: new episodes of the subscriptions (nothing without any).
  podcasts;

  static HomeSection? byName(Object? name) {
    for (final section in values) {
      if (section.name == name) return section;
    }
    return null;
  }

  IconData get icon => switch (this) {
    moods => Icons.mood_rounded,
    recap => Icons.auto_awesome_rounded,
    resume => Icons.history_rounded,
    mixes => Icons.queue_music_rounded,
    discoveries => Icons.explore_rounded,
    releases => Icons.new_releases_rounded,
    because => Icons.recommend_rounded,
    recent => Icons.schedule_rounded,
    replay => Icons.replay_rounded,
    radios => Icons.radio_rounded,
    podcasts => Icons.podcasts_rounded,
  };
}

/// Order of the sections and those that are hidden.
@immutable
class HomeLayout {
  const HomeLayout(this.order, this.hidden);

  /// Accueil as it comes: the radios are there to be added.
  static const standard = HomeLayout(HomeSection.values, {HomeSection.radios});

  /// Every section, in the user's order.
  final List<HomeSection> order;
  final Set<HomeSection> hidden;

  List<HomeSection> get visible => [
    for (final s in order)
      if (!hidden.contains(s)) s,
  ];

  bool get isStandard =>
      listEquals(order, standard.order) && setEquals(hidden, standard.hidden);

  HomeLayout toggled(HomeSection section) => HomeLayout(
    order,
    hidden.contains(section)
        ? ({...hidden}..remove(section))
        : {...hidden, section},
  );

  /// [from] moved to [to], [to] counted once [from] is out of the list.
  HomeLayout moved(int from, int to) {
    final list = [...order];
    final item = list.removeAt(from);
    list.insert(to.clamp(0, list.length), item);
    return HomeLayout(list, hidden);
  }

  /// Reads what was saved; sections added by a later version take their
  /// standard place and state.
  ///
  /// Breeze 3.1: « Sorties de vos artistes » (`sorties`) joined
  /// « Nouveautés de vos artistes » (`releases`). A save that has both
  /// keeps one: shown when either was shown, at the place of the first
  /// shown one (else of the first one); hidden only when both were.
  static HomeLayout read(Object? savedOrder, Object? savedHidden) {
    if (savedOrder is! List) return standard;
    final hiddenNames = {
      if (savedHidden is List)
        for (final name in savedHidden) name,
    };
    final names = [...savedOrder];
    final merged = [
      for (final name in names)
        if (name == HomeSection.releases.name || name == _sortiesName) name,
    ];
    var releasesHidden = hiddenNames.contains(HomeSection.releases.name);
    if (merged.isNotEmpty) {
      final shown = merged.where((n) => !hiddenNames.contains(n));
      final keep = shown.isNotEmpty ? shown.first : merged.first;
      final at = names.indexOf(keep);
      names
        ..removeWhere(
          (n) => n == HomeSection.releases.name || n == _sortiesName,
        )
        ..insert(
          names.take(at).where((n) => !merged.contains(n)).length,
          HomeSection.releases.name,
        );
      releasesHidden = shown.isEmpty;
    }
    final order = <HomeSection>[];
    for (final name in names) {
      final section = HomeSection.byName(name);
      if (section != null && !order.contains(section)) order.add(section);
    }
    final hidden = <HomeSection>{
      for (final name in hiddenNames)
        if (name != HomeSection.releases.name) ?HomeSection.byName(name),
      if (releasesHidden) HomeSection.releases,
    };
    for (final section in HomeSection.values) {
      if (order.contains(section)) continue;
      // After the section it follows in the standard Accueil.
      final standardIndex = HomeSection.values.indexOf(section);
      final before = standardIndex == 0
          ? -1
          : order.indexOf(HomeSection.values[standardIndex - 1]);
      order.insert(before + 1, section);
      if (standard.hidden.contains(section)) hidden.add(section);
    }
    return HomeLayout(List.unmodifiable(order), Set.unmodifiable(hidden));
  }

  /// The section of 2.3 to 3.0 that [HomeSection.releases] took in.
  static const _sortiesName = 'sorties';

  List<String> get orderNames => [for (final s in order) s.name];
  List<String> get hiddenNames => [for (final s in hidden) s.name];
}

/// Accueil's layout, kept in the settings box (so it joins backups).
class OndeaHomeLayout {
  OndeaHomeLayout._();

  static const _orderKey = 'ondeaHomeOrder';
  static const _hiddenKey = 'ondeaHomeHidden';

  static final layout = ValueNotifier<HomeLayout>(_load());

  static HomeLayout _load() {
    if (!Hive.isBoxOpen('settings')) return HomeLayout.standard;
    final box = Hive.box('settings');
    return HomeLayout.read(box.get(_orderKey), box.get(_hiddenKey));
  }

  /// Reads the box again (after a restored backup).
  static void reload() => layout.value = _load();

  static void set(HomeLayout value) {
    layout.value = value;
    if (!Hive.isBoxOpen('settings')) return;
    final box = Hive.box('settings');
    if (value.isStandard) {
      box
        ..delete(_orderKey)
        ..delete(_hiddenKey);
    } else {
      box
        ..put(_orderKey, value.orderNames)
        ..put(_hiddenKey, value.hiddenNames);
    }
  }
}

/// Words of the Accueil editor.
class HomeLayoutStrings {
  const HomeLayoutStrings._(this._values);

  final Map<String, String> _values;

  static HomeLayoutStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static HomeLayoutStrings forLanguage(String code) =>
      HomeLayoutStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key] ?? key;

  String get title => _t('title');
  String get customize => _t('customize');
  String get help => _t('help');
  String get reset => _t('reset');
  String get shown => _t('shown');
  String get hidden => _t('hidden');
  String section(HomeSection section) => _t(section.name);

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Home',
      'customize': 'Customize Home',
      'help':
          'Tick the sections to show and drag them into the order you like.',
      'reset': 'Restore the original Home',
      'shown': 'Shown',
      'hidden': 'Hidden',
      'moods': 'Moods and moments',
      'recap': 'Your year in music',
      'resume': 'Pick up where you left off',
      'mixes': 'Mixes for you',
      'discoveries': 'Discover Weekly',
      'releases': 'New from your artists',
      'because': 'Because you listened to…',
      'recent': 'Recently played',
      'replay': 'Replay',
      'radios': 'Radio stations',
      'podcasts': 'Podcasts',
    },
    'fr': {
      'title': 'Accueil',
      'customize': "Personnaliser l'accueil",
      'help':
          'Cochez les rubriques à afficher et faites-les glisser dans '
          "l'ordre que vous préférez.",
      'reset': "Rétablir l'accueil d'origine",
      'shown': 'Affichée',
      'hidden': 'Masquée',
      'moods': 'Humeurs et moments',
      'recap': 'Votre année en musique',
      'resume': 'Reprendre',
      'mixes': 'Mixes pour vous',
      'discoveries': 'Découvertes de la semaine',
      'releases': 'Nouveautés de vos artistes',
      'because': 'Parce que vous avez écouté…',
      'recent': 'Écouté récemment',
      'replay': 'Replay',
      'radios': 'Radios',
      'podcasts': 'Podcasts',
    },
    'es': {
      'title': 'Inicio',
      'customize': 'Personalizar Inicio',
      'help':
          'Marca las secciones que quieres ver y arrástralas al orden que '
          'prefieras.',
      'reset': 'Restablecer el Inicio original',
      'shown': 'Visible',
      'hidden': 'Oculta',
      'moods': 'Estados de ánimo y momentos',
      'recap': 'Tu año en música',
      'resume': 'Continuar',
      'mixes': 'Mixes para ti',
      'discoveries': 'Descubrimientos de la semana',
      'releases': 'Novedades de tus artistas',
      'because': 'Porque escuchaste…',
      'recent': 'Escuchado recientemente',
      'replay': 'Replay',
      'radios': 'Radios',
      'podcasts': 'Podcasts',
    },
  };
}
