/*
 *     Ondéa — an Apple Music style edition of Musify.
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
import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart';
import 'package:musify/ongaku/search/search_field.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations;
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Radios of the world: search, favourites, recently played, the most
/// played stations of the user's country, genres and the world's top.
/// Without the directory (offline, or no server answering), the stations
/// built into the app.
class OndeaRadioPage extends StatefulWidget {
  const OndeaRadioPage({super.key, this.initialGenre = 'pop'});

  /// Directory tag of the genre selected first.
  final String initialGenre;

  @override
  State<OndeaRadioPage> createState() => _OndeaRadioPageState();
}

class _OndeaRadioPageState extends State<OndeaRadioPage> {
  final _client = RadioBrowserClient.shared;
  final _search = TextEditingController();
  final _searching = ValueNotifier(false);
  Timer? _debounce;
  String _query = '';
  Future<List<WorldStation>>? _results;

  String? _country;
  late String _genre = widget.initialGenre;
  late Future<List<WorldStation>> _countryStations;
  late Future<List<WorldStation>> _genreStations;
  late Future<List<WorldStation>> _topStations;
  bool _unreachable = false;

  @override
  void initState() {
    super.initState();
    _load();
    ondeaRadioCountry.addListener(_onCountryChanged);
    offlineMode.addListener(_onCountryChanged);
    unawaited(resolveFavorites());
  }

  @override
  void dispose() {
    ondeaRadioCountry.removeListener(_onCountryChanged);
    offlineMode.removeListener(_onCountryChanged);
    _debounce?.cancel();
    _search.dispose();
    _searching.dispose();
    super.dispose();
  }

  void _onCountryChanged() => setState(_load);

  void _load() {
    _unreachable = false;
    _country = effectiveRadioCountry();
    final country = _country;
    _countryStations = country == null
        ? Future.value(const [])
        : _guard(_client.byCountry(country, limit: 30));
    _genreStations = _guard(_client.byTag(_genre, limit: 30));
    _topStations = _guard(_client.top(limit: 30));
  }

  /// Without the directory, sections stay empty and the built-in stations
  /// show instead.
  Future<List<WorldStation>> _guard(Future<List<WorldStation>> request) {
    if (offlineMode.value) {
      _unreachable = true;
      return Future.value(const []);
    }
    return request.catchError((Object _) {
      if (mounted && !_unreachable) setState(() => _unreachable = true);
      return <WorldStation>[];
    });
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _query = '';
        _results = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _query = query;
        _results = _searchStations(query);
      });
    });
  }

  Future<List<WorldStation>> _searchStations(String query) async {
    _searching.value = true;
    try {
      final lower = query.toLowerCase();
      bool matches(WorldStation s) =>
          s.name.toLowerCase().contains(lower) ||
          s.tags.any((t) => t.contains(lower));
      final local = [
        ...favoriteStations(),
        ...recentStations(),
        ...builtInStations(),
      ].where(matches);
      var remote = const <WorldStation>[];
      if (!offlineMode.value) {
        try {
          remote = await _client.search(query, limit: 40);
        } on RadioBrowserException {
          remote = const [];
        }
      }
      final seen = <String>{};
      return [...local, ...remote].where((s) => seen.add(s.id)).toList();
    } finally {
      if (mounted) _searching.value = false;
    }
  }

  void _selectGenre(String tag) {
    if (tag == _genre) return;
    setState(() {
      _genre = tag;
      _genreStations = _guard(_client.byTag(tag, limit: 30));
    });
  }

  void _openList(String title, Future<List<WorldStation>> Function() load) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => OndeaRadioListPage(title: title, load: load),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final margin = ongakuPageMargin(context);
    final canPop = ModalRoute.of(context)?.canPop ?? false;

    return Scaffold(
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(
              title: strings.radio,
              showBack: canPop,
              trailing: OngakuCircleButton(
                icon: FluentIcons.globe_24_regular,
                tooltip: strings.chooseCountry,
                onTap: () => showRadioCountryPicker(context),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 14, margin, 4),
            sliver: SliverToBoxAdapter(
              child: OndeaSearchField(
                controller: _search,
                hint: strings.radioSearchHint,
                loading: _searching,
                onChanged: _onQueryChanged,
                onSubmitted: _onQueryChanged,
              ),
            ),
          ),
          if (_query.isNotEmpty)
            ..._searchSlivers(context)
          else
            ..._browseSlivers(context),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 28, margin, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                strings.directoryCredit,
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }

  List<Widget> _searchSlivers(BuildContext context) {
    final strings = SourcesStrings.of(context);
    return [
      FutureBuilder<List<WorldStation>>(
        future: _results,
        builder: (context, snapshot) {
          final stations = snapshot.data;
          if (stations == null) {
            return const SliverToBoxAdapter(child: SizedBox(height: 120));
          }
          if (stations.isEmpty) {
            return SliverToBoxAdapter(child: _Message(strings.noStations));
          }
          return StationRowsSliver(stations: stations);
        },
      ),
    ];
  }

  List<Widget> _browseSlivers(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final country = _country;
    return [
      if (_unreachable)
        SliverToBoxAdapter(
          child: _UnreachableBanner(onRetry: () => setState(_load)),
        ),
      SliverToBoxAdapter(
        child: ValueListenableBuilder<List<String>>(
          valueListenable: userLikedRadioStations,
          builder: (context, liked, _) {
            final favorites = favoriteStations(liked);
            if (favorites.isEmpty) return const SizedBox.shrink();
            return StationShelf(
              title: strings.favorites,
              stations: favorites,
              onSeeAll: () =>
                  _openList(strings.favorites, () async => favoriteStations()),
            );
          },
        ),
      ),
      SliverToBoxAdapter(
        child: ValueListenableBuilder<List<String>>(
          valueListenable: ondeaRadioRecents,
          builder: (context, _, _) {
            final recents = recentStations();
            if (recents.isEmpty) return const SizedBox.shrink();
            return StationShelf(
              title: strings.recentlyPlayed,
              stations: recents,
            );
          },
        ),
      ),
      if (_unreachable)
        ..._section(
          context,
          title: strings.builtInStations,
          future: Future.value(builtInStations()),
        )
      else ...[
        if (country != null)
          SliverToBoxAdapter(
            child: _CountryShelf(
              country: country,
              stations: _countryStations,
              onSeeAll: (title) => _openList(
                title,
                () => _client.byCountry(country, limit: 150),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: OngakuSectionTitle(
            title: strings.genres,
            onTap: () => _openList(
              strings.genre(_genre),
              () => _client.byTag(_genre, limit: 150),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: RadioGenreChips(selected: _genre, onSelected: _selectGenre),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
        ..._rows(_genreStations, take: 8),
        ..._section(
          context,
          title: strings.topWorld,
          future: _topStations,
          take: 10,
          onSeeAll: () =>
              _openList(strings.topWorld, () => _client.top(limit: 150)),
        ),
      ],
    ];
  }

  List<Widget> _section(
    BuildContext context, {
    required String title,
    required Future<List<WorldStation>> future,
    int? take,
    VoidCallback? onSeeAll,
  }) => [
    SliverToBoxAdapter(
      child: OngakuSectionTitle(title: title, onTap: onSeeAll),
    ),
    ..._rows(future, take: take),
  ];

  List<Widget> _rows(Future<List<WorldStation>> future, {int? take}) => [
    FutureBuilder<List<WorldStation>>(
      future: future,
      builder: (context, snapshot) {
        final stations = snapshot.data;
        if (stations == null) {
          return const SliverToBoxAdapter(child: _RowsPlaceholder());
        }
        if (stations.isEmpty) {
          return SliverToBoxAdapter(
            child: _Message(SourcesStrings.of(context).noStations),
          );
        }
        return StationRowsSliver(
          stations: take == null ? stations : stations.take(take).toList(),
        );
      },
    ),
  ];
}

/// The most played stations of [country], titled with its flag and name.
class _CountryShelf extends StatelessWidget {
  const _CountryShelf({
    required this.country,
    required this.stations,
    required this.onSeeAll,
  });

  final String country;
  final Future<List<WorldStation>> stations;
  final ValueChanged<String> onSeeAll;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final width = stationTileWidth(context);
    return FutureBuilder<List<WorldStation>>(
      future: stations,
      builder: (context, snapshot) {
        final list = snapshot.data;
        final name = list
            ?.map((s) => s.countryCode == country ? s.country : null)
            .whereType<String>()
            .firstOrNull;
        final title = strings.popularIn(
          '${countryFlag(country)} ${name ?? country}',
        );
        if (list != null && list.isEmpty) return const SizedBox.shrink();
        return AnimatedSize(
          duration: OngakuMotion.medium,
          curve: OngakuMotion.curve,
          alignment: Alignment.topCenter,
          child: list == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OngakuSectionTitle(title: title),
                    SizedBox(height: stationShelfHeight(context, width)),
                  ],
                )
              : StationShelf(
                  title: title,
                  stations: list,
                  onSeeAll: () => onSeeAll(title),
                ),
        );
      },
    );
  }
}

/// Stations as rows: one column on phones, two side by side on wide
/// screens.
class StationRowsSliver extends StatelessWidget {
  const StationRowsSliver({super.key, required this.stations});

  final List<WorldStation> stations;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    final width = MediaQuery.sizeOf(context).width;
    final scaler = MediaQuery.textScalerOf(context);
    final textHeight = scaler.scale(15) * 1.4 + 2 + scaler.scale(13) * 1.4;
    final rowHeight = (textHeight > 52.0 ? textHeight : 52.0) + 12 + 2;

    if (width < 720) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: margin - 4),
        sliver: SliverList.builder(
          itemCount: stations.length,
          itemBuilder: (context, i) => StationRow(station: stations[i]),
        ),
      );
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: margin - 4),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 520,
          mainAxisExtent: rowHeight,
          crossAxisSpacing: 16,
        ),
        itemCount: stations.length,
        itemBuilder: (context, i) => StationRow(station: stations[i]),
      ),
    );
  }
}

class _RowsPlaceholder extends StatelessWidget {
  const _RowsPlaceholder();

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    final color = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.06);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(height: 14, width: 160, color: color),
                        const SizedBox(height: 8),
                        Container(height: 12, width: 100, color: color),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 24, margin, 24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 15,
          color: Theme.of(context).colorScheme.onSurface
              .withValues(alpha: 0.55),
        ),
      ),
    );
  }
}

class _UnreachableBanner extends StatelessWidget {
  const _UnreachableBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        decoration: BoxDecoration(
          color: colorScheme.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              FluentIcons.wifi_off_24_regular,
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                strings.directoryUnreachable,
                style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
              ),
            ),
            if (!offlineMode.value)
              TextButton(onPressed: onRetry, child: Text(strings.retry)),
          ],
        ),
      ),
    );
  }
}

/// "See All": a long list of stations (a genre, a country, the top...).
class OndeaRadioListPage extends StatefulWidget {
  const OndeaRadioListPage({
    super.key,
    required this.title,
    required this.load,
  });

  final String title;
  final Future<List<WorldStation>> Function() load;

  @override
  State<OndeaRadioListPage> createState() => _OndeaRadioListPageState();
}

class _OndeaRadioListPageState extends State<OndeaRadioListPage> {
  late Future<List<WorldStation>> _stations = _fetch();

  Future<List<WorldStation>> _fetch() => widget.load().catchError(
    (Object _) => Future<List<WorldStation>>.error('unreachable'),
  );

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: widget.title, showBack: true),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          FutureBuilder<List<WorldStation>>(
            future: _stations,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: Column(
                    children: [
                      _Message(strings.directoryUnreachable),
                      TextButton(
                        onPressed: () => setState(() => _stations = _fetch()),
                        child: Text(strings.retry),
                      ),
                    ],
                  ),
                );
              }
              final stations = snapshot.data;
              if (stations == null) {
                return const SliverToBoxAdapter(child: _RowsPlaceholder());
              }
              if (stations.isEmpty) {
                return SliverToBoxAdapter(child: _Message(strings.noStations));
              }
              return StationRowsSliver(stations: stations);
            },
          ),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

/// Sheet listing the directory's countries, the phone's country first.
Future<void> showRadioCountryPicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => const _CountryPicker(),
  );
}

class _CountryPicker extends StatefulWidget {
  const _CountryPicker();

  @override
  State<_CountryPicker> createState() => _CountryPickerState();
}

class _CountryPickerState extends State<_CountryPicker> {
  final _filter = TextEditingController();
  late final Future<List<RadioCountry>> _countries = RadioBrowserClient.shared
      .countries();
  String _query = '';

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _pick(String? code) async {
    await setRadioCountry(code);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final chosen = ondeaRadioCountry.value;
    final phone = deviceCountryCode();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              strings.chooseCountry,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: OndeaSearchField(
              controller: _filter,
              hint: strings.searchCountry,
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<RadioCountry>>(
              future: _countries,
              builder: (context, snapshot) {
                final countries = (snapshot.data ?? const <RadioCountry>[])
                    .where(
                      (c) =>
                          _query.isEmpty ||
                          c.name.toLowerCase().contains(_query) ||
                          c.code.toLowerCase() == _query,
                    )
                    .toList();
                return ListView(
                  controller: scroll,
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (_query.isEmpty)
                      _CountryTile(
                        leading: Icon(
                          FluentIcons.phone_24_regular,
                          color: colorScheme.primary,
                        ),
                        title: strings.phoneCountry,
                        subtitle: phone == null
                            ? null
                            : '${countryFlag(phone)} $phone',
                        selected: chosen == null,
                        onTap: () => _pick(null),
                      ),
                    if (snapshot.hasError)
                      _Message(strings.directoryUnreachable)
                    else if (!snapshot.hasData)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    for (final country in countries)
                      _CountryTile(
                        leading: Text(
                          country.flag,
                          style: const TextStyle(fontSize: 24),
                        ),
                        title: country.name,
                        subtitle: strings.stationCount(country.stationCount),
                        selected: chosen == country.code,
                        onTap: () => _pick(country.code),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CountryTile extends StatelessWidget {
  const _CountryTile({
    required this.leading,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: SizedBox(width: 32, child: Center(child: leading)),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: selected
          ? Icon(FluentIcons.checkmark_24_filled, color: colorScheme.primary)
          : null,
      selected: selected,
      onTap: onTap,
    );
  }
}
