/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/bibliotheque/bibliotheque_routes.dart';
import 'package:musify/ongaku/decouverte/daily_mix_page.dart'
    show BreezeDailyMixTile;
import 'package:musify/ongaku/decouverte/sorties_page.dart'
    show BreezeSortiesShelf;
import 'package:musify/ongaku/filtres/offline_radio_card.dart';
import 'package:musify/ongaku/home/greeting_title.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/home/home_layout_page.dart'
    show ondeaHomeLayoutPath;
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/home/home_widgets.dart';
import 'package:musify/ongaku/invite/guest_widgets.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/ongaku/navigation/ondea_skeleton.dart';
import 'package:musify/ongaku/podcasts/podcast_widgets.dart'
    show PodcastHomeShelf;
import 'package:musify/ongaku/radio/radio_widgets.dart' show OndeaRadioShelf;
import 'package:musify/ongaku/reco/reco_home.dart';
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/stats/month_recap_banner.dart'
    show OndeaMonthRecapBanner;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/announcement_box.dart';
import 'package:musify/widgets/song_artwork.dart';

/// Ondéa's Accueil: a large greeting of the hour with the statistics and
/// settings buttons, mood chips, six "Reprendre" shortcuts, then "Mixes
/// pour toi" (with the shuffle mix), "Nouveautés de tes artistes", "Parce
/// que tu as écouté", "Écouté récemment" and Replay.
///
/// The network shelves show their last saved copy at once (Hive) and are
/// refreshed in the background; pull down to refresh them now. Offline, the
/// page keeps what works without a connection (downloads, local files,
/// playlists).
class OngakuHomePage extends StatefulWidget {
  const OngakuHomePage({super.key, this.source});

  /// Where the feed comes from; Musify's recommendations by default.
  final HomeFeedSource? source;

  @override
  State<OngakuHomePage> createState() => _OngakuHomePageState();
}

class _OngakuHomePageState extends State<OngakuHomePage> {
  late final HomeFeedController _feed = HomeFeedController(
    topSongs: _topSongs,
    recent: () => userRecentlyPlayed.value,
    isOffline: () => offlineMode.value,
    source: widget.source,
    // Ondéa: mixes and discoveries from the taste profile.
    reco: ondeaHomeReco,
  );
  final _scrolled = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    _feed.addListener(_onFeed);
    offlineMode.addListener(_onOfflineMode);
    OndeaReco.changes.addListener(_onFeed);
    OndeaHomeLayout.layout.addListener(_onFeed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _feed.refresh();
    });
  }

  @override
  void dispose() {
    _feed
      ..removeListener(_onFeed)
      ..dispose();
    offlineMode.removeListener(_onOfflineMode);
    OndeaReco.changes.removeListener(_onFeed);
    OndeaHomeLayout.layout.removeListener(_onFeed);
    _scrolled.dispose();
    super.dispose();
  }

  void _onFeed() {
    if (mounted) setState(() {});
  }

  void _onOfflineMode() {
    if (!offlineMode.value) _feed.refresh();
    if (mounted) setState(() {});
  }

  /// The songs heard most this month, then this year.
  static List _topSongs() {
    final monthKey = listeningStatsMonthKey(DateTime.now());
    final month = listeningStatsService.monthTopSongs(monthKey, limit: 30);
    if (month.length >= 8) return month;
    return [...month, ...listeningStatsService.yearTopSongs()];
  }

  Future<void> _refresh() async {
    await _feed.refresh(force: true);
    if (mounted && !_feed.unreachable && !offlineMode.value) {
      showToast(context, NavigationStrings.of(context).refreshed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    const barHeight = 48.0;
    final offline = offlineMode.value;
    final feed = _feed.feed;
    final waiting = _feed.loading && (feed == null || feed.isEmpty);

    return Scaffold(
      body: Stack(
        children: [
          NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) {
              if (n.depth == 0) _scrolled.value = n.metrics.pixels > 8;
              return false;
            },
            child: RefreshIndicator(
              onRefresh: _refresh,
              edgeOffset: topInset + barHeight,
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: topInset + 12)),
                  SliverToBoxAdapter(
                    // Breeze 2.3: greetings that change with the day.
                    child: _GreetingTitle(
                      fallback: (now) => greetingFor(now, strings),
                    ),
                  ),
                  SliverToBoxAdapter(child: _announcement(context)),
                  if (offline)
                    SliverToBoxAdapter(
                      child: OndeaNotice(
                        key: const ValueKey('ondea-home-offline'),
                        icon: Icons.cloud_off_rounded,
                        title: strings.offlineTitle,
                        message: strings.offlineBody,
                      ),
                    )
                  else if (_feed.unreachable && feed != null && !feed.isEmpty)
                    SliverToBoxAdapter(
                      child: OndeaNotice(
                        key: const ValueKey('ondea-home-cached'),
                        icon: Icons.wifi_off_rounded,
                        message: strings.cachedNotice,
                        action: strings.retry,
                        onAction: () => _feed.refresh(force: true),
                      ),
                    ),
                  // Breeze 2.3: without a network, « Radio hors ligne »
                  // (hidden by itself when online).
                  const SliverToBoxAdapter(
                    child: OndeaOfflineRadioCard(onlyOffline: true),
                  ),
                  // Ondéa: the sections in the order the user chose
                  // (Personnaliser l'accueil).
                  for (final section in _sections(offline))
                    SliverToBoxAdapter(
                      key: ValueKey('ondea-home-${section.name}'),
                      child: _section(context, section, feed, waiting),
                    ),
                  if (offline && !_layout.visible.contains(HomeSection.resume))
                    SliverToBoxAdapter(child: _downloaded(context)),
                  SliverToBoxAdapter(child: _welcome(context, feed)),
                  const SliverToBoxAdapter(child: _CustomizeButton()),
                  const SliverToBoxAdapter(child: SizedBox(height: 32)),
                  const OndeaBottomInset(),
                ],
              ),
            ),
          ),
          _TopBar(scrolled: _scrolled, height: topInset + barHeight),
        ],
      ),
    );
  }

  double _squareWidth(BuildContext context) =>
      ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);

  double _shelfHeight(BuildContext context, double width) =>
      width + 48 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);

  HomeLayout get _layout => OndeaHomeLayout.layout.value;

  /// The visible sections; offline, those that need the network step aside.
  List<HomeSection> _sections(bool offline) => [
    for (final section in _layout.visible)
      if (!offline ||
          !const {
            HomeSection.moods,
            HomeSection.discoveries,
            HomeSection.releases,
            HomeSection.sorties,
            HomeSection.because,
            HomeSection.radios,
          }.contains(section))
        section,
  ];

  Widget _section(
    BuildContext context,
    HomeSection section,
    HomeFeed? feed,
    bool waiting,
  ) => switch (section) {
    HomeSection.moods => const Padding(
      padding: EdgeInsets.only(top: 16),
      child: MoodChipsRow(),
    ),
    // "Ton année en musique" (December-January).
    // Breeze 2.3: and « Votre mois de … » in the first days of a month.
    HomeSection.recap => const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [OndeaMonthRecapBanner(), OndeaRecapBanner()],
    ),
    HomeSection.resume => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_resume(context), if (offlineMode.value) _downloaded(context)],
    ),
    HomeSection.mixes => _mixes(context, feed, waiting),
    HomeSection.discoveries => OndeaDiscoveriesShelf(
      discoveries: feed?.discoveries,
      waiting: waiting,
    ),
    HomeSection.releases => _releases(context, feed, waiting),
    // Breeze 2.3: releases of the followed artists (hidden when none).
    HomeSection.sorties => const BreezeSortiesShelf(),
    HomeSection.because => _because(context, feed, waiting),
    HomeSection.recent => _recentlyPlayed(context, offlineMode.value),
    HomeSection.replay => _replay(context),
    HomeSection.radios => const Padding(
      padding: EdgeInsets.only(top: 8),
      child: OndeaRadioShelf(),
    ),
    // Breeze 2.1: hidden by itself without subscriptions.
    HomeSection.podcasts => const PodcastHomeShelf(),
  };

  Widget _announcement(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: announcementURL,
      builder: (_, url, _) {
        if (url == null) return const SizedBox.shrink();
        final sponsorship = isSponsorshipAnnouncementUrl(url);
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: ongakuPageMargin(context) - 8,
          ),
          child: AnnouncementBox(
            message: sponsorship
                ? context.l10n!.sponsorProject
                : context.l10n!.newAnnouncement,
            url: url,
            icon: sponsorship
                ? FluentIcons.star_24_filled
                : FluentIcons.megaphone_24_filled,
            onDismiss: () async => announcementURL.value = null,
          ),
        );
      },
    );
  }

  /// "Reprendre": six albums and playlists heard most or last.
  Widget _resume(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        userLikedSongsList,
        userRecentlyPlayed,
        userCustomPlaylists,
        userLikedPlaylists,
        localSongs,
      ]),
      builder: (context, _) {
        // Ondéa: in the order that fits the moment of the day.
        final shortcuts = ondeaRankResume(
          buildResumeShortcuts(
            liked: userLikedSongsList.value,
            recent: userRecentlyPlayed.value,
            topSongs: listeningStatsService.monthTopSongs(
              listeningStatsMonthKey(DateTime.now()),
              limit: 12,
            ),
            customPlaylists: userCustomPlaylists.value,
            likedPlaylists: userLikedPlaylists.value,
            localCount: localSongs.value.length,
          ),
        );
        if (shortcuts.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OngakuSectionTitle(title: NavigationStrings.of(context).resume),
            ResumeGrid(shortcuts: shortcuts),
          ],
        );
      },
    );
  }

  /// "Mixes pour toi": the shuffle mix, then the daily mixes.
  Widget _mixes(BuildContext context, HomeFeed? feed, bool waiting) {
    final strings = NavigationStrings.of(context);
    final offline = offlineMode.value;
    final mixes = offline
        ? const <HomeMix>[]
        : ondeaVisibleMixes(feed?.mixes ?? const []);
    final width = _squareWidth(context);
    final loadingCount = waiting && mixes.isEmpty && !offline ? 3 : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: strings.mixesForYou,
          action: offline ? null : Icons.refresh_rounded,
          actionTooltip: strings.refresh,
          onAction: _refresh,
        ),
        OngakuShelf(
          height: _shelfHeight(context, width),
          itemWidth: width,
          // Breeze 2.3: « Mix du jour » first.
          itemCount: 2 + mixes.length + loadingCount,
          itemBuilder: (context, index) {
            if (index-- == 0) return const BreezeDailyMixTile();
            if (index == 0) {
              return OngakuSquareTile(
                key: const ValueKey('ondea-shuffle-mix'),
                artwork: const ShuffleMixCover(),
                title: strings.shuffleMix,
                subtitle: strings.shuffleMixSubtitle,
                onTap: () => ondeaPlayShuffleMix(context),
              );
            }
            if (index > mixes.length) {
              return OndeaShimmer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OndeaSkeletonBox(width: width, height: width),
                    const SizedBox(height: 9),
                    OndeaSkeletonBox(width: width * 0.7, height: 12, radius: 4),
                  ],
                ),
              );
            }
            final mix = mixes[index - 1];
            final title = strings.dailyMix(mix.number);
            final subtitle = mix.artists.isEmpty
                ? strings.songCount(mix.songs.length)
                : strings.mixArtists(mix.artists.join(', '));
            return OngakuSquareTile(
              artwork: MixCover(mix: mix),
              title: title,
              subtitle: subtitle,
              onTap: () => context.push(
                '/home/mix/${mix.id}',
                extra: {
                  'title': title,
                  'subtitle': subtitle,
                  'number': mix.number,
                  'songs': mix.songs,
                },
              ),
            );
          },
        ),
      ],
    );
  }

  /// "Nouveautés de tes artistes".
  Widget _releases(BuildContext context, HomeFeed? feed, bool waiting) {
    final releases = feed?.releases ?? const [];
    final width = _squareWidth(context);
    if (releases.isEmpty) {
      return waiting && userRecentlyPlayed.value.isNotEmpty
          ? OndeaSkeletonShelf(itemWidth: width, count: 4)
          : const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OngakuSectionTitle(title: NavigationStrings.of(context).newFromArtists),
        OngakuShelf(
          height: _shelfHeight(context, width),
          itemWidth: width,
          itemCount: releases.length,
          itemBuilder: (context, index) {
            final release = releases[index];
            final subtitle = [
              release['artist']?.toString(),
              release['year']?.toString(),
            ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
            return OngakuSquareTile(
              artwork: OngakuCoverImage(release['image']?.toString()),
              title: release['title']?.toString() ?? '',
              subtitle: subtitle,
              onTap: () => context.push(
                NavigationManager.albumPath(
                  context,
                  release['ytid']?.toString() ?? '',
                ),
                extra: release,
              ),
            );
          },
        ),
      ],
    );
  }

  /// "Parce que tu as écouté X".
  Widget _because(BuildContext context, HomeFeed? feed, bool waiting) {
    final because = feed?.because;
    final width = _squareWidth(context);
    if (because == null) {
      return waiting && userRecentlyPlayed.value.isNotEmpty
          ? OndeaSkeletonShelf(itemWidth: width, count: 4)
          : const SizedBox.shrink();
    }
    final strings = NavigationStrings.of(context);
    final title = strings.becauseYouListened(
      because.seed['title']?.toString() ?? '',
    );
    final songs = OndeaReco.visible(because.songs);
    return _songShelf(
      context,
      title: title,
      songs: songs,
      onTitleTap: () => context.push(
        '/home/mix/because',
        extra: {
          'title': title,
          'subtitle': because.seed['artist']?.toString(),
          'songs': songs,
          'number': 2,
        },
      ),
    );
  }

  /// Offline: the downloaded songs.
  Widget _downloaded(BuildContext context) {
    return ValueListenableBuilder<List>(
      valueListenable: ondeaOfflineSongsView,
      builder: (context, songs, _) {
        if (songs.isEmpty) return const SizedBox.shrink();
        return _songShelf(
          context,
          title: NavigationStrings.of(context).downloaded,
          songs: songs.whereType<Map>().take(30).toList(),
          onTitleTap: () => context.push('/home/offline'),
        );
      },
    );
  }

  /// "Écouté récemment": the favourite songs first, then the last played
  /// (offline, only those that play without a connection).
  Widget _recentlyPlayed(BuildContext context, bool offline) {
    final strings = NavigationStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([userRecentlyPlayed, userLikedSongsList]),
      builder: (context, _) {
        final songs = [
          for (final song in userRecentlyPlayed.value.whereType<Map>())
            if (!offline || _playsOffline(song)) song,
        ].take(20).toList();
        final hasLiked = userLikedSongsList.value.isNotEmpty;
        if (songs.isEmpty) return const SizedBox.shrink();
        final width = _squareWidth(context);
        final offset = hasLiked ? 1 : 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OngakuSectionTitle(
              title: strings.recentlyPlayed,
              onTap: () => context.push('/home/recents'),
            ),
            OngakuShelf(
              height: _shelfHeight(context, width),
              itemWidth: width,
              itemCount: songs.length + offset,
              itemBuilder: (context, index) {
                if (hasLiked && index == 0) {
                  return OngakuSquareTile(
                    artwork: ColoredBox(
                      color: colorScheme.onSurface.withValues(alpha: 0.07),
                      child: Center(
                        child: Icon(
                          Icons.star_rounded,
                          size: width * 0.55,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                    title: strings.likedSongs,
                    onTap: () => context.push('/home/liked'),
                  );
                }
                final song = songs[index - offset];
                return _songTile(
                  context,
                  song,
                  onTap: () => audioHandler.playPlaylistSong(
                    playlist: {'title': strings.recentlyPlayed, 'list': songs},
                    songIndex: index - offset,
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  static bool _playsOffline(Map song) {
    final id = song['ytid']?.toString() ?? '';
    return id.startsWith('local_') || isSongAlreadyOffline(id);
  }

  Widget _songShelf(
    BuildContext context, {
    required String title,
    required List<Map> songs,
    VoidCallback? onTitleTap,
  }) {
    final width = _squareWidth(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OngakuSectionTitle(title: title, onTap: onTitleTap, shrinkToFit: true),
        OngakuShelf(
          height: _shelfHeight(context, width),
          itemWidth: width,
          itemCount: songs.length,
          itemBuilder: (context, index) => _songTile(
            context,
            songs[index],
            onTap: () => audioHandler.playPlaylistSong(
              playlist: {'title': title, 'list': songs},
              songIndex: index,
            ),
          ),
        ),
      ],
    );
  }

  Widget _songTile(BuildContext context, Map song, {VoidCallback? onTap}) {
    return OngakuSquareTile(
      artwork: LayoutBuilder(
        builder: (context, c) => SongArtworkWidget(
          metadata: mapToMediaItem(song),
          size: c.maxWidth,
          borderRadius: 0,
        ),
      ),
      title: song['title']?.toString() ?? '',
      subtitle: song['artist']?.toString(),
      onTap: onTap,
    );
  }

  /// First start: nothing heard yet.
  Widget _welcome(BuildContext context, HomeFeed? feed) {
    final empty =
        userRecentlyPlayed.value.isEmpty &&
        userLikedSongsList.value.isEmpty &&
        userCustomPlaylists.value.isEmpty &&
        (feed == null || feed.isEmpty);
    if (!empty) return const SizedBox.shrink();
    final strings = NavigationStrings.of(context);
    return OndeaNotice(
      icon: Icons.waving_hand_rounded,
      title: strings.welcomeTitle,
      message: strings.welcomeBody,
      action: offlineMode.value ? null : strings.explore,
      onAction: () => context.go(ondeaExplorePath),
    );
  }

  /// "Replay : votre classement musical": this month and the history.
  Widget _replay(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: wrappedEnabled,
      builder: (context, enabled, _) {
        if (!enabled) return const SizedBox.shrink();
        final strings = OngakuStrings.of(context);
        final monthKey = listeningStatsMonthKey(DateTime.now());
        final stats = listeningStatsService.monthStats(monthKey);
        final top = listeningStatsService.monthTopSongs(monthKey);
        final minutes = monthDisplayMinutes(stats);
        final hasMonth = minutes > 0 || top.isNotEmpty;
        final hasHistory = userRecentlyPlayed.value.isNotEmpty;
        if (!hasMonth && !hasHistory) return const SizedBox.shrink();

        final width = ongakuShelfItemWidth(context, phone: 1.5, wide: 3.15);
        // Short screens (landscape phones) may leave less than 240 under
        // the cap: the cap wins (clamp throws when min > max).
        final maxHeight = MediaQuery.sizeOf(context).height * 0.58;
        final height = (width * 1.33)
            .clamp(math.min(240.0, maxHeight), maxHeight)
            .toDouble();
        final month = formatMonthPeriodLabel(
          Localizations.localeOf(context),
          monthKey,
        );
        String artistsOf(Iterable songs) => songs
            .whereType<Map>()
            .map((s) => s['artist']?.toString() ?? '')
            .where((a) => a.isNotEmpty)
            .toSet()
            .take(3)
            .join(', ');
        final cards = [
          if (hasMonth)
            OngakuReplayCard(
              title: strings.replayMonth(month),
              caption: strings.minShort(minutes),
              subtitle: artistsOf(top),
              colors: const [
                Color(0xFFF7B733),
                Color(0xFF6EE7C7),
                Color(0xFFB45AA0),
                Color(0xFFE94E77),
              ],
              onTap: () => context.push('/home/you'),
            ),
          if (hasHistory)
            OngakuReplayCard(
              title: strings.replayHistory,
              caption: context.l10n!.recentlyPlayed,
              subtitle: artistsOf(userRecentlyPlayed.value),
              colors: const [
                Color(0xFF5B4FD6),
                Color(0xFF3FA7D6),
                Color(0xFFE8456B),
                Color(0xFFE8456B),
              ],
              onTap: () => context.push('/home/recents'),
            ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OngakuSectionTitle(title: strings.replayTitle),
            OngakuShelf(
              height: height,
              itemWidth: width,
              itemCount: cards.length,
              itemBuilder: (context, index) => cards[index],
            ),
          ],
        );
      },
    );
  }
}

/// The large greeting, laid out like the other tabs' large titles, with
/// the listening statistics and settings buttons on its right. A long
/// greeting ("Bon après-midi") shrinks a little instead of being cut.
/// "Personnaliser l'accueil", at the end of the page.
class _CustomizeButton extends StatelessWidget {
  const _CustomizeButton();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Center(
        child: TextButton.icon(
          key: const ValueKey('ondea-home-customize'),
          onPressed: () => context.push(ondeaHomeLayoutPath),
          style: TextButton.styleFrom(
            foregroundColor: colorScheme.onSurface,
            backgroundColor: colorScheme.onSurface.withValues(alpha: 0.07),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
          icon: const Icon(Icons.tune_rounded, size: 18),
          label: Text(
            HomeLayoutStrings.of(context).customize,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _GreetingTitle extends StatelessWidget {
  const _GreetingTitle({required this.fallback});

  final String Function(DateTime now) fallback;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 28, margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: BreezeGreetingText(
                    fallback: fallback,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: colorScheme.onSurface,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.1,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
              // Breeze 2.5: « Invité » while guest mode is on.
              const BreezeGuestChip(margin: EdgeInsets.only(left: 8)),
              const SizedBox(width: 8),
              const OngakuYouButton(),
              const SizedBox(width: 8),
              const OndeaSettingsButton(),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Divider(
              height: 1,
              thickness: 0.5,
              color: colorScheme.onSurface.withValues(alpha: 0.18),
            ),
          ),
        ],
      ),
    );
  }
}

/// The home page's top bar. It stays put; once the page scrolls, the page
/// fades out under it and a small settings button takes the place of the
/// large title's.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.scrolled, required this.height});

  final ValueNotifier<bool> scrolled;
  final double height;

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    final margin = ongakuPageMargin(context);
    return SizedBox(
      height: height + 18,
      child: ValueListenableBuilder<bool>(
        valueListenable: scrolled,
        builder: (context, isScrolled, _) => Stack(
          children: [
            // Solid behind the bar, then a short fade to the content.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  duration: OngakuMotion.medium,
                  opacity: isScrolled ? 1 : 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          background,
                          background,
                          background.withValues(alpha: 0),
                        ],
                        stops: [0, height / (height + 18), 1],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              height: height,
              padding: EdgeInsets.only(
                top: MediaQuery.paddingOf(context).top,
                left: margin,
                right: margin,
              ),
              child: Row(
                children: [
                  // Ondéa: no logo nor name inside the app (Orikami): the
                  // bar only holds the settings button once scrolled.
                  const Spacer(),
                  IgnorePointer(
                    ignoring: !isScrolled,
                    child: AnimatedOpacity(
                      duration: OngakuMotion.quick,
                      opacity: isScrolled ? 1 : 0,
                      child: const ExcludeSemantics(
                        child: OndeaSettingsButton(size: 34),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
