/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show OndeaEmptyMessage;
import 'package:musify/ongaku/catalogues/catalogue_routes.dart';
import 'package:musify/ongaku/decouverte/decouverte_routes.dart';
import 'package:musify/ongaku/explore/explore_browse_page.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_page.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/focus/focus_page.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_layout_page.dart';
import 'package:musify/ongaku/home/home_widgets.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/radio/radio_page.dart';
import 'package:musify/ongaku/radio/radio_routes.dart';
import 'package:musify/ongaku/tv/tv_mode.dart' show BreezeTv;
import 'package:musify/ongaku/tv/tv_pages.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/screens/user_songs_page.dart';

/// Navigator of the Explore tab (branch 4).
final ondeaExploreNavigatorKey = GlobalKey<NavigatorState>();

/// Navigator of the TV's Radios (branch 5).
final breezeRadiosNavigatorKey = GlobalKey<NavigatorState>();

/// Home > mood chip, daily mix, downloads (offline).
List<GoRoute> ondeaHomeRoutes(PushPageBuilder pushPage) => [
  _moodRoute(pushPage),
  GoRoute(
    path: 'customize',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaHomeLayoutPage(), state: state),
  ),
  GoRoute(
    path: 'mix/:mixId',
    pageBuilder: (context, state) => pushPage(
      child: _songListPage(state.pathParameters['mixId'] ?? '', state.extra),
      state: state,
    ),
  ),
  // Breeze 2.3: Sorties, Mix du jour.
  ...breezeDecouverteRoutes(pushPage),
  // Breeze 2.5: « Concentration » (opened from the sleep timer's menu).
  ...breezeFocusRoutes(pushPage),
  GoRoute(
    path: 'offline',
    pageBuilder: (context, state) => pushPage(
      child: const UserSongsPage(page: 'offline'),
      state: state,
    ),
  ),
];

/// The Explore tab: its page, then charts, new releases, moods and genres,
/// playlists, and the artist and release pages ([shared]).
StatefulShellBranch ondeaExploreBranch({
  required PushPageBuilder pushPage,
  required PushPageBuilder rootPage,
  required List<RouteBase> shared,
}) => StatefulShellBranch(
  navigatorKey: ondeaExploreNavigatorKey,
  routes: [
    GoRoute(
      path: ondeaExplorePath,
      pageBuilder: (context, state) =>
          // Breeze 3.0: on a TV, the remote-first page (lib/ongaku/tv/).
          rootPage(
            child: breezeTvOr(BreezeTvRoot.explore, const OndeaExplorePage()),
            state: state,
          ),
      routes: [
        GoRoute(
          path: 'chart/:country',
          pageBuilder: (context, state) {
            final strings = NavigationStrings.of(context);
            final country = state.pathParameters['country'] ?? 'ZZ';
            return pushPage(
              child: ExploreBrowsePage.chart(
                language: exploreLanguageOf(context),
                country: country,
                title: country == 'ZZ'
                    ? strings.topWorld
                    : strings.topCountry(strings.country(country)),
              ),
              state: state,
            );
          },
        ),
        GoRoute(
          path: 'releases',
          pageBuilder: (context, state) => pushPage(
            child: ExploreBrowsePage.releases(
              language: exploreLanguageOf(context),
              title: NavigationStrings.of(context).newReleases,
            ),
            state: state,
          ),
        ),
        GoRoute(
          path: 'category/:params',
          pageBuilder: (context, state) {
            final extra = state.extra;
            final params = state.pathParameters['params'] ?? '';
            final category = extra is ExploreCategory ? extra : null;
            return pushPage(
              child: isSafeParams(params)
                  ? ExploreBrowsePage.category(
                      language: exploreLanguageOf(context),
                      params: params,
                      title:
                          category?.title ??
                          NavigationStrings.of(context).genresAndMoods,
                      color: category?.color,
                    )
                  : const OndeaNotFoundPage(),
              state: state,
            );
          },
        ),
        GoRoute(
          path: 'genre/:key',
          pageBuilder: (context, state) {
            final key = state.pathParameters['key'];
            final genre = ondeaGenres.where((g) => g.key == key).firstOrNull;
            return pushPage(
              child: genre == null
                  ? const OndeaNotFoundPage()
                  : ExploreBrowsePage.genre(
                      genre: genre,
                      title: NavigationStrings.of(context).genre(genre.key),
                      resultsTitle: NavigationStrings.of(context).playlists,
                    ),
              state: state,
            );
          },
        ),
        _moodRoute(pushPage),
        GoRoute(
          path: 'playlist/:playlistId',
          pageBuilder: (context, state) {
            final extra = state.extra;
            return pushPage(
              child: PlaylistPage(
                playlistId: state.pathParameters['playlistId'],
                playlistData: extra is Map
                    ? Map<String, dynamic>.from(extra)
                    : null,
              ),
              state: state,
            );
          },
        ),
        ...shared,
        // Ondéa: world radios under Explore (zone sources).
        ...ondeaRadioRoutes(pushPage),
        // Breeze 2.1: Musique libre (Audius, Jamendo) under Explore.
        ...freeMusicRoutes(pushPage),
      ],
    ),
  ],
);

/// Breeze 3.3: Radios, opened from the TV's rail. Elsewhere the link opens
/// Explorer > Radio.
StatefulShellBranch breezeRadiosBranch(PushPageBuilder rootPage) =>
    StatefulShellBranch(
      navigatorKey: breezeRadiosNavigatorKey,
      routes: [
        GoRoute(
          path: breezeRadiosPath,
          redirect: (context, state) =>
              BreezeTv.active.value ? null : '$ondeaExplorePath/radio',
          pageBuilder: (context, state) => rootPage(
            child: breezeTvOr(BreezeTvRoot.radios, const OndeaRadioPage()),
            state: state,
          ),
        ),
      ],
    );

GoRoute _moodRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'mood/:moodKey',
  pageBuilder: (context, state) {
    final mood = ondeaMoodByKey(state.pathParameters['moodKey'] ?? '');
    return pushPage(
      child: mood == null
          ? const OndeaNotFoundPage()
          : ExploreBrowsePage.mood(
              language: exploreLanguageOf(context),
              mood: mood,
              title: NavigationStrings.of(context).mood(mood.key),
              resultsTitle: NavigationStrings.of(context).playlists,
            ),
      state: state,
    );
  },
);

/// A daily mix or "Parce que tu as écouté": from the Home card that opened
/// it, or from the saved Home feed (a link or a restored page).
Widget _songListPage(String id, Object? extra) {
  return Builder(
    builder: (context) {
      final strings = NavigationStrings.of(context);
      if (extra is Map && extra['songs'] is List) {
        final songs = [
          for (final song in extra['songs'] as List) ?cleanSong(song),
        ];
        final number = extra['number'] is int ? extra['number'] as int : 1;
        return OndeaSongListPage(
          title: extra['title']?.toString() ?? strings.mix,
          subtitle: extra['subtitle']?.toString(),
          songs: songs,
          colors: mixColors(number),
          cover: _coverFor(id, number, songs),
        );
      }
      final list = HomeFeedCache.read()?.songList(id);
      if (list == null) return const OndeaNotFoundPage();
      final mix = list.mix;
      return OndeaSongListPage(
        title: mix != null
            ? strings.dailyMix(mix.number)
            : strings.becauseYouListened(list.seedTitle ?? ''),
        subtitle: mix == null || mix.artists.isEmpty
            ? null
            : strings.mixArtists(mix.artists.join(', ')),
        songs: list.songs,
        colors: mixColors(mix?.number ?? 2),
        cover: _coverFor(id, mix?.number ?? 2, list.songs),
      );
    },
  );
}

Widget _coverFor(String id, int number, List<Map<String, dynamic>> songs) =>
    MixCover(
      mix: HomeMix(id: id, number: number, artists: const [], songs: songs),
    );

/// A link to a page that does not exist (or no longer).
class OndeaNotFoundPage extends StatelessWidget {
  const OndeaNotFoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: _Back(),
            ),
            // Breeze 3.1: the shared empty state.
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: OndeaEmptyMessage(
                    icon: Icons.search_off_rounded,
                    title: NavigationStrings.of(context).nothingHere,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Back extends StatelessWidget {
  const _Back();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: NavigationStrings.of(context).back,
      onPressed: () => Navigator.of(context).maybePop(),
      icon: Icon(
        Icons.arrow_back_ios_new_rounded,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
