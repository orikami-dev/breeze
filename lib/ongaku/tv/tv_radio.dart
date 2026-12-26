/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.3: Radios on a TV, an entry of the rail like the tab of the
/// car: the favourite stations, the last ones played, the genres, the most
/// played ones of the country and of the world. OK plays a station, OK
/// held offers its actions. The same directory, favourites and country as
/// the phone's page (radio_page.dart).
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart' show gradientForColor;
import 'package:musify/ongaku/l10n/auto_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_genres.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart';
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_grid.dart';
import 'package:musify/ongaku/tv/tv_lists.dart';
import 'package:musify/ongaku/tv/tv_motion.dart' show BreezePageRoute;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/services/common_services.dart'
    show isRadioStationLiked, userLikedRadioStations;
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// The words of the car's Radios tab, in the page's language.
AutoStrings _auto(BuildContext context) => AutoStrings.forLanguage(
  Localizations.maybeLocaleOf(context)?.languageCode ?? 'en',
);

class BreezeTvRadioPage extends StatefulWidget {
  const BreezeTvRadioPage({super.key});

  @override
  State<BreezeTvRadioPage> createState() => _BreezeTvRadioPageState();
}

class _BreezeTvRadioPageState extends State<BreezeTvRadioPage> {
  String? _country;

  /// Null while they load.
  List<WorldStation>? _countryStations;
  List<WorldStation>? _topStations;
  bool _unreachable = false;

  /// An answer of an older load (another country since) is dropped.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
    ondeaRadioCountry.addListener(_reload);
    offlineMode.addListener(_reload);
    unawaited(resolveFavorites());
  }

  @override
  void dispose() {
    ondeaRadioCountry.removeListener(_reload);
    offlineMode.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  void _load() {
    final generation = ++_generation;
    final country = _country = effectiveRadioCountry();
    _unreachable = offlineMode.value;
    _countryStations = _topStations = null;
    if (_unreachable) return;
    final client = RadioBrowserClient.shared;
    void ask(
      Future<List<WorldStation>> request,
      void Function(List<WorldStation> stations) keep,
    ) => unawaited(() async {
      var stations = const <WorldStation>[];
      var failed = false;
      try {
        stations = await request;
      } catch (_) {
        failed = true;
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        if (failed) _unreachable = true;
        keep(stations);
      });
    }());
    if (country == null) {
      _countryStations = const [];
    } else {
      ask(client.byCountry(country, limit: 30), (s) => _countryStations = s);
    }
    ask(client.top(limit: 30), (s) => _topStations = s);
  }

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final auto = _auto(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          userLikedRadioStations,
          ondeaRadioRecents,
        ]),
        builder: (context, _) => BreezeTvPage(
          children: [
            BreezeTvTitle(auto.radios),
            breezeTvStationShelf(
              context,
              key: const ValueKey('breeze-tv-radio-favorites'),
              title: auto.favouriteStations,
              stations: favoriteStations(),
            ),
            breezeTvStationShelf(
              context,
              key: const ValueKey('breeze-tv-radio-recents'),
              title: strings.recentlyPlayed,
              stations: recentStations(),
            ),
            if (_unreachable) ...[
              BreezeTvMessage(
                strings.directoryUnreachable,
                action: offlineMode.value ? null : strings.retry,
                onAction: _reload,
              ),
              breezeTvStationShelf(
                context,
                key: const ValueKey('breeze-tv-radio-built-in'),
                title: strings.builtInStations,
                stations: builtInStations(),
              ),
            ] else ...[
              _genres(context),
              breezeTvStationShelf(
                context,
                key: const ValueKey('breeze-tv-radio-country'),
                title: _countryTitle(strings),
                stations: _countryStations ?? const [],
              ),
              _countryButton(context),
              breezeTvStationShelf(
                context,
                key: const ValueKey('breeze-tv-radio-top'),
                title: strings.topWorld,
                stations: _topStations ?? const [],
              ),
            ],
            BreezeTvHint(TvStrings.of(context).remoteHint),
          ],
        ),
      ),
    );
  }

  String _countryTitle(SourcesStrings strings) {
    final country = _country;
    final name = _countryStations
        ?.where((s) => s.countryCode == country)
        .map((s) => s.country)
        .nonNulls
        .firstOrNull;
    return strings.popularIn(name ?? country ?? '');
  }

  Widget _genres(BuildContext context) {
    final strings = SourcesStrings.of(context);
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-radio-genres'),
      title: strings.genres,
      itemCount: radioGenres.length,
      itemWidth: TvMetrics.wideCard,
      height: BreezeTvCard.shelfHeight(
        context,
        width: TvMetrics.wideCard,
        aspectRatio: 2,
      ),
      itemBuilder: (context, index) {
        final genre = radioGenres[index];
        final label = strings.genre(genre.tag);
        return BreezeTvCard(
          width: TvMetrics.wideCard,
          aspectRatio: 2,
          artwork: BreezeTvTileArt(
            colors: [genre.from, genre.to],
            icon: Icons.radio_rounded,
            label: label,
          ),
          title: label,
          onTap: () => _open(
            BreezeTvStationsPage(
              title: label,
              load: () =>
                  RadioBrowserClient.shared.byTag(genre.tag, limit: 100),
            ),
          ),
        );
      },
    );
  }

  Widget _countryButton(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      TvMetrics.pageStart,
      4,
      TvMetrics.pageEnd,
      8,
    ),
    child: BreezeTvRow.custom(
      key: const ValueKey('breeze-tv-radio-country-row'),
      itemCount: 1,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: BreezeTvRowItem(
          index: 0,
          child: BreezeTvButton(
            key: const ValueKey('breeze-tv-radio-choose-country'),
            icon: Icons.public_rounded,
            label: SourcesStrings.of(context).chooseCountry,
            onTap: () => _open(const BreezeTvCountryPage()),
          ),
        ),
      ),
    ),
  );

  void _open(Widget page) => unawaited(
    Navigator.of(context).push(BreezePageRoute<void>(builder: (_) => page)),
  );
}

/// A shelf of stations: OK plays, OK held gives the actions.
Widget breezeTvStationShelf(
  BuildContext context, {
  Key? key,
  required String title,
  required List<WorldStation> stations,
}) => BreezeTvRow.shelf(
  key: key,
  title: title,
  itemCount: stations.length,
  itemWidth: TvMetrics.card,
  height: BreezeTvCard.shelfHeight(context),
  itemBuilder: (context, index) {
    final station = stations[index];
    return BreezeTvCard(
      artwork: _stationArt(station),
      title: station.name,
      subtitle: stationSubtitle(station, fallback: _auto(context).radioStation),
      onTap: () => playStation(context, station),
      onMenu: () => _showStationActions(context, station),
    );
  },
);

/// The logo; without one, a tile with the name on it (under a card, the
/// name shows only when the remote is on it).
Widget _stationArt(WorldStation station) => StationLogo(
  station: station,
  radius: 0,
  fallback: BreezeTvTileArt(
    colors: stationColors(station),
    icon: Icons.radio_rounded,
    label: station.name,
  ),
);

void _showStationActions(BuildContext context, WorldStation station) {
  final strings = SourcesStrings.of(context);
  final liked = isRadioStationLiked(station.id);
  unawaited(
    showBreezeTvActions(
      context,
      title: station.name,
      subtitle: stationSubtitle(station),
      artwork: _stationArt(station),
      actions: [
        BreezeTvAction(
          id: 'play',
          icon: Icons.play_arrow_rounded,
          label: strings.listen,
          run: () => playStation(context, station),
        ),
        BreezeTvAction(
          id: 'like',
          icon: liked ? Icons.star_rounded : Icons.star_border_rounded,
          label: liked ? strings.removeFavorite : strings.addFavorite,
          run: () => toggleFavoriteStation(station),
        ),
      ],
    ),
  );
}

/// The stations of a genre, in lines of cards.
class BreezeTvStationsPage extends StatefulWidget {
  const BreezeTvStationsPage({
    super.key,
    required this.title,
    required this.load,
  });

  final String title;
  final Future<List<WorldStation>> Function() load;

  @override
  State<BreezeTvStationsPage> createState() => _BreezeTvStationsPageState();
}

class _BreezeTvStationsPageState extends State<BreezeTvStationsPage> {
  late Future<List<WorldStation>> _stations = widget.load();

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    return FutureBuilder<List<WorldStation>>(
      future: _stations,
      builder: (context, snapshot) {
        final busy = snapshot.connectionState != ConnectionState.done;
        final stations = snapshot.data ?? const <WorldStation>[];
        return BreezeTvGridView(
          title: widget.title,
          sections: [
            BreezeTvGridSection(
              items: [
                for (final station in stations)
                  BreezeTvGridItem(
                    artwork: _stationArt(station),
                    title: station.name,
                    subtitle: stationSubtitle(station),
                    onTap: () => playStation(context, station),
                    onMenu: (context) => _showStationActions(context, station),
                  ),
              ],
            ),
          ],
          message: busy
              ? TvStrings.of(context).loading
              : snapshot.hasError
              ? NavigationStrings.of(context).loadFailed
              : stations.isEmpty
              ? strings.noStations
              : null,
          busy: busy,
          onRetry: snapshot.hasError && !busy
              ? () => setState(() => _stations = widget.load())
              : null,
        );
      },
    );
  }
}

/// The country whose radios are shown: the TV's own, or any other of the
/// directory, the ones with the most stations first.
class BreezeTvCountryPage extends StatefulWidget {
  const BreezeTvCountryPage({super.key});

  @override
  State<BreezeTvCountryPage> createState() => _BreezeTvCountryPageState();
}

class _BreezeTvCountryPageState extends State<BreezeTvCountryPage> {
  late Future<List<RadioCountry>> _countries = _load();

  Future<List<RadioCountry>> _load() async =>
      [...await RadioBrowserClient.shared.countries()]
        ..sort((a, b) => b.stationCount.compareTo(a.stationCount));

  Future<void> _pick(String? code) async {
    await setRadioCountry(code);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final chosen = ondeaRadioCountry.value;
    final own = deviceCountryCode();
    return FutureBuilder<List<RadioCountry>>(
      future: _countries,
      builder: (context, snapshot) {
        final busy = snapshot.connectionState != ConnectionState.done;
        final countries = snapshot.data ?? const <RadioCountry>[];
        return BreezeTvGridView(
          title: strings.chooseCountry,
          sections: [
            BreezeTvGridSection(
              items: [
                BreezeTvGridItem(
                  artwork: breezeTvIconArt(context, Icons.tv_rounded),
                  title: TvStrings.of(context).tvCountry,
                  subtitle: chosen == null ? TvStrings.of(context).chosen : own,
                  onTap: () => _pick(null),
                ),
                for (final (index, country) in countries.indexed)
                  BreezeTvGridItem(
                    artwork: BreezeTvTileArt(
                      colors: gradientForColor(null, seed: index),
                      icon: Icons.public_rounded,
                      badge: country.code,
                    ),
                    title: country.name,
                    subtitle: chosen == country.code
                        ? TvStrings.of(context).chosen
                        : strings.stationCount(country.stationCount),
                    onTap: () => _pick(country.code),
                  ),
              ],
            ),
          ],
          message: busy
              ? TvStrings.of(context).loading
              : snapshot.hasError
              ? NavigationStrings.of(context).loadFailed
              : null,
          busy: busy,
          onRetry: snapshot.hasError && !busy
              ? () => setState(() => _countries = _load())
              : null,
        );
      },
    );
  }
}
