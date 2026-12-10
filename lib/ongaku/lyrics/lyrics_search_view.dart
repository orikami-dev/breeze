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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/karaoke_strings.dart';
import 'package:musify/ongaku/lyrics/lyrics_search.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/app_utils.dart' show getItemBorderRadius;
import 'package:musify/widgets/song_bar.dart';

/// Breeze 2.4: the results of the « Paroles » chip of the Search tab: the
/// songs whose lyrics hold [query]'s words, each with the line found, then
/// the ones that may. Asked only when the chip is chosen.
class LyricsSearchSliver extends StatefulWidget {
  const LyricsSearchSliver({super.key, required this.query, this.search});

  final String query;

  /// Tests give their own.
  final LyricsSearch? search;

  @override
  State<LyricsSearchSliver> createState() => _LyricsSearchSliverState();
}

class _LyricsSearchSliverState extends State<LyricsSearchSliver> {
  StreamSubscription<List<LyricsSearchHit>>? _subscription;
  List<LyricsSearchHit>? _hits;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(LyricsSearchSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) _start();
  }

  void _start() {
    unawaited(_subscription?.cancel());
    _hits = null;
    _done = false;
    if (offlineMode.value) {
      _done = true;
      return;
    }
    _subscription = (widget.search ?? LyricsSearch.shared)
        .search(widget.query)
        .listen(
          (hits) {
            if (mounted) setState(() => _hits = hits);
          },
          onError: (Object _) {},
          onDone: () {
            if (mounted) setState(() => _done = true);
          },
        );
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = KaraokeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final hits = _hits;

    if (hits == null || hits.isEmpty) {
      final waiting = hits == null && !_done;
      return SliverToBoxAdapter(
        key: const ValueKey('breeze-lyrics-search'),
        child: Padding(
          padding: EdgeInsets.fromLTRB(margin, 48, margin, 24),
          child: Column(
            children: [
              if (waiting)
                SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: colorScheme.primary,
                  ),
                )
              else
                Icon(
                  FluentIcons.search_24_regular,
                  size: 40,
                  color: colorScheme.onSurface.withValues(alpha: 0.3),
                ),
              const SizedBox(height: 12),
              Text(
                waiting
                    ? strings.lyricsSearching
                    : offlineMode.value
                    ? strings.lyricsOffline
                    : strings.lyricsNoResults,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: waiting ? 14 : 17,
                  fontWeight: waiting ? FontWeight.w500 : FontWeight.w700,
                  color: colorScheme.onSurface.withValues(
                    alpha: waiting ? 0.6 : 1,
                  ),
                ),
              ),
              if (!waiting && !offlineMode.value) ...[
                const SizedBox(height: 4),
                Text(
                  strings.lyricsNoResultsHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: colorScheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final confirmed = hits.where((hit) => hit.confirmed).toList();
    final maybe = hits.where((hit) => !hit.confirmed).toList();
    return SliverMainAxisGroup(
      key: const ValueKey('breeze-lyrics-search'),
      slivers: [
        if (confirmed.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: OngakuSectionTitle(title: strings.lyricsMatches),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: SliverList.builder(
              itemCount: confirmed.length,
              itemBuilder: (context, i) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SongBar(
                    confirmed[i].song,
                    true,
                    key: ValueKey('lyrics-hit-${confirmed[i].song['ytid']}'),
                    showMusicDuration: true,
                    borderRadius: getItemBorderRadius(0, 1),
                  ),
                  // The line found, under its song.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                    child: Text(
                      '« ${confirmed[i].line} »',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.3,
                        fontStyle: FontStyle.italic,
                        color: colorScheme.onSurface.withValues(alpha: 0.66),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (maybe.isNotEmpty) ...[
          if (confirmed.isNotEmpty || _done)
            SliverToBoxAdapter(
              child: OngakuSectionTitle(title: strings.lyricsMaybe),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: SliverList.builder(
              itemCount: maybe.length,
              itemBuilder: (context, i) => SongBar(
                maybe[i].song,
                true,
                key: ValueKey('lyrics-maybe-${maybe[i].song['ytid']}'),
                showMusicDuration: true,
                borderRadius: getItemBorderRadius(i, maybe.length),
              ),
            ),
          ),
        ],
        if (!_done)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
