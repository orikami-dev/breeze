/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/l10n/stats_strings.dart';
import 'package:musify/ongaku/stats/monthly_service.dart';
import 'package:musify/ongaku/stats/monthly_store.dart';
import 'package:musify/ongaku/stats/stats_aggregates.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/song_artwork.dart';

/// Path of « Vos artistes », under the statistics page.
const ondeaYourArtistsPath = '/home/you/artists';

/// Path of one artist's « Vos écoutes » (`?name=`).
const ondeaArtistListeningPath = '/home/you/artist';

/// Opens « Vos écoutes » of the artist [name].
void openOndeaArtistListening(BuildContext context, String name) =>
    context.push(
      Uri(
        path: ondeaArtistListeningPath,
        queryParameters: {'name': name},
      ).toString(),
    );

List<RankedArtist>? _ranking;
int _rankingVersion = -1;

/// Every artist heard (since 2.3), heard most first; computed again when
/// the store changed.
List<RankedArtist> ondeaAllTimeArtists() {
  final version = ondeaMonthlyStats.version;
  if (_ranking == null || _rankingVersion != version) {
    _ranking = allTimeArtists(ondeaMonthlyStats.data);
    _rankingVersion = version;
  }
  return _ranking!;
}

/// « Vos écoutes » of [artist] on the artist page: time, plays, rank,
/// first listen, plays per month, top songs. Nothing when never heard.
class OndeaArtistListeningBlock extends StatelessWidget {
  const OndeaArtistListeningBlock({
    super.key,
    required this.artist,
    this.stats,
    this.now,
    this.showTitle = true,
  });

  final String artist;

  /// The data (tests); the app's store when null.
  final MonthlyStats? stats;
  final DateTime? now;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final data = stats;
    final ArtistListeningStats? listening;
    try {
      listening = artistListening(
        data ?? ondeaMonthlyStats.data,
        artist,
        now: now ?? DateTime.now(),
        ranking: data == null ? ondeaAllTimeArtists() : null,
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
    if (listening == null) return const SizedBox.shrink();
    return _Block(
      stats: listening,
      now: now ?? DateTime.now(),
      showTitle: showTitle,
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({
    required this.stats,
    required this.now,
    required this.showTitle,
  });

  final ArtistListeningStats stats;
  final DateTime now;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final strings = StatsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
    final margin = ongakuPageMargin(context);
    final number = _format(NumberFormat.decimalPattern, locale);
    final first = stats.firstHeard;
    final muted = colorScheme.onSurface.withValues(alpha: 0.55);
    final playlist = {
      'title': stats.name,
      'list': [for (final s in stats.topSongs) s.song],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle) OngakuSectionTitle(title: strings.yourListening),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _Figure(
                          value: strings.duration(stats.seconds),
                          label: strings.timeLabel,
                        ),
                        _Figure(
                          value: number.format(stats.plays),
                          label: strings.playsLabel,
                        ),
                        _Figure(
                          value: strings.rankShort(stats.rank),
                          label: strings.rankLabel,
                        ),
                      ],
                    ),
                    if (first != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        strings.firstHeard(
                          _format(DateFormat.yMMMMd, locale).format(first),
                        ),
                        style: TextStyle(color: muted, fontSize: 13.5),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      strings.perMonth,
                      style: TextStyle(
                        color: muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _Sparkline(
                      values: stats.playsByMonth,
                      now: now,
                      locale: locale,
                      color: colorScheme.primary,
                      muted: muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (stats.topSongs.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(margin, 16, margin, 4),
            child: Text(
              strings.yourSongs,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final (i, song) in stats.topSongs.indexed)
            InkWell(
              onTap: () => audioHandler.playPlaylistSong(
                playlist: playlist,
                songIndex: i,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: margin, vertical: 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    SongArtworkWidget(
                      metadata: mapToMediaItem(song.song),
                      size: 46,
                      borderRadius: 8,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        song.song['title']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      strings.plays(song.plays),
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'Inter',
                color: colorScheme.onSurface,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurface.withValues(alpha: 0.55),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

/// Plays of the last 12 months as small bars, the month initials under
/// them.
class _Sparkline extends StatelessWidget {
  const _Sparkline({
    required this.values,
    required this.now,
    required this.locale,
    required this.color,
    required this.muted,
  });

  final List<int> values;
  final DateTime now;
  final String locale;
  final Color color;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final highest = values.fold(1, (a, b) => b > a ? b : a);
    final letters = _format(([l]) => DateFormat('MMMMM', l), locale);
    final count = values.length;
    final months = [
      for (var i = count - 1; i >= 0; i--) DateTime(now.year, now.month - i),
    ];
    final label = [
      for (var i = 0; i < count; i++)
        if (values[i] > 0)
          '${_format(DateFormat.MMMM, locale).format(months[i])} ${values[i]}',
    ].join(', ');
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < count; i++)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        height: 3 + 37 * values[i] / highest,
                        margin: const EdgeInsets.symmetric(horizontal: 2.5),
                        decoration: BoxDecoration(
                          color: values[i] == 0
                              ? muted.withValues(alpha: 0.25)
                              : color.withValues(
                                  alpha: i == count - 1 ? 1 : 0.7,
                                ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        letters.format(months[i]),
                        style: TextStyle(fontSize: 10.5, color: muted),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// « Vos écoutes » of one artist, as a page (from « Vos artistes »).
class OndeaArtistListeningPage extends StatelessWidget {
  const OndeaArtistListeningPage({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final strings = StatsStrings.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: name, showBack: true),
          ),
          SliverToBoxAdapter(
            child: OndeaArtistListeningBlock(artist: name, showTitle: false),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                ongakuPageMargin(context),
                20,
                ongakuPageMargin(context),
                0,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  icon: const Icon(FluentIcons.person_24_regular),
                  label: Text(strings.openArtist),
                  onPressed: () => context.push(
                    '/home/artist/${Uri.encodeComponent(name)}',
                    extra: {
                      'ytid': name,
                      'title': name,
                      'source': 'youtube-artist',
                      'isArtist': true,
                      'list': [],
                    },
                  ),
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

/// « Vos artistes »: every artist heard since 2.3, by listening time; a tap
/// opens their « Vos écoutes ».
class OndeaYourArtistsPage extends StatelessWidget {
  const OndeaYourArtistsPage({super.key, this.artists});

  /// The list (tests); the app's store when null.
  final List<RankedArtist>? artists;

  @override
  Widget build(BuildContext context) {
    final strings = StatsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final list = (artists ?? ondeaAllTimeArtists())
        .where((a) => a.plays > 0)
        .take(200)
        .toList();
    final muted = colorScheme.onSurface.withValues(alpha: 0.55);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: strings.yourArtists, showBack: true),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(margin, 0, margin, 8),
              child: Text(
                list.isEmpty
                    ? strings.noArtists
                    : '${strings.yourArtistsBody} ${strings.sinceVersion}',
                style: TextStyle(color: muted, fontSize: 14),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: list.length,
            itemBuilder: (context, i) {
              final artist = list[i];
              return InkWell(
                onTap: () => openOndeaArtistListening(context, artist.name),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: margin,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 36,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: i < 3 ? colorScheme.primary : muted,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      ClipOval(
                        child: SongArtworkWidget(
                          metadata: mapToMediaItem(artist.song),
                          size: 52,
                          borderRadius: 0,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              artist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colorScheme.onSurface,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${strings.duration(artist.seconds)} · '
                              '${strings.plays(artist.plays)}',
                              style: TextStyle(color: muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: muted),
                    ],
                  ),
                ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

T _format<T>(T Function([String? locale]) make, String locale) {
  try {
    return make(locale);
  } catch (_) {
    return make('en');
  }
}
