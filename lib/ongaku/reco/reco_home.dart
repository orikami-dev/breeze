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
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/l10n/reco_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/navigation/ondea_skeleton.dart';
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_actions.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart' show userLikedSongsList;
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/song_artwork.dart';

/// What the recommendations bring to Home: the taste profile for the
/// feed, the order of "Reprendre" and the "Découvertes de la semaine"
/// shelf.

/// The taste profile's part of the Home feed (`HomeFeedController.reco`).
HomeReco? ondeaHomeReco() {
  final personal = recoPersonalize.value;
  return HomeReco(
    profile: OndeaReco.profile(),
    liked: personal ? userLikedSongsList.value : const [],
    discoveryShare: recoDiscoveryShare.value,
    personal: personal,
  );
}

/// "Reprendre" in the order that fits the moment: playlists and songs
/// heard at this time of day (and of the week) move up. Unchanged while
/// personalisation is off or nothing was heard at this moment yet.
List<ResumeShortcut> ondeaRankResume(
  List<ResumeShortcut> shortcuts, {
  DateTime? now,
}) {
  if (!recoPersonalize.value || shortcuts.length < 2) return shortcuts;
  try {
    final at = now ?? OndeaReco.clock();
    final profile = OndeaReco.profile();
    if (profile.isEmpty || !profile.knowsMoment(at)) return shortcuts;
    return rankForMoment(shortcuts, (shortcut) {
      final data = shortcut.data;
      return switch (shortcut.kind) {
        ResumeKind.song when data != null => profile.songMoment(data, at),
        ResumeKind.playlist when data?['list'] is List => songsMoment(
          profile,
          data!['list'] as List,
          at,
        ),
        ResumeKind.liked => songsMoment(profile, userLikedSongsList.value, at),
        ResumeKind.localFiles => songsMoment(profile, localSongs.value, at),
        _ => 1.0,
      };
    });
  } catch (_) {
    return shortcuts;
  }
}

/// Home's mixes without the songs set aside since they were made.
List<HomeMix> ondeaVisibleMixes(List<HomeMix> mixes) => [
  for (final mix in mixes)
    HomeMix(
      id: mix.id,
      number: mix.number,
      artists: mix.artists,
      songs: OndeaReco.visible(mix.songs),
    ),
];

/// Number of the colours `MixCover` gives the discoveries.
const _discoveriesColors = 4;

/// "Découvertes de la semaine": the week's songs in a shelf, the title
/// opens them as a list. A long press on a song offers "Moins comme ça"
/// and "Ne plus recommander cet artiste". Hidden while personalisation is
/// off.
class OndeaDiscoveriesShelf extends StatelessWidget {
  const OndeaDiscoveriesShelf({
    super.key,
    required this.discoveries,
    this.waiting = false,
  });

  final HomeDiscoveries? discoveries;

  /// The feed is loading for the first time.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: OndeaReco.changes,
      builder: (context, _) {
        if (!recoPersonalize.value) return const SizedBox.shrink();
        final width = ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);
        final songs = OndeaReco.visible(
          discoveries?.songs ?? const <Map<String, dynamic>>[],
        );
        if (songs.isEmpty) {
          return waiting && userLikedSongsList.value.isNotEmpty
              ? OndeaSkeletonShelf(itemWidth: width, count: 4)
              : const SizedBox.shrink();
        }
        final strings = RecoStrings.of(context);
        final colorScheme = Theme.of(context).colorScheme;
        final textScale = MediaQuery.textScalerOf(context)
            .scale(1)
            .clamp(1.0, 2.0);
        void open() => context.push(
          '/home/mix/$discoveriesListId',
          extra: {
            'title': strings.discoveries,
            'subtitle': strings.discoveriesSubtitle,
            'number': _discoveriesColors,
            'songs': songs,
          },
        );
        return Column(
          key: const ValueKey('ondea-discoveries'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OngakuSectionTitle(
              title: strings.discoveries,
              onTap: open,
              shrinkToFit: true,
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                ongakuPageMargin(context),
                0,
                ongakuPageMargin(context),
                10,
              ),
              child: Text(
                strings.discoveriesSubtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
            OngakuShelf(
              height: width + 48 * textScale,
              itemWidth: width,
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                return GestureDetector(
                  onLongPress: () => showOndeaTasteActions(context, song),
                  child: OngakuSquareTile(
                    artwork: LayoutBuilder(
                      builder: (context, c) => SongArtworkWidget(
                        metadata: mapToMediaItem(song),
                        size: c.maxWidth,
                        borderRadius: 0,
                      ),
                    ),
                    title: song['title']?.toString() ?? '',
                    subtitle: song['artist']?.toString(),
                    onTap: () => audioHandler.playPlaylistSong(
                      playlist: {'title': strings.discoveries, 'list': songs},
                      songIndex: index,
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}
