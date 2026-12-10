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
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/database/playlists.db.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/explore/explore_browse_page.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_loader.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/explore/explore_widgets.dart';
import 'package:musify/ongaku/explore/tile_art.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/home/home_shelves.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/navigation/ondea_skeleton.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Countries offered for the charts, the world first.
const exploreChartCountries = [
  'ZZ', 'FR', 'BE', 'CH', 'CA', 'US', 'GB', 'IE', 'DE', 'AT', 'ES', 'IT', //
  'PT', 'NL', 'SE', 'NO', 'DK', 'FI', 'PL', 'TR', 'BR', 'MX', 'AR', 'CO', //
  'JP', 'KR', 'IN', 'ID', 'AU', 'ZA', 'NG', 'EG',
];

/// The country picked under "Autres pays" (Hive `settings`).
const _countryKey = 'ondeaChartCountry';

String? _savedCountry() {
  if (!Hive.isBoxOpen('settings')) return null;
  final value = Hive.box('settings').get(_countryKey);
  return value is String && exploreChartCountries.contains(value)
      ? value
      : null;
}

/// Path of a chart page in the Explore tab.
String exploreChartPath(String country) =>
    '$ondeaExplorePath/chart/${exploreCountry(country)}';

/// The Explore tab: charts by country, new releases, genres and moods as
/// big coloured tiles, then Musify's own playlists by theme.
class OndeaExplorePage extends StatefulWidget {
  const OndeaExplorePage({super.key});

  @override
  State<OndeaExplorePage> createState() => _OndeaExplorePageState();
}

class _OndeaExplorePageState extends State<OndeaExplorePage> {
  String? _country = _savedCountry();

  Future<void> _pickCountry() async {
    final strings = NavigationStrings.of(context);
    final picked = await showOndeaModalSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) =>
          _CountrySheet(selected: _country, title: strings.chooseCountry),
    );
    if (picked == null || !mounted) return;
    if (picked != 'FR' && picked != 'ZZ') {
      setState(() => _country = picked);
      if (Hive.isBoxOpen('settings')) {
        await Hive.box('settings').put(_countryKey, picked);
      }
    }
    if (mounted) await context.push(exploreChartPath(picked));
  }

  @override
  Widget build(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final language = exploreLanguageOf(context);

    return Scaffold(
      body: ValueListenableBuilder<bool>(
        valueListenable: offlineMode,
        builder: (context, offline, _) => CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(child: OngakuLargeTitle(title: strings.explore)),
            if (offline)
              SliverToBoxAdapter(
                child: OndeaNotice(
                  icon: Icons.cloud_off_rounded,
                  message: strings.exploreOffline,
                ),
              ),
            SliverToBoxAdapter(
              child: OngakuSectionTitle(title: strings.charts),
            ),
            SliverToBoxAdapter(child: _chartCards(context)),
            SliverToBoxAdapter(child: _newReleases(context, language)),
            // Ondéa: world radios shelf (zone sources).
            const SliverToBoxAdapter(
              child: OndeaRadioShelf(seeAllPath: '$ondeaExplorePath/radio'),
            ),
            // Breeze 2.1: Musique libre (Audius, Jamendo).
            const SliverToBoxAdapter(child: FreeMusicShelf()),
            SliverToBoxAdapter(
              child: OngakuSectionTitle(title: strings.genresAndMoods),
            ),
            SliverToBoxAdapter(child: _categories(context, language)),
            SliverToBoxAdapter(
              child: OngakuSectionTitle(title: strings.curated),
            ),
            for (final theme in const [
              PlaylistTheme.moods,
              PlaylistTheme.charts,
              PlaylistTheme.hipHop,
              PlaylistTheme.party,
              PlaylistTheme.rock,
              PlaylistTheme.world,
            ])
              SliverToBoxAdapter(child: _themeShelf(context, theme)),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
            const OndeaBottomInset(),
          ],
        ),
      ),
    );
  }

  Widget _chartCards(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final margin = ongakuPageMargin(context);
    final country = _country;
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final cards = [
      ('FR', strings.topCountry(strings.country('FR'))),
      ('ZZ', strings.topWorld),
      if (country != null && country != 'FR' && country != 'ZZ')
        (country, strings.topCountry(strings.country(country))),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: SizedBox(
            height: 132 * textScale,
            child: Row(
              children: [
                for (final (index, (code, title)) in cards.indexed) ...[
                  if (index > 0) const SizedBox(width: 12),
                  Expanded(
                    child: ExploreChartCard(
                      key: ValueKey('ondea-chart-$code'),
                      title: title,
                      caption: strings.charts,
                      badge: code == 'ZZ' ? 'TOP' : code,
                      colors: chartColors(code),
                      onTap: () => context.push(exploreChartPath(code)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
          child: OndeaPillButton(
            label: strings.otherCountries,
            icon: Icons.public_rounded,
            trailingIcon: Icons.expand_more_rounded,
            onTap: _pickCountry,
          ),
        ),
      ],
    );
  }

  Widget _newReleases(BuildContext context, String language) {
    final strings = NavigationStrings.of(context);
    return ExploreLoader<List<ExploreSection>>(
      cacheKey: ExploreKeys.releases(language),
      read: cachedSections,
      fetch: () => ondeaExploreSource.newReleases(language),
      save: saveSections,
      isEmpty: (sections) => sections.isEmpty,
      loading: (context) =>
          OndeaSkeletonShelf(itemWidth: exploreSquareWidth(context)),
      failed: (context, retry) => const SizedBox.shrink(),
      builder: (context, sections, stale) => ExploreShelf(
        section: sections.first,
        title: strings.newReleases,
        onSeeAll: () => context.push('$ondeaExplorePath/releases'),
      ),
    );
  }

  Widget _categories(BuildContext context, String language) {
    final strings = NavigationStrings.of(context);
    return ExploreLoader<List<ExploreCategory>>(
      cacheKey: ExploreKeys.moods(language),
      read: cachedCategories,
      fetch: () => ondeaExploreSource.moodsAndGenres(language),
      save: saveCategories,
      isEmpty: (categories) => categories.isEmpty,
      loading: (context) => const _TileGridSkeleton(),
      // Ondéa's own genres when YouTube Music's list cannot be read.
      failed: (context, retry) => OndeaTileGrid(
        itemCount: ondeaGenres.length,
        itemBuilder: (context, index) {
          final genre = ondeaGenres[index];
          return OndeaGradientTile(
            title: strings.genre(genre.key),
            colors: genre.colors,
            // Breeze 2.3: the covers of the genre's playlists.
            art: TileArtRequest.search('genre:${genre.key}', genre.query),
            onTap: () => context.push('$ondeaExplorePath/genre/${genre.key}'),
          );
        },
      ),
      builder: (context, categories, stale) {
        final groups = <String?, List<ExploreCategory>>{};
        for (final category in categories) {
          groups.putIfAbsent(category.group, () => []).add(category);
        }
        // Each tile gets its own colour seed across the groups.
        final offsets = <String?, int>{};
        var count = 0;
        for (final entry in groups.entries) {
          offsets[entry.key] = count;
          count += entry.value.length;
        }
        final margin = ongakuPageMargin(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, entry) in groups.entries.indexed) ...[
              if (entry.key != null && groups.length > 1)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    index == 0 ? 0 : 20,
                    margin,
                    10,
                  ),
                  child: Text(
                    entry.key!,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: 0.6),
                    ),
                  ),
                ),
              OndeaTileGrid(
                itemCount: entry.value.length,
                itemBuilder: (context, i) {
                  final category = entry.value[i];
                  return OndeaGradientTile(
                    title: category.title,
                    colors: gradientForColor(
                      category.color,
                      seed: offsets[entry.key]! + i,
                    ),
                    // Breeze 2.3: the covers of the category's page.
                    art: TileArtRequest.category(category.params, language),
                    onTap: () => context.push(
                      '$ondeaExplorePath/category/'
                      '${Uri.encodeComponent(category.params)}',
                      extra: category,
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _themeShelf(BuildContext context, PlaylistTheme theme) {
    final items = playlistsForTheme(playlistsDB, theme);
    if (items.isEmpty) return const SizedBox.shrink();
    final width = exploreSquareWidth(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            ongakuPageMargin(context),
            10,
            ongakuPageMargin(context),
            10,
          ),
          child: Text(
            OngakuStrings.of(context).themeTitle(theme),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        OngakuShelf(
          height: width + 30 * textScale,
          itemWidth: width,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final playlist = items[index];
            final id = playlist['ytid']?.toString() ?? '';
            return OngakuSquareTile(
              artwork: OngakuCoverImage(playlist['image']?.toString()),
              title: playlist['title']?.toString() ?? '',
              onTap: id.isEmpty
                  ? null
                  : () => context.push(ondeaPlaylistPath(context, id)),
            );
          },
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class _TileGridSkeleton extends StatelessWidget {
  const _TileGridSkeleton();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: OndeaShimmer(
        child: OndeaTileGrid(
          itemCount: 8,
          itemBuilder: (_, _) => const OndeaSkeletonBox(radius: 18),
        ),
      ),
    );
  }
}

class _CountrySheet extends StatelessWidget {
  const _CountrySheet({required this.selected, required this.title});

  final String? selected;
  final String title;

  @override
  Widget build(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.7;
    final codes = [...exploreChartCountries]
      ..sort((a, b) {
        if (a == 'ZZ') return -1;
        if (b == 'ZZ') return 1;
        return strings.country(a).compareTo(strings.country(b));
      });
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              title,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: codes.length,
              itemBuilder: (context, index) {
                final code = codes[index];
                final isSelected = code == selected;
                return ListTile(
                  key: ValueKey('ondea-country-$code'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(strings.country(code)),
                  trailing: isSelected
                      ? Icon(Icons.check_rounded, color: colorScheme.primary)
                      : null,
                  onTap: () => Navigator.of(context).pop(code),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
