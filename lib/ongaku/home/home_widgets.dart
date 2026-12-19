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
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/explore/explore_widgets.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/reco_strings.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/ongaku/reco/taste_actions.dart';
import 'package:musify/ongaku/tv/tv_collections.dart' show BreezeTvMixPage;
import 'package:musify/ongaku/tv/tv_widgets.dart' show BreezeTvSwitch;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/widgets/song_bar.dart';

/// The greeting of the hour: Bonjour, Bon après-midi, Bonsoir.
String greetingFor(DateTime time, NavigationStrings strings) {
  final hour = time.hour;
  if (hour >= 5 && hour < 12) return strings.greetingMorning;
  if (hour >= 12 && hour < 18) return strings.greetingAfternoon;
  return strings.greetingEvening;
}

/// Colours of the daily mixes, one pair per mix number.
const _mixColors = [
  [Color(0xFFFF5F6D), Color(0xFF8E2DE2)],
  [Color(0xFF00C9A7), Color(0xFF2C73D2)],
  [Color(0xFFFFB347), Color(0xFFE94E77)],
  [Color(0xFF7F7FD5), Color(0xFF86A8E7)],
];

List<Color> mixColors(int number) =>
    _mixColors[(number - 1).clamp(0, 999) % _mixColors.length];

/// A section title with an optional small round button on its right.
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.title,
    this.onTap,
    this.action,
    this.actionTooltip,
    this.onAction,
  });

  final String title;
  final VoidCallback? onTap;
  final IconData? action;
  final String? actionTooltip;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Row(
      children: [
        Expanded(
          child: OngakuSectionTitle(
            title: title,
            onTap: onTap,
            shrinkToFit: true,
          ),
        ),
        if (action != null)
          Padding(
            padding: EdgeInsets.only(right: margin - 6, top: 14),
            child: IconButton(
              tooltip: actionTooltip,
              onPressed: onAction,
              icon: Icon(action, size: 22, color: colorScheme.primary),
            ),
          ),
      ],
    );
  }
}

/// The mood chips under the title (Énergie, Détente...).
class MoodChipsRow extends StatelessWidget {
  const MoodChipsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final margin = ongakuPageMargin(context);
    return SizedBox(
      height: 40 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: margin),
        itemCount: ondeaMoods.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final mood = ondeaMoods[index];
          return OndeaPillButton(
            key: ValueKey('ondea-mood-${mood.key}'),
            label: strings.mood(mood.key),
            icon: mood.icon,
            colors: mood.colors,
            onTap: () => context.push('/home/mood/${mood.key}'),
          );
        },
      ),
    );
  }
}

/// A daily mix: four covers of its songs, the mix colour rising from the
/// bottom with its name.
class MixCover extends StatelessWidget {
  const MixCover({super.key, required this.mix});

  final HomeMix mix;

  @override
  Widget build(BuildContext context) {
    final colors = mixColors(mix.number);
    final images = [
      for (final song in mix.songs)
        if ((song['image']?.toString() ?? '').isNotEmpty)
          song['image'] as String,
    ].take(4).toList();
    final strings = NavigationStrings.of(context);
    // Ondéa: the weekly discoveries' cover says so, without a number.
    final discoveries = mix.id == discoveriesListId;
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
        if (images.length >= 4)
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
        Positioned(
          left: 10,
          right: 10,
          bottom: 8,
          child: Text(
            (discoveries ? RecoStrings.of(context).discovery : strings.mix)
                .toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: const TextStyle(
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
          top: 6,
          child: discoveries
              ? Icon(
                  Icons.auto_awesome_rounded,
                  size: 28,
                  color: Colors.white.withValues(alpha: 0.92),
                  shadows: const [
                    Shadow(color: Color(0x55000000), blurRadius: 10),
                  ],
                )
              : Text(
                  '${mix.number}',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: Colors.white.withValues(alpha: 0.92),
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    shadows: const [
                      Shadow(color: Color(0x55000000), blurRadius: 10),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// The "Mix aléatoire" card that starts the shuffle mix at once.
class ShuffleMixCover extends StatelessWidget {
  const ShuffleMixCover({super.key});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final hsl = HSLColor.fromColor(primary);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            primary,
            hsl
                .withHue((hsl.hue + 40) % 360)
                .withLightness((hsl.lightness * 0.7).clamp(0.15, 0.6))
                .toColor(),
          ],
        ),
      ),
      child: const Center(
        child: Icon(Icons.shuffle_rounded, color: Colors.white, size: 46),
      ),
    );
  }
}

/// A list of songs from Home (a daily mix, "Parce que tu as écouté"): a
/// coloured header, Lecture and Aléatoire, then the songs.
class OndeaSongListPage extends StatelessWidget {
  const OndeaSongListPage({
    super.key,
    required this.title,
    required this.songs,
    required this.colors,
    this.subtitle,
    this.cover,
    this.footer,
    this.onSongLongPress,
    this.actions,
  });

  final String title;
  final String? subtitle;
  final List<Map<String, dynamic>> songs;
  final List<Color> colors;
  final Widget? cover;

  /// Under the songs (Breeze 2.1: loading, credits of a catalogue).
  final Widget? footer;

  /// A long press on a song; the taste actions by default.
  final void Function(BuildContext context, Map song)? onSongLongPress;

  /// Under Lecture and Aléatoire (Breeze 2.1: a song mix's queue and save
  /// buttons).
  final Widget? actions;

  @override
  Widget build(BuildContext context) => BreezeTvSwitch(
    // Breeze 3.1: on a TV, the page of songs made for the remote.
    tv: (_) => BreezeTvMixPage(
      title: title,
      subtitle: subtitle,
      songs: songs,
      colors: colors,
      cover: cover,
    ),
    child: Builder(builder: _phone),
  );

  Widget _phone(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    final background = Theme.of(context).scaffoldBackgroundColor;
    final coverSize = (MediaQuery.sizeOf(context).width * 0.5).clamp(
      140.0,
      240.0,
    );
    final playlist = {'title': title, 'list': songs};

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [colors.first.withValues(alpha: 0.55), background],
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin, top + 6, margin, 12),
                child: Column(
                  children: [
                    const OngakuBackButton(),
                    if (cover != null)
                      SizedBox.square(
                        dimension: coverSize,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ClipRSuperellipse(
                            borderRadius: BorderRadius.circular(16),
                            child: cover,
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: colorScheme.onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      ),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          subtitle!,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                            fontSize: 14,
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _BigButton(
                            icon: Icons.play_arrow_rounded,
                            label: strings.play,
                            onTap: () => ondeaPlaySongs(context, songs),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _BigButton(
                            icon: Icons.shuffle_rounded,
                            label: strings.shuffle,
                            onTap: () =>
                                ondeaPlaySongs(context, songs, shuffle: true),
                          ),
                        ),
                      ],
                    ),
                    if (actions != null) ...[
                      const SizedBox(height: 12),
                      actions!,
                    ],
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            sliver: SliverList.builder(
              itemCount: songs.length,
              // Ondéa: a long press offers "Moins comme ça" and "Ne plus
              // recommander cet artiste" (lib/ongaku/reco/).
              itemBuilder: (context, index) => GestureDetector(
                onLongPress: () => (onSongLongPress ?? showOndeaTasteActions)(
                  context,
                  songs[index],
                ),
                child: SongBar(
                  songs[index],
                  true,
                  onPlay: () => audioHandler.playPlaylistSong(
                    playlist: playlist,
                    songIndex: index,
                  ),
                ),
              ),
            ),
          ),
          if (footer != null) SliverToBoxAdapter(child: footer),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const OndeaBottomInset(),
        ],
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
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
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: colorScheme.onSurface.withValues(alpha: 0.08),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: colorScheme.primary, size: 24),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: colorScheme.primary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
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
