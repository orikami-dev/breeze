/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: the parts of the TV pages opened from the TV pages (a
/// playlist, an album, a mix, an artist, a list of collections).
///
/// * [BreezeTvSongsView]: a page of songs: the header (artwork, title, the
///   facts, Lire / Aléatoire / Favori / Télécharger, the remote on Lire),
///   then the songs, one per row, built as they come into view.
/// * [BreezeTvSongRow]: one song, the width of the page: OK plays the list
///   from it, OK held (or the menu key) opens its actions.
/// * [BreezeTvLikeButton], [BreezeTvDownloadButton]: the header's buttons.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/decouverte/daily_mix_page.dart'
    show breezeDownloadSongs;
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_player.dart' show BreezeTvTransport;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/services/common_services.dart'
    show isPlaylistAlreadyLiked;
import 'package:musify/services/playlists_manager.dart'
    show updatePlaylistLikeStatus, userLikedPlaylists;

/// Seconds of a song map (`duration` may be a number or text).
int breezeTvSeconds(Map song) {
  final value = song['duration'];
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// « 3:42 », « 1:02:05 ».
String breezeTvLength(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// « 12 titres · 48 min » of [songs].
String breezeTvSongFacts(BuildContext context, List<Map> songs) {
  final tv = TvStrings.of(context);
  final total = songs.fold<int>(0, (sum, song) => sum + breezeTvSeconds(song));
  final minutes = (total / 60).round();
  return [
    NavigationStrings.of(context).songCount(songs.length),
    if (minutes >= 60)
      tv.hours(minutes ~/ 60, minutes % 60)
    else if (minutes > 0)
      tv.minutes(minutes),
  ].join(' · ');
}

/// The parts of a fact line that are known, joined by « · ».
String breezeTvFacts(Iterable<Object?> parts) => [
  for (final part in parts)
    if (part != null && part.toString().trim().isNotEmpty) part.toString(),
].join(' · ');

/// The art of a page without a cover: the theme's colour and an icon.
Widget breezeTvIconArt(BuildContext context, IconData icon, {String? label}) {
  final primary = Theme.of(context).colorScheme.primary;
  return BreezeTvTileArt(
    colors: [primary, HSLColor.fromColor(primary).withLightness(0.3).toColor()],
    icon: icon,
    label: label,
  );
}

/// A page of songs on a TV: the header, then the songs.
class BreezeTvSongsView extends StatelessWidget {
  const BreezeTvSongsView({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.artwork,
    required this.songs,
    this.subtitle,
    this.loading = false,
    this.failed = false,
    this.onRetry,
    this.like,
    this.download = true,
    this.round = false,
    this.listTitle,
    this.resolve,
  });

  final String eyebrow;
  final String title;
  final Widget artwork;
  final List<Map> songs;

  /// The facts under the title; « 12 titres · 48 min » when null.
  final String? subtitle;

  /// The songs are still on their way: « Lire » waits for them.
  final bool loading;
  final bool failed;
  final VoidCallback? onRetry;

  /// « Favori » or « Suivre » (a [BreezeTvLikeButton]), when it applies.
  final Widget? like;

  /// « Télécharger », where the phone page offers it.
  final bool download;
  final bool round;

  /// Name of the list in the player's queue (the title by default).
  final String? listTitle;

  /// What « Lire », « Aléatoire » and « Télécharger » take, when it is not
  /// [songs]: the songs on their way, an artist's whole catalogue.
  final Future<List<Map>> Function()? resolve;

  Future<List<Map>> _all() async {
    final resolve = this.resolve;
    if (resolve == null) return songs;
    try {
      return await resolve();
    } catch (_) {
      return songs;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    final like = this.like;
    final facts =
        subtitle ?? (loading ? null : breezeTvSongFacts(context, songs));
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: BreezeTvPage(
        band: 150,
        keepStart: true,
        lazyCount: songs.length,
        lazyBuilder: (context, index) => BreezeTvSongRow(
          key: ValueKey('breeze-tv-song-$index'),
          songs: songs,
          index: index,
          listTitle: listTitle ?? title,
        ),
        footer: [if (songs.isNotEmpty) BreezeTvHint(tv.remoteHint)],
        children: [
          BreezeTvHero(
            key: const ValueKey('breeze-tv-list-header'),
            size: 200,
            round: round,
            artwork: artwork,
            eyebrow: eyebrow,
            title: title,
            subtitle: facts,
            buttons: [
              BreezeTvButton(
                key: const ValueKey('breeze-tv-list-play'),
                autofocus: true,
                icon: Icons.play_arrow_rounded,
                label: tv.play,
                onTap: () async =>
                    BreezeTvTransport.instance.playAll(await _all()),
              ),
              BreezeTvButton(
                key: const ValueKey('breeze-tv-list-shuffle'),
                icon: Icons.shuffle_rounded,
                label: tv.shuffle,
                onTap: () async => BreezeTvTransport.instance.playAll(
                  await _all(),
                  shuffle: true,
                ),
              ),
              ?like,
              if (download && (songs.isNotEmpty || resolve != null))
                BreezeTvDownloadButton(songs: _all),
            ],
          ),
          if (songs.isEmpty)
            BreezeTvMessage(
              loading
                  ? tv.loading
                  : failed
                  ? NavigationStrings.of(context).loadFailed
                  : tv.noSongs,
              busy: loading,
              action: failed ? NavigationStrings.of(context).retry : null,
              onAction: onRetry,
            ),
        ],
      ),
    );
  }
}

/// A line of text on a TV page (loading, nothing, failed), with a button
/// when [action] is given.
class BreezeTvMessage extends StatelessWidget {
  const BreezeTvMessage(
    this.text, {
    super.key,
    this.busy = false,
    this.action,
    this.onAction,
  });

  final String text;
  final bool busy;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final action = this.action;
    return Padding(
      padding: const EdgeInsets.fromLTRB(TvMetrics.pageStart, 18, 48, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (busy) ...[
                SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 14),
              ],
              Flexible(
                child: Text(
                  text,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ],
          ),
          if (action != null && onAction != null) ...[
            const SizedBox(height: 16),
            BreezeTvRow.custom(
              itemCount: 1,
              child: BreezeTvRowItem(
                index: 0,
                child: BreezeTvButton(
                  key: const ValueKey('breeze-tv-retry'),
                  icon: Icons.refresh_rounded,
                  label: action,
                  onTap: onAction,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One song of a list, the width of the page: its number (or cover), its
/// title and artist, its length. In focus it fills with the theme's colour
/// and grows a little. OK plays [songs] from it; OK held or the menu key
/// opens its actions.
class BreezeTvSongRow extends StatelessWidget {
  const BreezeTvSongRow({
    super.key,
    required this.songs,
    required this.index,
    this.listTitle,
    this.cover = true,
    this.number,
  });

  final List<Map> songs;
  final int index;
  final String? listTitle;

  /// The song's cover at the start (else its number).
  final bool cover;

  /// A rank written before the cover (an artist's popular songs).
  final int? number;

  @override
  Widget build(BuildContext context) {
    final song = songs[index];
    final title = song['title']?.toString() ?? '';
    final artist = song['artist']?.toString() ?? '';
    final seconds = breezeTvSeconds(song);
    final colorScheme = Theme.of(context).colorScheme;
    final number = this.number;
    return BreezeTvRow.custom(
      itemCount: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(TvMetrics.pageStart, 3, 48, 3),
        child: BreezeTvRowItem(
          index: 0,
          child: BreezeTvPressable(
            semanticLabel: artist.isEmpty ? title : '$title, $artist',
            onTap: () => BreezeTvTransport.instance.playSong(
              song,
              list: songs,
              index: index,
            ),
            onMenu: () => showBreezeTvActions(
              context,
              title: title,
              subtitle: artist,
              artwork: breezeTvSongArt(song),
              actions: breezeTvSongActions(
                context,
                song,
                list: songs,
                index: index,
                listTitle: listTitle,
              ),
            ),
            builder: (context, focused) {
              final ink = focused
                  ? colorScheme.onPrimary
                  : colorScheme.onSurface;
              return AnimatedScale(
                scale: focused ? 1.015 : 1,
                duration: OngakuMotion.quick,
                curve: OngakuMotion.curve,
                child: AnimatedContainer(
                  duration: OngakuMotion.quick,
                  curve: OngakuMotion.curve,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: focused
                        ? colorScheme.primary
                        : colorScheme.onSurface.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: focused
                          ? Colors.white.withValues(alpha: 0.7)
                          : Colors.transparent,
                      width: 2,
                    ),
                    boxShadow: [
                      if (focused)
                        BoxShadow(
                          color: colorScheme.primary.withValues(alpha: 0.4),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                    ],
                  ),
                  child: Row(
                    children: [
                      if (number != null || !cover)
                        SizedBox(
                          width: 40,
                          child: Text(
                            '${number ?? index + 1}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: ink.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                      if (cover) ...[
                        const SizedBox(width: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox.square(
                            dimension: 48,
                            child: breezeTvSongArt(song),
                          ),
                        ),
                      ],
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                            if (artist.isNotEmpty)
                              Text(
                                artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: ink.withValues(alpha: 0.65),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (seconds > 0) ...[
                        const SizedBox(width: 18),
                        Text(
                          breezeTvLength(seconds),
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: ink.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// « Favori » (a playlist, an album) or « Suivre » (an artist): the same
/// favourites as the phone's star ([updatePlaylistLikeStatus]).
class BreezeTvLikeButton extends StatelessWidget {
  const BreezeTvLikeButton({
    super.key,
    required this.id,
    required this.data,
    this.follow = false,
  });

  final String id;

  /// What is stored when it is liked, read at the press.
  final Map? Function() data;

  /// An artist: « Suivre » / « Suivi ».
  final bool follow;

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    return ValueListenableBuilder<List<Map>>(
      valueListenable: userLikedPlaylists,
      builder: (context, _, _) {
        final liked = _liked(id);
        return BreezeTvButton(
          key: const ValueKey('breeze-tv-list-like'),
          icon: follow
              ? (liked ? Icons.how_to_reg_rounded : Icons.person_add_rounded)
              : (liked ? Icons.star_rounded : Icons.star_border_rounded),
          label: follow ? (liked ? tv.following : tv.follow) : tv.like,
          onTap: () => unawaited(
            updatePlaylistLikeStatus(id, !liked, playlistData: data()),
          ),
        );
      },
    );
  }

  static bool _liked(String id) {
    try {
      return isPlaylistAlreadyLiked(id);
    } catch (_) {
      return false;
    }
  }
}

/// « Télécharger »: the songs not yet downloaded join the download queue
/// (as the Mix du jour's button). [songs] is read at the press (an artist
/// reads its whole catalogue then).
class BreezeTvDownloadButton extends StatelessWidget {
  const BreezeTvDownloadButton({super.key, required this.songs});

  final Future<List<Map>> Function() songs;

  @override
  Widget build(BuildContext context) {
    return BreezeTvButton(
      key: const ValueKey('breeze-tv-list-download'),
      icon: Icons.download_rounded,
      label: TvStrings.of(context).download,
      onTap: () async {
        final list = await songs();
        if (context.mounted && list.isNotEmpty) {
          breezeDownloadSongs(context, list);
        }
      },
    );
  }
}
