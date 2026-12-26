/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.3: one Accueil for the TV and the car.
///
/// The TV draws its own pages (lib/ongaku/tv/), Android Auto draws the
/// car's from a list of rows (ongaku_auto_browser.dart): the two screens
/// cannot be one page, but which rows Accueil has, their order, their
/// titles and what is in them are decided here once, for both.
library;

import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/home/artist_news.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/l10n/auto_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/reco_strings.dart';
import 'package:musify/ongaku/reco/reco_home.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/listening_stats_utils.dart';

/// The sections a TV and a car have a row for (the year recap and Replay
/// are pages of the phone).
const bigScreenSections = {
  HomeSection.mixes,
  HomeSection.resume,
  HomeSection.moods,
  HomeSection.discoveries,
  HomeSection.releases,
  HomeSection.because,
  HomeSection.recent,
  HomeSection.radios,
  HomeSection.podcasts,
};

/// The two that stay at the top.
const _start = [HomeSection.mixes, HomeSection.resume];

/// The sections that need the network: left out offline, where nothing in
/// them would open.
const _onlineSections = {
  HomeSection.moods,
  HomeSection.discoveries,
  HomeSection.releases,
  HomeSection.because,
  HomeSection.radios,
};

/// The rows of Accueil, top to bottom; « Vos playlists » comes after them.
///
/// Where one starts to listen comes first whatever the order of
/// « Personnaliser l'accueil »: the mixes, then Reprendre (the other way
/// round with [resumeFirst], when the car has a queue to go on with).
/// Android Auto's media card suggests the first songs it finds from the
/// top. Then the user's order, without the hidden sections; the mixes stay
/// when both of the first two are hidden, so that there is always something
/// to play at the top.
List<HomeSection> bigScreenHome(
  HomeLayout layout, {
  bool resumeFirst = false,
  bool offline = false,
}) {
  final visible = [
    for (final section in layout.visible)
      if (bigScreenSections.contains(section) &&
          !(offline && _onlineSections.contains(section)))
        section,
  ];
  final first = [
    for (final section in resumeFirst ? _start.reversed : _start)
      if (visible.contains(section)) section,
  ];
  return [
    if (first.isEmpty) HomeSection.mixes else ...first,
    for (final section in visible)
      if (!_start.contains(section)) section,
  ];
}

/// The sections as the TV's « Personnaliser l'accueil » lists them, the
/// hidden ones too: the two that stay at the top, then the user's order.
List<HomeSection> bigScreenOrder(HomeLayout layout) => [
  ..._start,
  for (final section in layout.order)
    if (bigScreenSections.contains(section) && !_start.contains(section))
      section,
];

/// Whether [section] can be moved (the first two stay at the top).
bool bigScreenMovable(HomeSection section) => !_start.contains(section);

/// [layout] with [section] one place up ([by] -1) or down (1) in
/// [bigScreenOrder]; the same layout when it cannot go further. The
/// phone's own sections keep their place among the others.
HomeLayout bigScreenMoved(HomeLayout layout, HomeSection section, int by) {
  final shown = bigScreenOrder(layout);
  final at = shown.indexOf(section);
  final to = at + by;
  if (at < 0 || to < 0 || to >= shown.length) return layout;
  final neighbour = shown[to];
  if (!bigScreenMovable(section) || !bigScreenMovable(neighbour)) {
    return layout;
  }
  final order = [...layout.order]..remove(section);
  order.insert(order.indexOf(neighbour) + (by > 0 ? 1 : 0), section);
  return HomeLayout(order, layout.hidden);
}

/// The title of a row, in the language [code]. « Parce que vous avez
/// écouté » takes its song's title from the row itself.
String bigScreenTitle(HomeSection section, String code) {
  final nav = NavigationStrings.forLanguage(code);
  final auto = AutoStrings.forLanguage(code);
  return switch (section) {
    HomeSection.mixes => nav.mixesForYou,
    HomeSection.resume => nav.resume,
    HomeSection.moods => auto.moods,
    HomeSection.discoveries => RecoStrings.forLanguage(code).discoveries,
    HomeSection.releases => nav.newFromArtists,
    HomeSection.recent => nav.recentlyPlayed,
    HomeSection.radios => auto.favouriteStations,
    HomeSection.podcasts => auto.newEpisodes,
    _ => HomeLayoutStrings.forLanguage(code).section(section),
  };
}

/// Reprendre: the favourites, then the playlists and albums heard lately,
/// as on the phone.
List<ResumeShortcut> bigScreenResume() => ondeaRankResume(
  buildResumeShortcuts(
    liked: userLikedSongsList.value,
    recent: userRecentlyPlayed.value,
    topSongs: const [],
    customPlaylists: userCustomPlaylists.value,
    likedPlaylists: userLikedPlaylists.value,
    localCount: 0,
  ),
);

/// « Vos playlists »: those [resume] does not show already.
List<Map> bigScreenPlaylists(List<ResumeShortcut> resume) {
  final shown = {
    for (final shortcut in resume)
      if (shortcut.kind == ResumeKind.playlist) shortcut.id,
  };
  return [
    for (final playlist in [
      ...getUserCustomPlaylists(),
      ...getLikedPlaylistItems(),
    ])
      if (bigScreenPlaylistId(playlist) case final id
          when id.isNotEmpty && !shown.contains(id))
        playlist,
  ];
}

String bigScreenPlaylistId(Map playlist) =>
    (playlist['ytid'] ?? playlist['id'])?.toString() ?? '';

/// « Nouveautés de vos artistes »: the followed artists' and those of the
/// artists heard most, joined.
List<ArtistNews> bigScreenReleases(HomeFeed? feed) => mergeArtistNews(
  BreezeSorties.state.value.releases,
  feed?.releases ?? const [],
  now: DateTime.now(),
);

/// The feed behind the mixes, the discoveries, the releases and « Parce
/// que vous avez écouté »: the phone Home's.
HomeFeedController bigScreenFeed({HomeFeedSource? source}) =>
    HomeFeedController(
      topSongs: _topSongs,
      recent: () => userRecentlyPlayed.value,
      isOffline: () => offlineMode.value,
      source: source,
      reco: ondeaHomeReco,
    );

List _topSongs() {
  final monthKey = listeningStatsMonthKey(DateTime.now());
  final month = listeningStatsService.monthTopSongs(monthKey, limit: 30);
  if (month.length >= 8) return month;
  return [...month, ...listeningStatsService.yearTopSongs()];
}
