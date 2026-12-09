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

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/podcast_strings.dart';
import 'package:musify/ongaku/podcasts/podcast_client.dart';
import 'package:musify/ongaku/podcasts/podcast_downloads.dart';
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/podcasts/podcast_page.dart';
import 'package:musify/ongaku/podcasts/podcast_playback.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/artwork_provider.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// What the podcast widgets act through. Tests replace it.
class PodcastActions {
  const PodcastActions({
    this.play = playPodcastEpisode,
    this.queue = queuePodcastEpisode,
    this.toast = showToast,
  });

  final Future<void> Function(PodcastEpisode, [PodcastShow?]) play;
  final Future<void> Function(PodcastEpisode, [PodcastShow?]) queue;
  final void Function(BuildContext context, String text) toast;

  static PodcastActions current = const PodcastActions();
}

/// Opens a show's page above the current tab.
Future<void> openPodcastShow(BuildContext context, PodcastShow show) =>
    Navigator.of(context).push(
      CupertinoPageRoute<void>(builder: (_) => PodcastShowPage(show: show)),
    );

/// Opens a show of Apple's chart (its feed is looked up first).
Future<void> openPodcastEntry(
  BuildContext context,
  PodcastDirectoryEntry entry,
) {
  final show = entry.toShow();
  if (show != null) return openPodcastShow(context, show);
  return Navigator.of(context).push(
    CupertinoPageRoute<void>(builder: (_) => PodcastEntryLoader(entry: entry)),
  );
}

/// Opens Library > Podcasts above the current tab.
Future<void> openPodcastsPage(BuildContext context) =>
    Navigator.of(context)
        .push(CupertinoPageRoute<void>(builder: (_) => const PodcastsPage()));

/// A toast saying why a podcast could not be read.
void showPodcastError(BuildContext context, Object error) {
  final strings = PodcastStrings.of(context);
  final text = switch (error) {
    PodcastException(error: PodcastError.notFeed) => strings.notFeed,
    PodcastException(error: PodcastError.busy) => strings.busy,
    _ => offlineMode.value ? strings.offline : strings.unreachable,
  };
  PodcastActions.current.toast(context, text);
}

/// A show's square artwork, a microphone on a gradient when it has none.
class PodcastArtwork extends StatelessWidget {
  const PodcastArtwork({super.key, this.url, this.radius = 10});

  final String? url;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: AspectRatio(
        aspectRatio: 1,
        child: url == null
            ? const _ArtworkFallback()
            : Image(
                image: ArtworkProvider.get(url),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const _ArtworkFallback(),
              ),
      ),
    );
  }
}

class _ArtworkFallback extends StatelessWidget {
  const _ArtworkFallback();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF8E44EC), Color(0xFFD05CE3)],
          ),
        ),
        child: Center(
          child: Icon(
            Icons.podcasts_rounded,
            size: (constraints.biggest.shortestSide * 0.42).clamp(14, 72),
            color: Colors.white.withValues(alpha: 0.92),
          ),
        ),
      ),
    );
  }
}

/// A show on a shelf or in a grid: artwork, name, author. A tap opens it.
class PodcastShowTile extends StatelessWidget {
  const PodcastShowTile({super.key, required this.show});

  final PodcastShow show;

  @override
  Widget build(BuildContext context) {
    return OngakuSquareTile(
      artwork: PodcastArtwork(url: show.artwork, radius: 0),
      title: show.title,
      subtitle: show.author,
      onTap: () => openPodcastShow(context, show),
    );
  }
}

/// A show of Apple's chart or of a search, on a shelf.
class PodcastEntryTile extends StatelessWidget {
  const PodcastEntryTile({super.key, required this.entry});

  final PodcastDirectoryEntry entry;

  @override
  Widget build(BuildContext context) {
    return OngakuSquareTile(
      artwork: PodcastArtwork(url: entry.artwork, radius: 0),
      title: entry.title,
      subtitle: entry.author ?? entry.genre,
      onTap: () => openPodcastEntry(context, entry),
    );
  }
}

/// Height of a shelf of square tiles, following the text size.
double podcastShelfHeight(BuildContext context, double itemWidth) {
  final scaler = MediaQuery.textScalerOf(context);
  return itemWidth + 8 + scaler.scale(14) * 1.4 + scaler.scale(13) * 1.4 + 6;
}

double podcastTileWidth(BuildContext context) =>
    ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);

/// A show found by a search, as a row.
class PodcastEntryRow extends StatelessWidget {
  const PodcastEntryRow({super.key, required this.entry});

  final PodcastDirectoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => openPodcastEntry(context, entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 60,
              child: PodcastArtwork(url: entry.artwork, radius: 8),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  if (entry.author != null)
                    Text(
                      entry.author!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: colorScheme.onSurface.withValues(alpha: 0.35),
            ),
          ],
        ),
      ),
    );
  }
}

/// One episode in a list: date and length, title, a line of description,
/// the place reached, a play button and a menu (Lire à la suite, écouté,
/// télécharger).
class PodcastEpisodeRow extends StatelessWidget {
  const PodcastEpisodeRow({
    super.key,
    required this.episode,
    this.show,
    this.showName = false,
  });

  final PodcastEpisode episode;
  final PodcastShow? show;

  /// Lists mixing shows (new episodes): the show's name and picture.
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final library = PodcastLibrary.instance;
    final downloads = PodcastDownloads.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        library,
        library.progressChanges,
        downloads.progress,
      ]),
      builder: (context, _) => _build(context, library, downloads),
    );
  }

  Widget _build(
    BuildContext context,
    PodcastLibrary library,
    PodcastDownloads downloads,
  ) {
    final strings = PodcastStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.58);
    final progress = library.progressOf(episode.key);
    final downloaded = library.isDownloaded(episode.key);
    final downloading = downloads.progress.value.containsKey(episode.key);
    final total = progress.duration ?? episode.duration;

    final caption = [
      if (showName && show != null) show!.title,
      if (episode.published != null) strings.date(episode.published!),
    ].join(' · ');
    final String? timeText;
    if (progress.played) {
      timeText = strings.played;
    } else if (progress.started && total != null) {
      final left = total - progress.position;
      timeText = strings.minutesLeft(
        (left.inSeconds / 60).ceil().clamp(1, 100000),
      );
    } else {
      timeText = total == null ? null : strings.length(total);
    }

    return InkWell(
      key: ValueKey('podcast-episode-${episode.key}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => PodcastActions.current.play(episode, show),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showName) ...[
              SizedBox(
                width: 56,
                child: PodcastArtwork(
                  url: episode.image ?? show?.artwork,
                  radius: 8,
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (caption.isNotEmpty)
                    Text(
                      caption.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.3,
                        color: muted,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    episode.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: progress.played
                          ? colorScheme.onSurface.withValues(alpha: 0.6)
                          : colorScheme.onSurface,
                    ),
                  ),
                  if (episode.description != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      episode.description!.replaceAll('\n', ' '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, color: muted),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _PlayChip(
                        progress: progress,
                        label: timeText,
                        played: progress.played,
                      ),
                      if (downloaded) ...[
                        const SizedBox(width: 8),
                        Icon(
                          FluentIcons.arrow_circle_down_24_filled,
                          size: 18,
                          color: muted,
                          semanticLabel: strings.downloaded,
                        ),
                      ] else if (downloading) ...[
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            value: downloads.progress.value[episode.key],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            _EpisodeMenu(
              episode: episode,
              show: show,
              played: progress.played,
              downloaded: downloaded,
              downloading: downloading,
            ),
          ],
        ),
      ),
    );
  }
}

/// Play button with the time (left), and a bar of the place reached.
class _PlayChip extends StatelessWidget {
  const _PlayChip({
    required this.progress,
    required this.label,
    required this.played,
  });

  final EpisodeProgress progress;
  final String? label;
  final bool played;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fraction = progress.started ? progress.fraction : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              played ? Icons.check_rounded : Icons.play_arrow_rounded,
              size: 18,
              color: colorScheme.primary,
            ),
            if (fraction != null) ...[
              const SizedBox(width: 6),
              SizedBox(
                width: 36,
                height: 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: fraction,
                    color: colorScheme.primary,
                    backgroundColor: colorScheme.primary.withValues(alpha: 0.2),
                  ),
                ),
              ),
            ],
            if (label != null) ...[
              const SizedBox(width: 6),
              Text(
                label!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.primary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _EpisodeAction { playNext, played, unplayed, download, cancel, remove }

class _EpisodeMenu extends StatelessWidget {
  const _EpisodeMenu({
    required this.episode,
    required this.show,
    required this.played,
    required this.downloaded,
    required this.downloading,
  });

  final PodcastEpisode episode;
  final PodcastShow? show;
  final bool played;
  final bool downloaded;
  final bool downloading;

  Future<void> _run(BuildContext context, _EpisodeAction action) async {
    final strings = PodcastStrings.of(context);
    final library = PodcastLibrary.instance;
    final downloads = PodcastDownloads.instance;
    switch (action) {
      case _EpisodeAction.playNext:
        await PodcastActions.current.queue(episode, show);
        if (context.mounted)
          PodcastActions.current.toast(context, strings.addedToQueue);
      case _EpisodeAction.played:
        library.markPlayed(episode.key, true);
      case _EpisodeAction.unplayed:
        library.markPlayed(episode.key, false);
      case _EpisodeAction.download:
        final ok = await downloads.download(episode);
        if (!ok && context.mounted && !library.isDownloaded(episode.key)) {
          PodcastActions.current.toast(context, strings.downloadFailed);
        }
      case _EpisodeAction.cancel:
        downloads.cancel(episode.key);
      case _EpisodeAction.remove:
        await downloads.remove(episode.key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = PodcastStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    PopupMenuItem<_EpisodeAction> item(
      _EpisodeAction value,
      IconData icon,
      String label,
    ) => PopupMenuItem(
      value: value,
      child: ListTile(leading: Icon(icon), title: Text(label)),
    );
    return PopupMenuButton<_EpisodeAction>(
      key: ValueKey('podcast-menu-${episode.key}'),
      tooltip: strings.more,
      icon: Icon(Icons.more_horiz_rounded, color: colorScheme.primary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: (action) => _run(context, action),
      itemBuilder: (context) => [
        item(
          _EpisodeAction.playNext,
          Icons.playlist_play_rounded,
          strings.playNext,
        ),
        if (played)
          item(
            _EpisodeAction.unplayed,
            Icons.undo_rounded,
            strings.markUnplayed,
          )
        else
          item(_EpisodeAction.played, Icons.check_rounded, strings.markPlayed),
        if (downloaded)
          item(
            _EpisodeAction.remove,
            FluentIcons.delete_24_regular,
            strings.removeDownload,
          )
        else if (downloading)
          item(
            _EpisodeAction.cancel,
            Icons.close_rounded,
            strings.cancelDownload,
          )
        else if (!offlineMode.value)
          item(
            _EpisodeAction.download,
            FluentIcons.arrow_download_24_regular,
            strings.download,
          ),
      ],
    );
  }
}

/// An episode on a Home shelf: its picture, its title, the show and date.
class PodcastEpisodeTile extends StatelessWidget {
  const PodcastEpisodeTile({super.key, required this.item});

  final ShowEpisode item;

  @override
  Widget build(BuildContext context) {
    final strings = PodcastStrings.of(context);
    final episode = item.episode;
    return GestureDetector(
      onLongPress: () => openPodcastShow(context, item.show),
      child: OngakuSquareTile(
        artwork: PodcastArtwork(
          url: episode.image ?? item.show.artwork,
          radius: 0,
        ),
        title: episode.title,
        subtitle: [
          item.show.title,
          if (episode.published != null) strings.date(episode.published!),
        ].join(' · '),
        onTap: () => PodcastActions.current.play(episode, item.show),
      ),
    );
  }
}

/// Accueil's « Podcasts »: the new episodes of the subscriptions. Nothing
/// without subscriptions (the section is there to be useful once the
/// listener subscribes). The title opens Library > Podcasts.
class PodcastHomeShelf extends StatefulWidget {
  const PodcastHomeShelf({super.key});

  @override
  State<PodcastHomeShelf> createState() => _PodcastHomeShelfState();
}

class _PodcastHomeShelfState extends State<PodcastHomeShelf> {
  final _library = PodcastLibrary.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _library.open();
      if (!mounted || offlineMode.value || !_library.hasSubscriptions) return;
      unawaited(_library.refreshSubscriptions());
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = PodcastStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_library, _library.progressChanges]),
      builder: (context, _) {
        if (!_library.hasSubscriptions) return const SizedBox.shrink();
        final items = _library.newEpisodes(limit: 16);
        final width = podcastTileWidth(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OngakuSectionTitle(
              title: strings.podcasts,
              onTap: () => openPodcastsPage(context),
            ),
            if (items.isEmpty)
              OngakuShelf(
                height: podcastShelfHeight(context, width),
                itemWidth: width,
                itemCount: _library.subscriptions.length,
                itemBuilder: (context, i) =>
                    PodcastShowTile(show: _library.subscriptions[i]),
              )
            else
              OngakuShelf(
                height: podcastShelfHeight(context, width),
                itemWidth: width,
                itemCount: items.length,
                itemBuilder: (context, i) => PodcastEpisodeTile(item: items[i]),
              ),
          ],
        );
      },
    );
  }
}

/// The search tab's « Podcasts » chip: shows of Apple's directory for
/// [query]. Asked only when the chip is chosen (each search goes to Apple).
class PodcastSearchSliver extends StatefulWidget {
  const PodcastSearchSliver({super.key, required this.query});

  final String query;

  @override
  State<PodcastSearchSliver> createState() => _PodcastSearchSliverState();
}

class _PodcastSearchSliverState extends State<PodcastSearchSliver> {
  late Future<List<PodcastDirectoryEntry>> _results = _search();

  Future<List<PodcastDirectoryEntry>> _search() {
    if (offlineMode.value) return Future.value(const []);
    final country =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    return PodcastDirectory.shared.search(widget.query, countryCode: country);
  }

  @override
  void didUpdateWidget(PodcastSearchSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) _results = _search();
  }

  @override
  Widget build(BuildContext context) {
    final strings = PodcastStrings.of(context);
    final margin = ongakuPageMargin(context);
    return FutureBuilder<List<PodcastDirectoryEntry>>(
      future: _results,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final error = snapshot.error;
        final results = snapshot.data ?? const <PodcastDirectoryEntry>[];
        if (error != null || results.isEmpty) {
          final text = switch (error) {
            PodcastException(error: PodcastError.busy) => strings.busy,
            null => offlineMode.value ? strings.offline : strings.noResults,
            _ => strings.unreachable,
          };
          return SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(margin, 32, margin, 0),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.6),
                ),
              ),
            ),
          );
        }
        return SliverPadding(
          padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
          sliver: SliverList.builder(
            itemCount: results.length,
            itemBuilder: (context, i) => PodcastEntryRow(entry: results[i]),
          ),
        );
      },
    );
  }
}

/// The player's −15 s / +30 s buttons: a round arrow with the seconds in
/// it (turning forward for [forward]).
class PodcastSkipGlyph extends StatelessWidget {
  const PodcastSkipGlyph({
    super.key,
    required this.seconds,
    required this.size,
    required this.color,
    this.forward = false,
  });

  final int seconds;
  final double size;
  final Color color;
  final bool forward;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.flip(
            flipX: forward,
            child: Icon(Icons.replay_rounded, size: size, color: color),
          ),
          Padding(
            padding: EdgeInsets.only(top: size * 0.08),
            child: Text(
              '$seconds',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: size * 0.27,
                fontWeight: FontWeight.w800,
                color: color,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
