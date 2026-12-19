/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_loader.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/explore/explore_widgets.dart';
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/ongaku/navigation/ondea_skeleton.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/playlists_manager.dart'
    show getPlaylistInfoForWidget;
import 'package:musify/utilities/flutter_toast.dart';

/// The language YouTube Music answers in: the app's.
String exploreLanguageOf(BuildContext context) =>
    exploreLanguage(Localizations.maybeLocaleOf(context)?.languageCode);

/// A page of playlists, releases or songs behind an Explore tile: a mood
/// or genre, a chart, the new releases, or a search. A coloured header with
/// the title and a play button, then the sections (in grids when there are
/// few of them, in shelves otherwise).
class ExploreBrowsePage extends StatelessWidget {
  const ExploreBrowsePage({
    super.key,
    required this.title,
    required this.colors,
    required this.cacheKey,
    required this.fetch,
    this.icon,
    this.shufflePlay = false,
  });

  /// A YouTube Music mood or genre.
  factory ExploreBrowsePage.category({
    required String language,
    required String params,
    required String title,
    int? color,
  }) => ExploreBrowsePage(
    title: title,
    colors: gradientForColor(color, seed: title.length),
    cacheKey: ExploreKeys.category(params, language),
    fetch: () => ondeaExploreSource.category(params, language),
    shufflePlay: true,
  );

  /// The charts of a country (`ZZ`: the world).
  factory ExploreBrowsePage.chart({
    required String language,
    required String country,
    required String title,
  }) {
    final code = exploreCountry(country);
    return ExploreBrowsePage(
      title: title,
      colors: chartColors(code),
      icon: Icons.trending_up_rounded,
      cacheKey: ExploreKeys.charts(code, language),
      fetch: () => ondeaExploreSource.charts(code, language),
    );
  }

  /// New albums and singles.
  factory ExploreBrowsePage.releases({
    required String language,
    required String title,
  }) => ExploreBrowsePage(
    title: title,
    colors: const [Color(0xFFFF2D55), Color(0xFF8E2DE2)],
    icon: Icons.new_releases_rounded,
    cacheKey: ExploreKeys.releases(language),
    fetch: () => ondeaExploreSource.newReleases(language),
  );

  /// One of Ondéa's own genre tiles: a playlist search.
  factory ExploreBrowsePage.genre({
    required OndeaGenre genre,
    required String title,
    required String resultsTitle,
  }) => ExploreBrowsePage(
    title: title,
    colors: genre.colors,
    cacheKey: ExploreKeys.search(genre.query),
    fetch: () => searchSections(genre.query, resultsTitle),
    shufflePlay: true,
  );

  /// A Home mood chip: YouTube Music's matching mood page, or a search.
  factory ExploreBrowsePage.mood({
    required String language,
    required OndeaMood mood,
    required String title,
    required String resultsTitle,
  }) => ExploreBrowsePage(
    title: title,
    colors: mood.colors,
    icon: mood.icon,
    cacheKey: 'ondea_explore_mood_v1_${language}_${mood.key}',
    fetch: () => loadMoodSections(mood, language, resultsTitle: resultsTitle),
    shufflePlay: true,
  );

  final String title;
  final List<Color> colors;
  final IconData? icon;
  final String cacheKey;
  final Future<List<ExploreSection>> Function() fetch;

  /// Moods and genres play their first playlist shuffled; charts and
  /// releases in order.
  final bool shufflePlay;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ExploreLoader<List<ExploreSection>>(
        cacheKey: cacheKey,
        read: cachedSections,
        fetch: fetch,
        save: saveSections,
        isEmpty: (sections) => sections.isEmpty,
        loading: (context) => _scroll(context, const [
          SliverToBoxAdapter(child: _GridSkeleton()),
        ], null),
        failed: (context, retry) => _scroll(context, [
          SliverToBoxAdapter(
            child: OndeaNotice(
              icon: Icons.wifi_off_rounded,
              message: NavigationStrings.of(context).loadFailed,
              action: NavigationStrings.of(context).retry,
              onAction: retry,
            ),
          ),
        ], null),
        builder: (context, sections, stale) {
          final grids = sections.length <= 2;
          return _scroll(context, [
            if (stale)
              SliverToBoxAdapter(
                child: OndeaNotice(
                  icon: Icons.cloud_off_rounded,
                  message: NavigationStrings.of(context).cachedNotice,
                ),
              ),
            for (final section in sections)
              SliverToBoxAdapter(
                child: grids
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (section.title.isNotEmpty)
                            OngakuSectionTitle(
                              title: section.title,
                              shrinkToFit: true,
                            )
                          else
                            const SizedBox(height: 20),
                          ExploreGrid(section: section),
                        ],
                      )
                    : ExploreShelf(section: section),
              ),
          ], sections);
        },
      ),
    );
  }

  Widget _scroll(
    BuildContext context,
    List<Widget> slivers,
    List<ExploreSection>? sections,
  ) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: _Header(
            title: title,
            colors: colors,
            icon: icon,
            onPlay: sections == null || sections.isEmpty
                ? null
                : () => _play(context, sections),
          ),
        ),
        ...slivers,
        const SliverToBoxAdapter(child: SizedBox(height: 40)),
        const OndeaBottomInset(),
      ],
    );
  }

  Future<void> _play(
    BuildContext context,
    List<ExploreSection> sections,
  ) async {
    final strings = NavigationStrings.of(context);
    final songs = await exploreBrowseSongs(
      sections,
      onFetch: () => showToast(context, strings.moodMixStarting),
    );
    if (!context.mounted) return;
    if (songs == null) {
      showToast(context, context.l10n!.error);
      return;
    }
    await ondeaPlaySongs(context, songs, shuffle: shufflePlay);
  }
}

/// Breeze 3.1: what the play button of a browse page plays (the phone's
/// and the TV's): its songs when it has at least three, else those of its
/// first playlist or album ([onFetch] runs before they are read). Null
/// when there is nothing to play.
Future<List<Map>?> exploreBrowseSongs(
  List<ExploreSection> sections, {
  VoidCallback? onFetch,
}) async {
  final items = [for (final section in sections) ...section.items];
  // Breeze 2.3: a mix made for the mood: « Ne plus proposer » applies.
  final songs = OndeaFiltres.proposals([
    for (final item in items)
      if (item.kind == ExploreKind.song) item.toSongMap(),
  ]);
  if (songs.length >= 3) return songs;
  final source = items
      .where(
        (i) => i.kind == ExploreKind.playlist || i.kind == ExploreKind.album,
      )
      .firstOrNull;
  if (source == null) return null;
  onFetch?.call();
  final info = await getPlaylistInfoForWidget(source.id);
  final list = info?['list'];
  return OndeaFiltres.proposals(
    list is List ? list.whereType<Map>().toList() : const <Map>[],
  );
}

/// The sections of a Home mood: YouTube Music's page for it, found in the
/// English "Moods & genres" list, or a playlist search.
Future<List<ExploreSection>> loadMoodSections(
  OndeaMood mood,
  String language, {
  required String resultsTitle,
}) async {
  final source = ondeaExploreSource;
  final key = ExploreKeys.moods('en');
  var categories = cachedCategories(key);
  if (categories == null) {
    try {
      categories = await source.moodsAndGenres('en');
      if (categories.isNotEmpty) await saveCategories(key, categories);
    } catch (_) {}
  }
  final match = categories == null ? null : matchMoodCategory(mood, categories);
  if (match != null) {
    try {
      final sections = await source.category(match.params, language);
      if (sections.isNotEmpty) return sections;
    } catch (_) {}
  }
  return searchSections(mood.query, resultsTitle);
}

/// Playlists found for [query], under [title] (the query itself is an
/// English search phrase, not a title to show).
Future<List<ExploreSection>> searchSections(String query, String title) async =>
    [
      for (final section in await ondeaExploreSource.searchPlaylists(query))
        ExploreSection(title: title, items: section.items),
    ];

/// The colours of a chart card and page.
List<Color> chartColors(String country) => switch (country) {
  'ZZ' => const [Color(0xFF1FA2FF), Color(0xFF12D8FA), Color(0xFF3F51B5)],
  'FR' => const [Color(0xFF0055A4), Color(0xFF6A5ACD), Color(0xFFEF4135)],
  _ => gradientForColor(null, seed: country.codeUnits.fold(0, (a, b) => a + b)),
};

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.colors,
    this.icon,
    this.onPlay,
  });

  final String title;
  final List<Color> colors;
  final IconData? icon;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final margin = ongakuPageMargin(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    final strings = NavigationStrings.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors.length == 1 ? [colors[0], colors[0]] : colors,
              ),
            ),
          ),
        ),
        // The colour melts into the page at the bottom.
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [background.withValues(alpha: 0), background],
                stops: const [0.84, 1],
              ),
            ),
          ),
        ),
        if (icon != null)
          Positioned(
            right: margin - 6,
            top: top + 26,
            child: Icon(
              icon,
              size: 92,
              color: Colors.white.withValues(alpha: 0.22),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(margin, top + 6, margin, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                button: true,
                label: strings.back,
                excludeSemantics: true,
                child: OngakuPressable(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.22),
                    ),
                    child: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 19,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 46),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  color: Colors.white,
                  fontSize: 34,
                  height: 1.08,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.1,
                  shadows: [Shadow(color: Color(0x40000000), blurRadius: 12)],
                ),
              ),
              const SizedBox(height: 14),
              AnimatedOpacity(
                opacity: onPlay == null ? 0.4 : 1,
                duration: OngakuMotion.quick,
                child: OndeaPillButton(
                  label: strings.playAll,
                  icon: Icons.play_arrow_rounded,
                  colors: [
                    Colors.black.withValues(alpha: 0.55),
                    Colors.black.withValues(alpha: 0.4),
                  ],
                  onTap: onPlay ?? () {},
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}

class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    final width = exploreSquareWidth(context);
    return Column(
      children: [
        OndeaSkeletonShelf(itemWidth: width),
        OndeaSkeletonShelf(itemWidth: width),
      ],
    );
  }
}
