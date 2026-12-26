/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_genres.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/radio/radio_page.dart';
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_station_page.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_motion.dart' show BreezePageRoute;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations;
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/artwork_provider.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Plays [station], with a toast when the stream cannot be opened.
Future<void> playStation(BuildContext context, WorldStation station) async {
  final strings = SourcesStrings.of(context);
  final ok = await playWorldStation(
    station,
    subtitle: stationSubtitle(station, fallback: strings.radioStation),
  );
  if (!ok && context.mounted) showToast(context, strings.playFailed);
}

/// Opens the station's page above the current tab.
Future<void> openStationPage(BuildContext context, WorldStation station) {
  return Navigator.of(context).push(
    BreezePageRoute<void>(
      builder: (_) => OndeaRadioStationPage(station: station),
    ),
  );
}

/// Opens the radio page above the current tab (or [path] when the router
/// has the radio routes there, see `ondeaRadioRoutes`).
void openRadioPage(BuildContext context, {String? path}) {
  if (path != null) {
    context.push(path);
    return;
  }
  Navigator.of(context)
      .push(BreezePageRoute<void>(builder: (_) => const OndeaRadioPage()));
}

/// The station's logo on a white square (logos are drawn for white), or
/// its genre's colours with a radio icon when it has none.
class StationLogo extends StatelessWidget {
  const StationLogo({
    super.key,
    required this.station,
    this.radius = 10,
    this.fallback,
  });

  final WorldStation station;
  final double radius;

  /// Breeze 3.3: instead of the plain tile when the station has no logo.
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final favicon = station.favicon;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest.shortestSide;
          final fallback =
              this.fallback ?? _LogoFallback(station: station, size: size);
          if (favicon == null) return fallback;
          return ColoredBox(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(size * 0.1),
              child: Image(
                image: ArtworkProvider.get(favicon),
                fit: BoxFit.contain,
                width: double.infinity,
                height: double.infinity,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The gradient of a station without a logo: its genre's.
List<Color> stationColors(WorldStation station) {
  final genre = station.tags
      .map(radioGenreByTag)
      .whereType<RadioGenre>()
      .firstOrNull;
  return genre == null
      ? const [Color(0xFF5E5CE6), Color(0xFFBF5AF2)]
      : [genre.from, genre.to];
}

class _LogoFallback extends StatelessWidget {
  const _LogoFallback({required this.station, required this.size});

  final WorldStation station;
  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: stationColors(station),
        ),
      ),
      child: Center(
        child: Icon(
          FluentIcons.live_24_regular,
          size: (size * 0.42).clamp(14, 64),
          color: Colors.white.withValues(alpha: 0.9),
        ),
      ),
    );
  }
}

/// What is playing, for the "playing" marks on stations. Tests, where the
/// player does not exist, replace it.
@visibleForTesting
Stream<MediaItem?> Function() nowPlayingStream = () => audioHandler.mediaItem;

/// True while [stationId] is the stream playing.
class _PlayingBuilder extends StatelessWidget {
  const _PlayingBuilder({required this.stationId, required this.builder});

  final String stationId;
  final Widget Function(BuildContext context, bool playing) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: nowPlayingStream(),
      builder: (context, snapshot) =>
          builder(context, snapshot.data?.id == stationId),
    );
  }
}

/// Star toggling a station in the favourites.
class StationFavoriteButton extends StatelessWidget {
  const StationFavoriteButton({
    super.key,
    required this.station,
    this.size = 22,
  });

  final WorldStation station;
  final double size;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<List<String>>(
      valueListenable: userLikedRadioStations,
      builder: (context, liked, _) {
        final isFavorite = liked.contains(station.id);
        return IconButton(
          tooltip: isFavorite ? strings.removeFavorite : strings.addFavorite,
          onPressed: () => toggleFavoriteStation(station),
          icon: AnimatedSwitcher(
            duration: OngakuMotion.quick,
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              isFavorite
                  ? FluentIcons.star_24_filled
                  : FluentIcons.star_24_regular,
              key: ValueKey(isFavorite),
              size: size,
              color: isFavorite
                  ? colorScheme.primary
                  : colorScheme.onSurface.withValues(alpha: 0.45),
            ),
          ),
        );
      },
    );
  }
}

/// A station in a list: logo, name, genre and country, favourite star and
/// a button to its page. A tap plays it.
class StationRow extends StatelessWidget {
  const StationRow({super.key, required this.station, this.onTap});

  final WorldStation station;

  /// Defaults to playing the station.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final flag = station.countryCode == null
        ? ''
        : '${countryFlag(station.countryCode!)} ';
    final subtitle = [
      if (station.genre != null) station.genre!,
      if (station.country != null) station.country!,
      if (station.bitrate > 0) strings.kbps(station.bitrate),
    ].join(' · ');

    return _PlayingBuilder(
      stationId: station.id,
      builder: (context, playing) => Semantics(
        button: true,
        selected: playing,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap ?? () => playStation(context, station),
          onLongPress: () => openStationPage(context, station),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 52,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      StationLogo(station: station, radius: 8),
                      if (playing)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            FluentIcons.cellular_data_1_24_filled,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        station.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: playing
                              ? colorScheme.primary
                              : colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$flag${subtitle.isEmpty ? strings.radioStation : subtitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.onSurface.withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ),
                ),
                StationFavoriteButton(station: station),
                IconButton(
                  tooltip: strings.stationInfo,
                  onPressed: () => openStationPage(context, station),
                  icon: Icon(
                    FluentIcons.info_24_regular,
                    size: 22,
                    color: colorScheme.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A station on a shelf: square logo, name, genre. A tap plays it, a long
/// press opens its page.
class StationTile extends StatelessWidget {
  const StationTile({super.key, required this.station});

  final WorldStation station;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    return GestureDetector(
      onLongPress: () => openStationPage(context, station),
      child: OngakuSquareTile(
        artwork: _PlayingBuilder(
          stationId: station.id,
          builder: (context, playing) => Stack(
            fit: StackFit.expand,
            children: [
              StationLogo(station: station, radius: 0),
              if (playing)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: Icon(
                      FluentIcons.cellular_data_1_24_filled,
                      size: 16,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        title: station.name,
        subtitle: station.genre ?? station.country ?? strings.radioStation,
        onTap: () => playStation(context, station),
      ),
    );
  }
}

/// Height of a shelf of [StationTile]s, following the text size.
double stationShelfHeight(BuildContext context, double itemWidth) {
  final scaler = MediaQuery.textScalerOf(context);
  return itemWidth + 8 + scaler.scale(14) * 1.4 + scaler.scale(13) * 1.4 + 6;
}

/// Width of a [StationTile] on a shelf (2.3 per phone screen, like Home).
double stationTileWidth(BuildContext context) =>
    ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);

/// A horizontal shelf of stations under a section title.
class StationShelf extends StatelessWidget {
  const StationShelf({
    super.key,
    required this.title,
    required this.stations,
    this.onSeeAll,
  });

  final String title;
  final List<WorldStation> stations;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final width = stationTileWidth(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OngakuSectionTitle(title: title, onTap: onSeeAll),
        OngakuShelf(
          height: stationShelfHeight(context, width),
          itemWidth: width,
          itemCount: stations.length,
          itemBuilder: (context, i) => StationTile(station: stations[i]),
        ),
      ],
    );
  }
}

/// Explorer shelf: the most played stations of the user's country (the
/// phone's, or the one chosen on the radio page), and "See All" to the
/// radio page. Built-in stations without network; nothing at all offline.
///
/// [seeAllPath]: route of the radio page when the router has
/// `ondeaRadioRoutes` under the current tab (e.g. `/explore/radio`);
/// otherwise the page is pushed directly.
class OndeaRadioShelf extends StatefulWidget {
  const OndeaRadioShelf({super.key, this.seeAllPath, this.limit = 16});

  final String? seeAllPath;
  final int limit;

  @override
  State<OndeaRadioShelf> createState() => _OndeaRadioShelfState();
}

class _OndeaRadioShelfState extends State<OndeaRadioShelf> {
  late Future<List<WorldStation>> _stations;
  String? _country;

  @override
  void initState() {
    super.initState();
    ondeaRadioCountry.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    ondeaRadioCountry.removeListener(_reload);
    super.dispose();
  }

  void _reload() => setState(_load);

  void _load() {
    _country = effectiveRadioCountry();
    final country = _country;
    final client = RadioBrowserClient.shared;
    _stations = _fetch(client, country);
  }

  Future<List<WorldStation>> _fetch(
    RadioBrowserClient client,
    String? country,
  ) async {
    try {
      if (country != null) {
        final local = await client.byCountry(country, limit: widget.limit);
        if (local.isNotEmpty) return local;
      }
      return await client.top(limit: widget.limit);
    } on RadioBrowserException {
      return builtInStations();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: offlineMode,
      builder: (context, offline, _) {
        if (offline) return const SizedBox.shrink();
        return FutureBuilder<List<WorldStation>>(
          future: _stations,
          builder: (context, snapshot) {
            final width = stationTileWidth(context);
            final stations = snapshot.data;
            final title = _country == null
                ? strings.topWorld
                : strings.popularNearYou;
            if (stations == null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OngakuSectionTitle(title: title),
                  SizedBox(height: stationShelfHeight(context, width)),
                ],
              );
            }
            if (stations.isEmpty) return const SizedBox.shrink();
            return StationShelf(
              title: title,
              stations: stations.take(widget.limit).toList(),
              onSeeAll: () => openRadioPage(context, path: widget.seeAllPath),
            );
          },
        );
      },
    );
  }
}

/// Genre chips; [selected] is a directory tag.
class RadioGenreChips extends StatelessWidget {
  const RadioGenreChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final margin = ongakuPageMargin(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: margin),
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          for (final genre in radioGenres)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OndeaPill(
                label: strings.genre(genre.tag),
                selected: genre.tag == selected,
                onTap: () => onSelected(genre.tag),
              ),
            ),
        ],
      ),
    );
  }
}

/// A rounded pill, filled with the accent when selected. Used for genres
/// and for the search filters.
class OndeaPill extends StatelessWidget {
  const OndeaPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = selected ? colorScheme.onPrimary : colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: OngakuPressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          curve: OngakuMotion.curve,
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
