/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:audio_service/audio_service.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/decouverte/daily_mix_page.dart'
    show DailyMixCover, breezeDailyMixPath;
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart' show ondeaMoods;
import 'package:musify/ongaku/home/artist_news.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/home/home_widgets.dart'
    show MixCover, ShuffleMixCover;
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/reco_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/ongaku/reco/reco_home.dart';
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart'
    show openOngakuNowPlaying;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_player.dart' show BreezeTvTransport;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/listening_stats_utils.dart';

/// Breeze 3.0 (tv10): Accueil on a TV. A hero (what plays, else the first
/// mix) with two large buttons, then shelves of large cards: Mixes pour
/// vous, Ambiances, Reprendre, the new releases, « Parce que vous avez
/// écouté », the discoveries, Écouté récemment (and the downloads
/// offline). The same feed as the phone's Home (HomeFeedController).
class BreezeTvHomePage extends StatefulWidget {
  const BreezeTvHomePage({super.key, this.source});

  final HomeFeedSource? source;

  @override
  State<BreezeTvHomePage> createState() => _BreezeTvHomePageState();
}

class _BreezeTvHomePageState extends State<BreezeTvHomePage> {
  late final HomeFeedController _feed = HomeFeedController(
    topSongs: _topSongs,
    recent: () => userRecentlyPlayed.value,
    isOffline: () => offlineMode.value,
    source: widget.source,
    reco: ondeaHomeReco,
  );

  @override
  void initState() {
    super.initState();
    _feed.addListener(_changed);
    offlineMode.addListener(_changed);
    OndeaReco.changes.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _feed.refresh();
    });
  }

  @override
  void dispose() {
    _feed
      ..removeListener(_changed)
      ..dispose();
    offlineMode.removeListener(_changed);
    OndeaReco.changes.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  static List _topSongs() {
    final monthKey = listeningStatsMonthKey(DateTime.now());
    final month = listeningStatsService.monthTopSongs(monthKey, limit: 30);
    if (month.length >= 8) return month;
    return [...month, ...listeningStatsService.yearTopSongs()];
  }

  @override
  Widget build(BuildContext context) {
    final offline = offlineMode.value;
    final feed = _feed.feed;
    final mixes = offline
        ? const <HomeMix>[]
        : ondeaVisibleMixes(feed?.mixes ?? const []);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          userRecentlyPlayed,
          userLikedSongsList,
          userCustomPlaylists,
          userLikedPlaylists,
          ondeaOfflineSongsView,
          BreezeDailyMix.changes,
          BreezeSorties.state,
        ]),
        builder: (context, _) => BreezeTvPage(
          children: [
            _BreezeTvHomeHero(mixes: mixes),
            _mixesRow(context, mixes),
            if (!offline) _moodsRow(context),
            _resumeRow(context),
            if (!offline) _releasesRow(context, feed),
            if (!offline) ..._becauseRow(context, feed),
            if (!offline) ..._discoveriesRow(context, feed),
            _recentRow(context, offline),
            if (offline) _downloadedRow(context),
            BreezeTvHint(TvStrings.of(context).remoteHint),
          ],
        ),
      ),
    );
  }

  Widget _mixesRow(BuildContext context, List<HomeMix> mixes) {
    final strings = NavigationStrings.of(context);
    final tv = TvStrings.of(context);
    final daily = DecouverteStrings.of(context);
    final kept = BreezeDailyMix.kept();
    final now = BreezeDailyMix.clock();
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-mixes'),
      title: strings.mixesForYou,
      itemCount: 2 + mixes.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        if (index == 0) {
          return BreezeTvCard(
            key: const ValueKey('breeze-tv-daily-mix'),
            artwork: DailyMixCover(day: now, songs: kept?.songs ?? const []),
            title: daily.dailyMix,
            subtitle: daily.shortDate(now),
            onTap: () => context.push(breezeDailyMixPath),
            onMenu: () => showBreezeTvActions(
              context,
              title: daily.dailyMix,
              actions: breezeTvCollectionActions(
                context,
                open: () => context.push(breezeDailyMixPath),
                songs: kept?.songs,
              ),
            ),
          );
        }
        if (index == 1) {
          return BreezeTvCard(
            key: const ValueKey('breeze-tv-shuffle-mix'),
            artwork: const ShuffleMixCover(),
            title: strings.shuffleMix,
            subtitle: strings.shuffleMixSubtitle,
            onTap: () => ondeaPlayShuffleMix(context),
          );
        }
        final mix = mixes[index - 2];
        final title = strings.dailyMix(mix.number);
        final subtitle = mix.artists.isEmpty
            ? strings.songCount(mix.songs.length)
            : strings.mixArtists(mix.artists.join(', '));
        void open() => _openMix(context, mix, title, subtitle);
        return BreezeTvCard(
          artwork: MixCover(mix: mix),
          title: title,
          subtitle: subtitle,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: title,
            subtitle: subtitle.isEmpty ? tv.mix : subtitle,
            artwork: MixCover(mix: mix),
            actions: breezeTvCollectionActions(
              context,
              open: open,
              songs: mix.songs,
            ),
          ),
        );
      },
    );
  }

  Widget _moodsRow(BuildContext context) {
    final strings = NavigationStrings.of(context);
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-moods'),
      title: TvStrings.of(context).moods,
      itemCount: ondeaMoods.length,
      itemWidth: TvMetrics.wideCard,
      height: BreezeTvCard.shelfHeight(
        context,
        width: TvMetrics.wideCard,
        aspectRatio: 2,
      ),
      itemBuilder: (context, index) {
        final mood = ondeaMoods[index];
        final label = strings.mood(mood.key);
        return BreezeTvCard(
          width: TvMetrics.wideCard,
          aspectRatio: 2,
          artwork: BreezeTvTileArt(
            colors: mood.colors,
            icon: mood.icon,
            label: label,
          ),
          title: label,
          onTap: () => context.push('/home/mood/${mood.key}'),
        );
      },
    );
  }

  Widget _resumeRow(BuildContext context) {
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
        localCount: 0,
      ),
    );
    final strings = NavigationStrings.of(context);
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-resume'),
      title: strings.resume,
      itemCount: shortcuts.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final shortcut = shortcuts[index];
        final colorScheme = Theme.of(context).colorScheme;
        final title = switch (shortcut.kind) {
          ResumeKind.liked => strings.likedSongs,
          ResumeKind.localFiles => strings.localFiles,
          _ => shortcut.title,
        };
        final songs = switch (shortcut.kind) {
          ResumeKind.liked =>
            userLikedSongsList.value.whereType<Map>().toList(),
          _ => (shortcut.data?['list'] as List?)?.whereType<Map>().toList(),
        };
        void open() {
          switch (shortcut.kind) {
            case ResumeKind.liked:
              context.push('/home/liked');
            case ResumeKind.playlist:
              context.push(
                '/home/playlist/${Uri.encodeComponent(shortcut.id)}',
              );
            case ResumeKind.song:
              final song = shortcut.data;
              if (song != null) breezeTvPlaySong(song);
            case ResumeKind.localFiles:
              context.push('/library/localFiles');
          }
        }

        final artwork = shortcut.kind == ResumeKind.liked
            ? BreezeTvTileArt(
                colors: [
                  colorScheme.primary,
                  HSLColor.fromColor(colorScheme.primary)
                      .withLightness(0.3)
                      .toColor(),
                ],
                icon: Icons.star_rounded,
                label: title,
              )
            : OngakuCoverImage(shortcut.data?['image']?.toString());
        return BreezeTvCard(
          artwork: artwork,
          title: title,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: title,
            artwork: artwork,
            actions: breezeTvCollectionActions(
              context,
              open: open,
              songs: songs,
            ),
          ),
        );
      },
    );
  }

  // Breeze 3.1: the followed artists' releases join those of the artists
  // heard most, as on the phone's Home.
  Widget _releasesRow(BuildContext context, HomeFeed? feed) {
    final releases = mergeArtistNews(
      BreezeSorties.state.value.releases,
      feed?.releases ?? const [],
      now: DateTime.now(),
    );
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-releases'),
      title: NavigationStrings.of(context).newFromArtists,
      itemCount: releases.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final release = releases[index];
        final subtitle = release.subtitle;
        void open() => openArtistNews(context, release);
        return BreezeTvCard(
          artwork: OngakuCoverImage(release.image),
          title: release.title,
          subtitle: subtitle,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: release.title,
            subtitle: subtitle,
            artwork: OngakuCoverImage(release.image),
            actions: breezeTvCollectionActions(context, open: open),
          ),
        );
      },
    );
  }

  List<Widget> _becauseRow(BuildContext context, HomeFeed? feed) {
    final because = feed?.because;
    if (because == null) return const [];
    final title = NavigationStrings.of(context)
        .becauseYouListened(because.seed['title']?.toString() ?? '');
    return [
      breezeTvSongShelf(
        context,
        key: const ValueKey('breeze-tv-home-because'),
        title: title,
        songs: OndeaReco.visible(because.songs).whereType<Map>().toList(),
      ),
    ];
  }

  List<Widget> _discoveriesRow(BuildContext context, HomeFeed? feed) {
    final songs = feed?.discoveries?.songs ?? const [];
    if (songs.isEmpty) return const [];
    return [
      breezeTvSongShelf(
        context,
        key: const ValueKey('breeze-tv-home-discoveries'),
        title: RecoStrings.of(context).discoveries,
        songs: OndeaReco.visible(songs).whereType<Map>().toList(),
      ),
    ];
  }

  Widget _recentRow(BuildContext context, bool offline) {
    final songs = [
      for (final song in userRecentlyPlayed.value.whereType<Map>())
        if (!offline ||
            song['isOffline'] == true ||
            (song['ytid']?.toString() ?? '').startsWith('local'))
          song,
    ].take(20).toList();
    return breezeTvSongShelf(
      context,
      key: const ValueKey('breeze-tv-home-recent'),
      title: NavigationStrings.of(context).recentlyPlayed,
      songs: songs,
    );
  }

  Widget _downloadedRow(BuildContext context) => breezeTvSongShelf(
    context,
    key: const ValueKey('breeze-tv-home-downloaded'),
    title: NavigationStrings.of(context).downloaded,
    songs: ondeaOfflineSongsView.value.whereType<Map>().take(30).toList(),
  );
}

void _openMix(
  BuildContext context,
  HomeMix mix,
  String title,
  String subtitle,
) => context.push(
  '/home/mix/${mix.id}',
  extra: {
    'title': title,
    'subtitle': subtitle,
    'number': mix.number,
    'songs': mix.songs,
  },
);

/// A shelf of songs: OK plays the shelf from that song, a long press opens
/// its actions.
Widget breezeTvSongShelf(
  BuildContext context, {
  Key? key,
  required String title,
  required List<Map> songs,
}) {
  return BreezeTvRow.shelf(
    key: key,
    title: title,
    itemCount: songs.length,
    itemWidth: TvMetrics.card,
    height: BreezeTvCard.shelfHeight(context),
    itemBuilder: (context, index) {
      final song = songs[index];
      final name = song['title']?.toString() ?? '';
      final artist = song['artist']?.toString() ?? '';
      return BreezeTvCard(
        artwork: breezeTvSongArt(song),
        title: name,
        subtitle: artist,
        onTap: () => breezeTvPlaySong(song, list: songs, index: index),
        onMenu: () => showBreezeTvActions(
          context,
          title: name,
          subtitle: artist,
          artwork: breezeTvSongArt(song),
          actions: breezeTvSongActions(
            context,
            song,
            list: songs,
            index: index,
          ),
        ),
      );
    },
  );
}

/// The hero of Accueil: the song playing (Lecture/Pause, Ouvrir le
/// lecteur), else the first mix (Lire, Ouvrir), else the shuffle mix.
class _BreezeTvHomeHero extends StatelessWidget {
  const _BreezeTvHomeHero({required this.mixes});

  final List<HomeMix> mixes;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.valueOrNull,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item != null) return _playing(context, item);
        return _mix(context);
      },
    );
  }

  Widget _playing(BuildContext context, MediaItem item) {
    final tv = TvStrings.of(context);
    return BreezeTvHero(
      artwork: OngakuCoverImage(item.artUri?.toString()),
      eyebrow: tv.nowPlaying,
      title: item.title,
      subtitle: [
        item.artist,
        item.album,
      ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
      buttons: [
        StreamBuilder<bool>(
          stream: audioHandler.playbackState.map((s) => s.playing).distinct(),
          initialData: audioHandler.playbackState.valueOrNull?.playing,
          builder: (context, playing) {
            final on = playing.data ?? false;
            return BreezeTvButton(
              key: const ValueKey('breeze-tv-hero-play'),
              autofocus: true,
              icon: on ? Icons.pause_rounded : Icons.play_arrow_rounded,
              label: on ? tv.pause : tv.play,
              onTap: on
                  ? BreezeTvTransport.instance.pause
                  : BreezeTvTransport.instance.play,
            );
          },
        ),
        BreezeTvButton(
          key: const ValueKey('breeze-tv-hero-open'),
          icon: Icons.graphic_eq_rounded,
          label: tv.openPlayer,
          onTap: () => openOngakuNowPlaying(context),
        ),
      ],
    );
  }

  Widget _mix(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final tv = TvStrings.of(context);
    final mix = mixes.firstOrNull;
    if (mix == null) {
      return BreezeTvHero(
        artwork: const ShuffleMixCover(),
        eyebrow: tv.mix,
        title: strings.shuffleMix,
        subtitle: strings.shuffleMixSubtitle,
        buttons: [
          BreezeTvButton(
            key: const ValueKey('breeze-tv-hero-play'),
            autofocus: true,
            icon: Icons.shuffle_rounded,
            label: tv.play,
            onTap: () => ondeaPlayShuffleMix(context),
          ),
          BreezeTvButton(
            key: const ValueKey('breeze-tv-hero-open'),
            icon: Icons.today_rounded,
            label: DecouverteStrings.of(context).dailyMix,
            onTap: () => context.push(breezeDailyMixPath),
          ),
        ],
      );
    }
    final title = strings.dailyMix(mix.number);
    final subtitle = mix.artists.isEmpty
        ? strings.songCount(mix.songs.length)
        : strings.mixArtists(mix.artists.join(', '));
    return BreezeTvHero(
      artwork: MixCover(mix: mix),
      eyebrow: strings.mixesForYou,
      title: title,
      subtitle: subtitle,
      buttons: [
        BreezeTvButton(
          key: const ValueKey('breeze-tv-hero-play'),
          autofocus: true,
          icon: Icons.play_arrow_rounded,
          label: tv.play,
          onTap: () => ondeaPlaySongs(context, mix.songs),
        ),
        BreezeTvButton(
          key: const ValueKey('breeze-tv-hero-open'),
          icon: Icons.open_in_full_rounded,
          label: tv.open,
          onTap: () => _openMix(context, mix, title, subtitle),
        ),
      ],
    );
  }
}
