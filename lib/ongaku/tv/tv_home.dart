/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/decouverte/daily_mix_page.dart'
    show DailyMixCover, breezeDailyMixPath;
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/home/artist_news.dart' show openArtistNews;
import 'package:musify/ongaku/home/big_screen_home.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/home/home_layout_page.dart'
    show ondeaHomeLayoutPath;
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/home/home_widgets.dart'
    show MixCover, ShuffleMixCover;
import 'package:musify/ongaku/l10n/auto_strings.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/podcast_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_widgets.dart';
import 'package:musify/ongaku/radio/radio_library.dart' show favoriteStations;
import 'package:musify/ongaku/reco/reco_home.dart';
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart'
    show openOngakuNowPlaying;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_player.dart' show BreezeTvTransport;
import 'package:musify/ongaku/tv/tv_radio.dart' show breezeTvStationShelf;
import 'package:musify/ongaku/tv/tv_tiles.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Breeze 3.0 (tv10): Accueil on a TV. A hero (what plays, else the first
/// mix) with two large buttons, then shelves of large cards. The same feed
/// as the phone's Home (HomeFeedController).
///
/// Breeze 3.3: the shelves, their order and their titles are the car's
/// (big_screen_home.dart), in the order of « Personnaliser l'accueil »,
/// which the button at the bottom opens; offline, the downloads too.
class BreezeTvHomePage extends StatefulWidget {
  const BreezeTvHomePage({super.key, this.source});

  final HomeFeedSource? source;

  @override
  State<BreezeTvHomePage> createState() => _BreezeTvHomePageState();
}

class _BreezeTvHomePageState extends State<BreezeTvHomePage> {
  late final HomeFeedController _feed = bigScreenFeed(source: widget.source);
  final _podcasts = PodcastLibrary.instance;

  @override
  void initState() {
    super.initState();
    _feed.addListener(_changed);
    offlineMode.addListener(_changed);
    OndeaReco.changes.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _feed.refresh();
      unawaited(_loadPodcasts());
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

  /// As the phone's shelf does (PodcastHomeShelf).
  Future<void> _loadPodcasts() async {
    await _podcasts.open();
    if (!mounted || offlineMode.value || !_podcasts.hasSubscriptions) return;
    await _podcasts.refreshSubscriptions();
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
          OndeaHomeLayout.layout,
          userRecentlyPlayed,
          userLikedSongsList,
          userCustomPlaylists,
          userLikedPlaylists,
          userLikedRadioStations,
          ondeaOfflineSongsView,
          BreezeDailyMix.changes,
          BreezeSorties.state,
          _podcasts,
          _podcasts.progressChanges,
        ]),
        builder: (context, _) {
          final resume = bigScreenResume();
          final sections = bigScreenHome(
            OndeaHomeLayout.layout.value,
            offline: offline,
          );
          return BreezeTvPage(
            children: [
              _BreezeTvHomeHero(mixes: mixes),
              // A key each: a row moved in « Personnaliser l'accueil » stays
              // itself.
              for (final section in sections)
                KeyedSubtree(
                  key: ValueKey(section),
                  child: _section(context, section, feed, mixes, resume),
                ),
              _playlistsRow(context, bigScreenPlaylists(resume)),
              if (offline) _downloadedRow(context),
              _customizeButton(context),
              BreezeTvHint(TvStrings.of(context).remoteHint),
            ],
          );
        },
      ),
    );
  }

  String _title(BuildContext context, HomeSection section) =>
      bigScreenTitle(section, Localizations.localeOf(context).languageCode);

  Widget _section(
    BuildContext context,
    HomeSection section,
    HomeFeed? feed,
    List<HomeMix> mixes,
    List<ResumeShortcut> resume,
  ) {
    final title = _title(context, section);
    return switch (section) {
      HomeSection.mixes => _mixesRow(context, title, mixes),
      HomeSection.resume => _resumeRow(context, title, resume),
      HomeSection.moods => breezeTvMoodShelf(
        context,
        key: const ValueKey('breeze-tv-home-moods'),
        title: title,
        root: '/home',
      ),
      HomeSection.discoveries => breezeTvSongShelf(
        context,
        key: const ValueKey('breeze-tv-home-discoveries'),
        title: title,
        songs: _visible(feed?.discoveries?.songs),
      ),
      HomeSection.releases => _releasesRow(context, title, feed),
      HomeSection.because => breezeTvSongShelf(
        context,
        key: const ValueKey('breeze-tv-home-because'),
        title: NavigationStrings.of(context)
            .becauseYouListened(feed?.because?.seed['title']?.toString() ?? ''),
        songs: _visible(feed?.because?.songs),
      ),
      HomeSection.recent => _recentRow(context, title),
      HomeSection.radios => breezeTvStationShelf(
        context,
        key: const ValueKey('breeze-tv-home-radios'),
        title: title,
        stations: favoriteStations(),
      ),
      HomeSection.podcasts => _podcastsRow(context, title),
      // Pages of the phone (bigScreenSections leaves them out).
      HomeSection.recap || HomeSection.replay => const SizedBox.shrink(),
    };
  }

  static List<Map> _visible(List? songs) =>
      OndeaReco.visible([...?songs?.whereType<Map>()]);

  Widget _mixesRow(BuildContext context, String rowTitle, List<HomeMix> mixes) {
    final strings = NavigationStrings.of(context);
    final tv = TvStrings.of(context);
    final daily = DecouverteStrings.of(context);
    final kept = BreezeDailyMix.kept();
    final now = BreezeDailyMix.clock();
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-mixes'),
      title: rowTitle,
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

  Widget _resumeRow(
    BuildContext context,
    String rowTitle,
    List<ResumeShortcut> shortcuts,
  ) {
    final strings = NavigationStrings.of(context);
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-resume'),
      title: rowTitle,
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
              _openPlaylist(context, shortcut.id);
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

  /// « Vos playlists »: those Reprendre does not show.
  Widget _playlistsRow(BuildContext context, List<Map> playlists) {
    final auto = AutoStrings.forLanguage(
      Localizations.localeOf(context).languageCode,
    );
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-playlists'),
      title: auto.yourPlaylists,
      itemCount: playlists.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final playlist = playlists[index];
        final title = playlist['title']?.toString() ?? '';
        final artwork = OngakuCoverImage(playlist['image']?.toString());
        void open() => _openPlaylist(context, bigScreenPlaylistId(playlist));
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
              songs: (playlist['list'] as List?)?.whereType<Map>().toList(),
            ),
          ),
        );
      },
    );
  }

  static void _openPlaylist(BuildContext context, String id) =>
      context.push('/home/playlist/${Uri.encodeComponent(id)}');

  Widget _podcastsRow(BuildContext context, String title) {
    final strings = PodcastStrings.of(context);
    final items = _podcasts.newEpisodes(limit: 16);
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-podcasts'),
      title: title,
      itemCount: items.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final (:show, :episode) = items[index];
        final published = episode.published;
        return BreezeTvCard(
          artwork: PodcastArtwork(
            url: episode.image ?? show.artwork,
            radius: 0,
          ),
          title: episode.title,
          subtitle: [
            show.title,
            if (published != null) strings.date(published),
          ].join(' · '),
          onTap: () => PodcastActions.current.play(episode, show),
        );
      },
    );
  }

  Widget _customizeButton(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      TvMetrics.pageStart,
      12,
      TvMetrics.pageEnd,
      4,
    ),
    child: BreezeTvRow.custom(
      key: const ValueKey('breeze-tv-home-customize-row'),
      itemCount: 1,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: BreezeTvRowItem(
          index: 0,
          child: BreezeTvButton(
            key: const ValueKey('breeze-tv-home-customize'),
            icon: Icons.tune_rounded,
            label: HomeLayoutStrings.of(context).customize,
            onTap: () => context.push(ondeaHomeLayoutPath),
          ),
        ),
      ),
    ),
  );

  Widget _releasesRow(BuildContext context, String rowTitle, HomeFeed? feed) {
    final releases = bigScreenReleases(feed);
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-home-releases'),
      title: rowTitle,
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

  Widget _recentRow(BuildContext context, String title) {
    final offline = offlineMode.value;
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
      title: title,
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
