/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/explore/explore_widgets.dart'
    show OndeaPillButton;
import 'package:musify/ongaku/home/home_widgets.dart';
import 'package:musify/ongaku/l10n/mix_strings.dart';
import 'package:musify/ongaku/mix/song_mix.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// « Mix : <titre> »: the mix of one song, made when the page opens. Like
/// Home's daily mixes (cover of its artworks, Lecture, Aléatoire, the
/// songs), with Lire ensuite, À la suite and Enregistrer en playlist.
class OndeaSongMixPage extends StatefulWidget {
  const OndeaSongMixPage({super.key, required this.seed, this.make});

  final Map seed;

  /// Makes the mix ([buildSongMix] by default; a fake in tests).
  final Future<SongMix> Function(Map seed)? make;

  @override
  State<OndeaSongMixPage> createState() => _OndeaSongMixPageState();
}

class _OndeaSongMixPageState extends State<OndeaSongMixPage> {
  late Future<SongMix> _mix = _start();

  Future<SongMix> _start() => (widget.make ?? buildSongMix)(widget.seed);

  void _retry() => setState(() {
    _mix = _start();
  });

  @override
  Widget build(BuildContext context) {
    final strings = MixStrings.of(context);
    final colors = songMixColors(widget.seed);
    return FutureBuilder<SongMix>(
      future: _mix,
      builder: (context, snapshot) {
        final mix = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done) {
          return _MixMessage(
            seed: widget.seed,
            colors: colors,
            busy: true,
            text: strings.making,
          );
        }
        if (mix == null || mix.isEmpty) {
          return _MixMessage(
            seed: widget.seed,
            colors: colors,
            text: strings.nothing,
            onRetry: _retry,
          );
        }
        final songs = [for (final song in mix.songs) _stringKeys(song)];
        final artists = mix.artists();
        return OndeaSongListPage(
          title: strings.mixTitle(mix.title),
          subtitle: artists.isEmpty
              ? null
              : strings.withArtists(artists.join(', ')),
          songs: songs,
          colors: colors,
          cover: SongMixCover(songs: songs, colors: colors),
          actions: SongMixActions(mix: mix),
        );
      },
    );
  }
}

Map<String, dynamic> _stringKeys(Map song) => {
  for (final entry in song.entries) entry.key.toString(): entry.value,
};

/// The colours of a song's mix (one of the daily mixes' pairs, always the
/// same for a song).
List<Color> songMixColors(Map seed) {
  final id = seed['ytid']?.toString() ?? '';
  var sum = 0;
  for (final unit in id.codeUnits) {
    sum = (sum + unit) % 997;
  }
  return mixColors(1 + sum % 4);
}

/// Lire ensuite, À la suite, Enregistrer en playlist.
class SongMixActions extends StatelessWidget {
  const SongMixActions({super.key, required this.mix});

  final SongMix mix;

  @override
  Widget build(BuildContext context) {
    final strings = MixStrings.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        _MixPill(
          key: const ValueKey('breeze-mix-next'),
          icon: Icons.playlist_play_rounded,
          label: strings.playNext,
          onTap: () => ondeaQueueSongMix(context, mix, next: true),
        ),
        _MixPill(
          key: const ValueKey('breeze-mix-later'),
          icon: Icons.queue_music_rounded,
          label: strings.playLater,
          onTap: () => ondeaQueueSongMix(context, mix, next: false),
        ),
        _MixPill(
          key: const ValueKey('breeze-mix-save'),
          icon: Icons.playlist_add_rounded,
          label: strings.saveAsPlaylist,
          onTap: () => ondeaSaveSongMix(context, mix),
        ),
      ],
    );
  }
}

/// A mix's cover: four artworks of its songs (or the first one), the mix
/// colour rising from the bottom with « MIX » and a sparkle.
class SongMixCover extends StatelessWidget {
  const SongMixCover({super.key, required this.songs, required this.colors});

  final List<Map> songs;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final images = <String>[];
    for (final song in songs) {
      final image = song['image']?.toString() ?? '';
      if (image.startsWith('https://') && !images.contains(image)) {
        images.add(image);
      }
      if (images.length == 4) break;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
        ),
        if (images.length == 4)
          Column(
            children: [
              for (var row = 0; row < 2; row++)
                Expanded(
                  child: Row(
                    children: [
                      for (var col = 0; col < 2; col++)
                        Expanded(
                          child: OngakuCoverImage(images[row * 2 + col]),
                        ),
                    ],
                  ),
                ),
            ],
          )
        else if (images.isNotEmpty)
          OngakuCoverImage(images.first),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                colors.last.withValues(alpha: 0),
                colors.last.withValues(alpha: 0.55),
                colors.last,
              ],
              stops: const [0.35, 0.65, 1],
            ),
          ),
        ),
        const Positioned(
          left: 10,
          right: 10,
          bottom: 8,
          child: Text(
            'MIX',
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'Inter',
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
            ),
          ),
        ),
        Positioned(
          right: 10,
          top: 8,
          child: Icon(
            Icons.auto_awesome_rounded,
            size: 26,
            color: Colors.white.withValues(alpha: 0.92),
            shadows: const [Shadow(color: Color(0x55000000), blurRadius: 10)],
          ),
        ),
      ],
    );
  }
}

/// While the mix is made, or when nothing was found: the seed's cover, a
/// line of text, and Réessayer.
class _MixMessage extends StatelessWidget {
  const _MixMessage({
    required this.seed,
    required this.colors,
    required this.text,
    this.busy = false,
    this.onRetry,
  });

  final Map seed;
  final List<Color> colors;
  final String text;
  final bool busy;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final top = MediaQuery.paddingOf(context).top;
    final margin = ongakuPageMargin(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    final coverSize = (MediaQuery.sizeOf(context).width * 0.5).clamp(
      140.0,
      240.0,
    );
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [colors.first.withValues(alpha: 0.55), background],
            stops: const [0, 0.5],
          ),
        ),
        child: ListView(
          padding: EdgeInsets.fromLTRB(margin, top + 6, margin, 32),
          children: [
            const OngakuBackButton(),
            Center(
              child: SizedBox.square(
                dimension: coverSize,
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(16),
                  child: SongMixCover(songs: [seed], colors: colors),
                ),
              ),
            ),
            const SizedBox(height: 24),
            if (busy) const Center(child: CircularProgressIndicator.adaptive()),
            if (busy) const SizedBox(height: 16),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurface.withValues(alpha: 0.7),
                fontSize: 15,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              Center(
                child: _MixPill(
                  key: const ValueKey('breeze-mix-retry'),
                  icon: Icons.refresh_rounded,
                  label: MixStrings.of(context).retry,
                  onTap: onRetry!,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A small grey pill with an icon and a label (the label shortens on a
/// narrow screen instead of overflowing).
class _MixPill extends StatelessWidget {
  const _MixPill({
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
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: OngakuPressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: colorScheme.onSurface.withValues(alpha: 0.07),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: colorScheme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: colorScheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
