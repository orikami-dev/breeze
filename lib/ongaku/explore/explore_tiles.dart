/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/tile_art.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// The six moods of the Home chips. Each opens YouTube Music's matching
/// mood page when it can be found ([keywords], matched against the English
/// "Moods & genres" titles), otherwise a playlist search ([query]).
class OndeaMood {
  const OndeaMood(this.key, this.icon, this.colors, this.keywords, this.query);

  final String key;
  final IconData icon;
  final List<Color> colors;
  final List<String> keywords;
  final String query;
}

const ondeaMoods = [
  OndeaMood(
    'energy',
    Icons.bolt_rounded,
    [Color(0xFFFF8A00), Color(0xFFE52E71)],
    ['energ', 'feel good', 'boost'],
    'energy boost hits',
  ),
  OndeaMood(
    'relax',
    Icons.spa_rounded,
    [Color(0xFF43C6AC), Color(0xFF191654)],
    ['chill', 'relax', 'calm'],
    'chill relax music',
  ),
  OndeaMood(
    'focus',
    Icons.center_focus_strong_rounded,
    [Color(0xFF4776E6), Color(0xFF8E54E9)],
    ['focus', 'study', 'concentrat'],
    'focus music study',
  ),
  OndeaMood(
    'workout',
    Icons.fitness_center_rounded,
    [Color(0xFFF7971E), Color(0xFFD31027)],
    ['workout', 'fitness', 'gym'],
    'workout gym hits',
  ),
  OndeaMood(
    'party',
    Icons.celebration_rounded,
    [Color(0xFFDA22FF), Color(0xFF9733EE)],
    ['party', 'dance'],
    'party hits dance',
  ),
  OndeaMood(
    'commute',
    Icons.directions_car_rounded,
    [Color(0xFF11998E), Color(0xFF38EF7D)],
    ['commute', 'road', 'drive', 'driving'],
    'road trip songs',
  ),
];

OndeaMood? ondeaMoodByKey(String key) =>
    ondeaMoods.where((m) => m.key == key).firstOrNull;

/// The YouTube Music category matching [mood], from its English titles.
ExploreCategory? matchMoodCategory(
  OndeaMood mood,
  List<ExploreCategory> categories,
) {
  for (final keyword in mood.keywords) {
    for (final category in categories) {
      if (category.title.toLowerCase().contains(keyword)) return category;
    }
  }
  return null;
}

/// Genres shown while YouTube Music's own list is not there (first start
/// without a connection): each opens a playlist search.
class OndeaGenre {
  const OndeaGenre(this.key, this.icon, this.colors, this.query);

  final String key;

  /// Breeze 3.3: on the tiles of the TV and the car (scripts/
  /// make_auto_art.py reads it); the phone's have a picture instead.
  final IconData icon;
  final List<Color> colors;
  final String query;
}

const ondeaGenres = [
  OndeaGenre('pop', Icons.star_rounded, [
    Color(0xFFFF5F6D),
    Color(0xFFFFC371),
  ], 'pop hits'),
  OndeaGenre('hiphop', Icons.headphones_rounded, [
    Color(0xFF232526),
    Color(0xFF6A3093),
  ], 'hip hop hits'),
  OndeaGenre('rapfr', Icons.mic_rounded, [
    Color(0xFF1D2B64),
    Color(0xFFF8CDDA),
  ], 'rap français'),
  OndeaGenre('electro', Icons.graphic_eq_rounded, [
    Color(0xFF00C6FF),
    Color(0xFF0072FF),
  ], 'electronic'),
  OndeaGenre('rock', Icons.electric_bolt_rounded, [
    Color(0xFF8E0E00),
    Color(0xFF1F1C18),
  ], 'rock classics'),
  OndeaGenre('rnb', Icons.favorite_rounded, [
    Color(0xFF6A3093),
    Color(0xFFA044FF),
  ], 'r&b soul'),
  OndeaGenre('chanson', Icons.music_note_rounded, [
    Color(0xFF2193B0),
    Color(0xFF6DD5ED),
  ], 'variété française'),
  OndeaGenre('jazz', Icons.nightlife_rounded, [
    Color(0xFFB79891),
    Color(0xFF3E2723),
  ], 'jazz essentials'),
  OndeaGenre('classical', Icons.piano_rounded, [
    Color(0xFF606C88),
    Color(0xFF3F4C6B),
  ], 'classical music'),
  OndeaGenre('lofi', Icons.coffee_rounded, [
    Color(0xFF8360C3),
    Color(0xFF2EBF91),
  ], 'lofi beats'),
  OndeaGenre('latin', Icons.wb_sunny_rounded, [
    Color(0xFFF83600),
    Color(0xFFF9D423),
  ], 'latin hits'),
  OndeaGenre('kpop', Icons.auto_awesome_rounded, [
    Color(0xFFFC5C7D),
    Color(0xFF6A82FB),
  ], 'kpop hits'),
  OndeaGenre('afro', Icons.surround_sound_rounded, [
    Color(0xFFE65C00),
    Color(0xFFF9D423),
  ], 'afrobeats'),
  OndeaGenre('reggae', Icons.waves_rounded, [
    Color(0xFF136A8A),
    Color(0xFF267871),
  ], 'reggae'),
  OndeaGenre('metal', Icons.whatshot_rounded, [
    Color(0xFF000000),
    Color(0xFF434343),
  ], 'metal'),
  OndeaGenre('sleep', Icons.bedtime_rounded, [
    Color(0xFF0F2027),
    Color(0xFF2C5364),
  ], 'sleep music'),
];

/// A two-colour gradient from YouTube Music's single stripe colour: the
/// colour itself, then a deeper, slightly turned shade of it.
List<Color> gradientForColor(int? argb, {int seed = 0}) {
  final base = argb == null
      ? HSLColor.fromAHSL(1, (seed * 47) % 360.0, 0.62, 0.52)
      : HSLColor.fromColor(Color(argb | 0xFF000000));
  final lightness = base.lightness.clamp(0.36, 0.6);
  final saturation = base.saturation.clamp(0.45, 0.85);
  final start = base.withLightness(lightness).withSaturation(saturation);
  final end = start
      .withHue((start.hue + 28) % 360)
      .withLightness((lightness - 0.18).clamp(0.16, 0.5));
  return [start.toColor(), end.toColor()];
}

/// The title of a genre or mood tile: bold white, with a faint shadow
/// that only shows on a picture.
const breezeTileTitleStyle = TextStyle(
  fontFamily: 'Inter',
  color: Colors.white,
  fontSize: 17,
  height: 1.15,
  fontWeight: FontWeight.w800,
  letterSpacing: -0.3,
  shadows: [Shadow(color: Color(0x40000000), blurRadius: 6)],
);

/// A large coloured tile of a genre or a mood: a diagonal gradient, rounded
/// corners, the name in bold white and a soft disc in the corner.
class OndeaGradientTile extends StatelessWidget {
  const OndeaGradientTile({
    super.key,
    required this.title,
    required this.colors,
    this.icon,
    this.subtitle,
    this.onTap,
    this.radius = 18,
    this.art,
    this.artLayout,
  });

  final String title;
  final String? subtitle;
  final List<Color> colors;
  final IconData? icon;
  final VoidCallback? onTap;
  final double radius;

  /// Breeze 2.3: where the tile's picture comes from (none: the gradient
  /// and its soft disc only).
  final TileArtRequest? art;
  final TileArtLayout? artLayout;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: OngakuPressable(
        onTap: onTap,
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(radius),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final h = constraints.maxHeight;
                // The soft disc and the icon: only while there is no
                // picture.
                final motif = Stack(
                  children: [
                    Positioned(
                      right: -h * 0.28,
                      bottom: -h * 0.38,
                      child: Container(
                        width: h * 1.05,
                        height: h * 1.05,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.13),
                        ),
                      ),
                    ),
                    if (icon != null)
                      Positioned(
                        right: 12,
                        bottom: 10,
                        child: Icon(
                          icon,
                          size: (h * 0.36).clamp(20.0, 44.0),
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                  ],
                );
                return Stack(
                  children: [
                    Positioned.fill(
                      child: BreezeTileArtBackground(
                        request: art,
                        tint: colors.first,
                        layout: artLayout,
                        fallback: motif,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: breezeTileTitleStyle,
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.82),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A grid of tiles with 2 columns on phones and more on wide screens.
class OndeaTileGrid extends StatelessWidget {
  const OndeaTileGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.aspectRatio = 1.75,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - margin * 2;
        final columns = (width / 170).floor().clamp(2, 6);
        // Larger system text makes the tiles taller instead of cutting it.
        final textScale = MediaQuery.textScalerOf(context)
            .scale(1)
            .clamp(1.0, 1.8);
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: itemCount,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: aspectRatio / textScale,
            ),
            itemBuilder: itemBuilder,
          ),
        );
      },
    );
  }
}
