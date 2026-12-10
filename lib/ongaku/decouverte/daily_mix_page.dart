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
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/daily_mix.dart';
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/home/home_widgets.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart'
    show saveSongMixPlaylist;
import 'package:musify/ongaku/mix/song_mix_page.dart' show SongMixCover;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/services/common_services.dart'
    show isSongAlreadyOffline, makeSongOffline;
import 'package:musify/utilities/flutter_toast.dart';

/// Path of the day's mix under Home.
const breezeDailyMixPath = '/home/daily';

/// The day's mix colours (one of Home's mix pairs, by weekday).
List<Color> dailyMixColors(DateTime day) => mixColors(1 + day.weekday % 4);

/// Downloads that can be asked for: songs of the catalogue, not yet on
/// the phone. Phone files and other sources are left out.
List<Map> downloadableSongs(List<Map> songs) => [
  for (final song in songs)
    if (song['ytid'] is String &&
        !(song['ytid'] as String).contains(':') &&
        !(song['ytid'] as String).startsWith('local_') &&
        song['isLive'] != true &&
        !isSongAlreadyOffline(song['ytid']))
      song,
];

/// « Télécharger »: every song of [songs] not yet downloaded joins the
/// download queue (one after the other, kept across restarts).
void breezeDownloadSongs(BuildContext context, List<Map> songs) {
  final strings = DecouverteStrings.of(context);
  final missing = downloadableSongs(songs);
  if (missing.isEmpty) {
    showToast(context, strings.allDownloaded);
    return;
  }
  HapticFeedback.lightImpact().ignore();
  showToast(context, strings.downloading(missing.length));
  unawaited(() async {
    for (final song in missing) {
      try {
        await makeSongOffline(Map<String, dynamic>.from(song));
      } catch (e) {
        logger.log('Breeze daily mix: a download failed', error: e);
      }
    }
  }());
}

/// « Mix du jour »: made at the first opening of the day, then the same
/// all day. Lecture, Aléatoire, Enregistrer, Télécharger.
class BreezeDailyMixPage extends StatefulWidget {
  const BreezeDailyMixPage({super.key});

  @override
  State<BreezeDailyMixPage> createState() => _BreezeDailyMixPageState();
}

class _BreezeDailyMixPageState extends State<BreezeDailyMixPage> {
  late Future<DailyMix> _mix = BreezeDailyMix.today();

  void _retry() => setState(() => _mix = BreezeDailyMix.today());

  Future<void> _save(DailyMix mix) async {
    final strings = DecouverteStrings.of(context);
    final now = BreezeDailyMix.clock();
    String? id;
    try {
      id = saveSongMixPlaylist(
        context,
        strings.dailyMixPlaylist(now),
        mix.songs,
      );
    } catch (e) {
      logger.log('Breeze daily mix: save failed', error: e);
    }
    if (!mounted) return;
    if (id == null) {
      showToast(context, strings.saveFailed);
      return;
    }
    final playlistId = id;
    HapticFeedback.lightImpact().ignore();
    showToastWithButton(context, strings.saved, strings.view, () {
      if (!mounted) return;
      Navigator.of(context).push(
        CupertinoPageRoute<void>(
          builder: (_) => PlaylistPage(playlistId: playlistId),
        ),
      );
    }, icon: Icons.playlist_add_check_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final strings = DecouverteStrings.of(context);
    final now = BreezeDailyMix.clock();
    final colors = dailyMixColors(now);
    return FutureBuilder<DailyMix>(
      future: _mix,
      builder: (context, snapshot) {
        final mix = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done) {
          return _Message(text: strings.dailyMixMaking, busy: true);
        }
        if (mix == null || mix.songs.isEmpty) {
          return _Message(
            text: strings.dailyMixNothing,
            action: strings.retry,
            onAction: _retry,
          );
        }
        return OndeaSongListPage(
          title: strings.dailyMix,
          subtitle: mix.offline
              ? strings.dailyMixFromDownloads
              : '${strings.shortDate(now)} · ${strings.songs(mix.songs.length)}',
          songs: mix.songs,
          colors: colors,
          cover: DailyMixCover(day: now, songs: mix.songs),
          actions: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _Pill(
                key: const ValueKey('breeze-daily-save'),
                icon: Icons.playlist_add_rounded,
                label: strings.save,
                onTap: () => _save(mix),
              ),
              _Pill(
                key: const ValueKey('breeze-daily-download'),
                icon: Icons.download_rounded,
                label: strings.download,
                onTap: () => breezeDownloadSongs(context, mix.songs),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The day's mix cover: its artworks with the mix colour, and the date.
class DailyMixCover extends StatelessWidget {
  const DailyMixCover({super.key, required this.day, required this.songs});

  final DateTime day;
  final List<Map> songs;

  @override
  Widget build(BuildContext context) {
    final strings = DecouverteStrings.of(context);
    const shadow = [Shadow(color: Color(0x66000000), blurRadius: 10)];
    return Stack(
      fit: StackFit.expand,
      children: [
        SongMixCover(songs: songs, colors: dailyMixColors(day)),
        Positioned(
          left: 10,
          top: 6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${day.day}',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  color: Colors.white,
                  fontSize: 30,
                  height: 1.05,
                  fontWeight: FontWeight.w900,
                  shadows: shadow,
                ),
              ),
              Text(
                strings.month(day),
                style: const TextStyle(
                  fontFamily: 'Inter',
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  shadows: shadow,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Home's first mix tile: « Mix du jour » and the date.
class BreezeDailyMixTile extends StatelessWidget {
  const BreezeDailyMixTile({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = DecouverteStrings.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: BreezeDailyMix.changes,
      builder: (context, _, _) {
        final now = BreezeDailyMix.clock();
        final kept = BreezeDailyMix.kept();
        return OngakuSquareTile(
          key: const ValueKey('breeze-daily-mix'),
          artwork: RepaintBoundary(
            child: DailyMixCover(day: now, songs: kept?.songs ?? const []),
          ),
          title: strings.dailyMix,
          subtitle: strings.shortDate(now),
          onTap: () => context.push(breezeDailyMixPath),
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return OngakuPressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: colorScheme.onSurface.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: colorScheme.primary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: colorScheme.primary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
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
    final strings = DecouverteStrings.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: strings.dailyMix, showBack: true),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (busy) ...[
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                    ],
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colorScheme.onSurface.withValues(alpha: 0.7),
                        fontSize: 16,
                      ),
                    ),
                    if (action != null && onAction != null) ...[
                      const SizedBox(height: 12),
                      TextButton(onPressed: onAction, child: Text(action!)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
