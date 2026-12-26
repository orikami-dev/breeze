/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/database/playlists.db.dart';
import 'package:musify/ongaku/explore/explore_browse_page.dart'
    show chartColors, exploreLanguageOf;
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_loader.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_page.dart' show exploreChartPath;
import 'package:musify/ongaku/explore/explore_tiles.dart' show gradientForColor;
import 'package:musify/ongaku/explore/explore_widgets.dart'
    show ondeaPlaylistPath, ondeaVisibleExploreItems, openExploreItem;
import 'package:musify/ongaku/home/home_shelves.dart';
import 'package:musify/ongaku/l10n/auto_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart'
    show ondeaExplorePath;
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_tiles.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Breeze 3.0 (tv10): Explorer on a TV. A hero (the newest release, else
/// the charts), then shelves: Nouveautés, Classements, Humeurs et moments
/// and Genres (the car's tiles), YouTube Music's own list, then Musify's
/// playlists by theme. The same sources as the phone's Explore (cache
/// first, then the network).
class BreezeTvExplorePage extends StatelessWidget {
  const BreezeTvExplorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final language = exploreLanguageOf(context);
    final auto = AutoStrings.forLanguage(
      Localizations.localeOf(context).languageCode,
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ValueListenableBuilder<bool>(
        valueListenable: offlineMode,
        builder: (context, offline, _) => BreezeTvPage(
          children: [
            _releases(context, language, offline),
            _charts(context),
            if (!offline) ...[
              breezeTvMoodShelf(
                context,
                key: const ValueKey('breeze-tv-explore-moods'),
                title: auto.moods,
                root: ondeaExplorePath,
              ),
              breezeTvGenreShelf(
                context,
                key: const ValueKey('breeze-tv-explore-genres'),
                title: auto.genres,
              ),
              _categories(context, language),
            ],
            for (final theme in const [
              PlaylistTheme.moods,
              PlaylistTheme.charts,
              PlaylistTheme.hipHop,
              PlaylistTheme.party,
              PlaylistTheme.rock,
              PlaylistTheme.world,
            ])
              _themeRow(context, theme),
            BreezeTvHint(TvStrings.of(context).remoteHint),
          ],
        ),
      ),
    );
  }

  /// The hero and the Nouveautés shelf, from the same data.
  Widget _releases(BuildContext context, String language, bool offline) {
    if (offline) return _column(_chartHero(context), null);
    return ExploreLoader<List<ExploreSection>>(
      cacheKey: ExploreKeys.releases(language),
      read: cachedSections,
      fetch: () => ondeaExploreSource.newReleases(language),
      save: saveSections,
      isEmpty: (sections) => sections.isEmpty,
      loading: (context) => _column(_chartHero(context), null),
      failed: (context, retry) => _column(_chartHero(context), null),
      builder: (context, sections, stale) {
        final section = sections.first;
        final items = ondeaVisibleExploreItems(section.items);
        final first = items.firstOrNull;
        final strings = NavigationStrings.of(context);
        final hero = first == null
            ? _chartHero(context)
            : BreezeTvHero(
                artwork: OngakuCoverImage(first.image),
                eyebrow: TvStrings.of(context).newRelease,
                title: first.title,
                subtitle: first.subtitle,
                buttons: [
                  BreezeTvButton(
                    key: const ValueKey('breeze-tv-hero-play'),
                    autofocus: true,
                    icon: Icons.open_in_full_rounded,
                    label: TvStrings.of(context).open,
                    onTap: () =>
                        openExploreItem(context, first, section: section),
                  ),
                  BreezeTvButton(
                    key: const ValueKey('breeze-tv-hero-open'),
                    icon: Icons.new_releases_rounded,
                    label: strings.newReleases,
                    onTap: () => context.push('$ondeaExplorePath/releases'),
                  ),
                ],
              );
        return _column(
          hero,
          _itemsRow(
            context,
            key: const ValueKey('breeze-tv-explore-releases'),
            title: strings.newReleases,
            section: section,
            items: items,
          ),
        );
      },
    );
  }

  static Widget _column(Widget hero, Widget? row) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [hero, ?row],
  );

  Widget _charts(BuildContext context) {
    final strings = NavigationStrings.of(context);
    const codes = ['FR', 'ZZ', 'US', 'GB', 'BE', 'CA', 'DE', 'JP'];
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-explore-charts'),
      title: strings.charts,
      itemCount: codes.length,
      itemWidth: TvMetrics.wideCard,
      height: BreezeTvCard.shelfHeight(
        context,
        width: TvMetrics.wideCard,
        aspectRatio: 1.6,
      ),
      itemBuilder: (context, index) {
        final code = codes[index];
        final title = code == 'ZZ'
            ? strings.topWorld
            : strings.topCountry(strings.country(code));
        return BreezeTvCard(
          key: ValueKey('breeze-tv-chart-$code'),
          width: TvMetrics.wideCard,
          aspectRatio: 1.6,
          artwork: BreezeTvTileArt(
            colors: chartColors(code),
            icon: Icons.leaderboard_rounded,
            badge: code == 'ZZ' ? 'TOP' : code,
            label: title,
          ),
          title: title,
          subtitle: strings.charts,
          onTap: () => context.push(exploreChartPath(code)),
        );
      },
    );
  }

  /// YouTube Music's own list of genres and moods, once it is there.
  Widget _categories(BuildContext context, String language) {
    return ExploreLoader<List<ExploreCategory>>(
      cacheKey: ExploreKeys.moods(language),
      read: cachedCategories,
      fetch: () => ondeaExploreSource.moodsAndGenres(language),
      save: saveCategories,
      isEmpty: (categories) => categories.isEmpty,
      loading: (context) => const SizedBox.shrink(),
      failed: (context, retry) => const SizedBox.shrink(),
      builder: (context, categories, stale) => breezeTvTileShelf(
        context,
        key: const ValueKey('breeze-tv-explore-categories'),
        title: TvStrings.of(context).browse,
        tiles: [
          for (final (i, category) in categories.indexed)
            (
              title: category.title,
              icon: Icons.music_note_rounded,
              colors: gradientForColor(category.color, seed: i),
              open: () => context.push(
                '$ondeaExplorePath/category/'
                '${Uri.encodeComponent(category.params)}',
                extra: category,
              ),
            ),
        ],
      ),
    );
  }

  Widget _itemsRow(
    BuildContext context, {
    Key? key,
    required String title,
    required ExploreSection section,
    required List<ExploreItem> items,
  }) {
    return BreezeTvRow.shelf(
      key: key,
      title: title,
      itemCount: items.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final item = items[index];
        void open() => openExploreItem(context, item, section: section);
        return BreezeTvCard(
          artwork: OngakuCoverImage(item.image),
          title: item.title,
          subtitle: item.subtitle,
          round: item.kind == ExploreKind.artist,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: item.title,
            subtitle: item.subtitle,
            artwork: OngakuCoverImage(item.image),
            actions: item.kind == ExploreKind.song
                ? breezeTvSongActions(context, item.toSongMap())
                : breezeTvCollectionActions(context, open: open),
          ),
        );
      },
    );
  }

  Widget _themeRow(BuildContext context, PlaylistTheme theme) {
    final items = playlistsForTheme(playlistsDB, theme);
    return BreezeTvRow.shelf(
      key: ValueKey('breeze-tv-explore-theme-${theme.name}'),
      title: OngakuStrings.of(context).themeTitle(theme),
      itemCount: items.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final playlist = items[index];
        final id = playlist['ytid']?.toString() ?? '';
        final title = playlist['title']?.toString() ?? '';
        void open() {
          if (id.isNotEmpty) context.push(ondeaPlaylistPath(context, id));
        }

        return BreezeTvCard(
          artwork: OngakuCoverImage(playlist['image']?.toString()),
          title: title,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: title,
            artwork: OngakuCoverImage(playlist['image']?.toString()),
            actions: breezeTvCollectionActions(context, open: open),
          ),
        );
      },
    );
  }
}

/// The hero when no release is known: the charts of France and the world.
/// The same widget as the release's hero, so the remote stays on its
/// button when the releases arrive.
BreezeTvHero _chartHero(BuildContext context) {
  final strings = NavigationStrings.of(context);
  return BreezeTvHero(
    artwork: BreezeTvTileArt(
      colors: chartColors('FR'),
      icon: Icons.leaderboard_rounded,
      badge: 'FR',
    ),
    eyebrow: strings.charts,
    title: strings.topCountry(strings.country('FR')),
    buttons: [
      BreezeTvButton(
        key: const ValueKey('breeze-tv-hero-play'),
        autofocus: true,
        icon: Icons.open_in_full_rounded,
        label: TvStrings.of(context).open,
        onTap: () => context.push(exploreChartPath('FR')),
      ),
      BreezeTvButton(
        key: const ValueKey('breeze-tv-hero-open'),
        icon: Icons.public_rounded,
        label: strings.topWorld,
        onTap: () => context.push(exploreChartPath('ZZ')),
      ),
    ],
  );
}
