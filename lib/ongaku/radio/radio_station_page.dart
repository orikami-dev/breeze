/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/radio/radio_page.dart';
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart';
import 'package:musify/ongaku/video/radio_live_button.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations;
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// A station's page: logo, name, country, genres, bitrate and format,
/// Listen and favourite buttons.
class OndeaRadioStationPage extends StatelessWidget {
  const OndeaRadioStationPage({super.key, required this.station});

  /// From a route: the station passed along, or looked up by its id (known
  /// stations first, then the directory).
  static Widget fromRoute({required String id, Object? extra}) {
    if (extra is WorldStation && extra.id == id) {
      return OndeaRadioStationPage(station: extra);
    }
    final known = knownStation(id);
    if (known != null) return OndeaRadioStationPage(station: known);
    return _StationLoader(id: id);
  }

  final WorldStation station;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final size = MediaQuery.sizeOf(context);
    final logo = (size.shortestSide * 0.56).clamp(140.0, 300.0);
    final flag = station.countryCode == null
        ? ''
        : '${countryFlag(station.countryCode!)} ';

    final details = <(String, String)>[
      if (station.country != null) (strings.country, '$flag${station.country}'),
      if (station.bitrate > 0) (strings.bitrate, strings.kbps(station.bitrate)),
      if (station.codec != null || station.hls)
        (
          strings.format,
          [
            if (station.codec != null) station.codec!,
            if (station.hls) 'HLS',
          ].join(' · '),
        ),
      if (station.language != null)
        (strings.language, prettyTag(station.language!)),
      if (station.clickCount > 0)
        (strings.popularity, strings.plays(station.clickCount)),
    ];

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                margin,
                MediaQuery.paddingOf(context).top + 8,
                margin,
                0,
              ),
              child: const OngakuBackButton(),
            ),
          ),
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: margin),
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      Hero(
                        tag: 'ondea-station-${station.id}',
                        child: Container(
                          width: logo,
                          height: logo,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: StationLogo(station: station, radius: 22),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        station.name,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.7,
                          height: 1.15,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$flag${stationSubtitle(station, fallback: strings.liveRadio)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          color: colorScheme.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                      const SizedBox(height: 22),
                      _Actions(station: station),
                      // Ondéa: the studio's live video, when it has one.
                      OndeaLiveVideoButton(station: station.name),
                      const SizedBox(height: 26),
                      if (details.isNotEmpty)
                        _InfoCard(title: strings.stationInfo, rows: details),
                      if (station.tags.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _Tags(station: station),
                      ],
                      if (station.isPlainHttp) ...[
                        const SizedBox(height: 18),
                        _Note(
                          icon: FluentIcons.lock_open_24_regular,
                          text: strings.plainHttpNote,
                        ),
                      ],
                      if (station.isFromDirectory) ...[
                        const SizedBox(height: 18),
                        _Note(
                          icon: FluentIcons.info_24_regular,
                          text: strings.directoryCredit,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SliverMiniPlayerBottomSpace(),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.station});

  final WorldStation station;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => playStation(context, station),
            icon: const Icon(FluentIcons.play_24_filled, size: 20),
            label: Text(strings.listen),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              textStyle: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        ValueListenableBuilder<List<String>>(
          valueListenable: userLikedRadioStations,
          builder: (context, liked, _) {
            final favorite = liked.contains(station.id);
            return OngakuCircleButton(
              icon: favorite
                  ? FluentIcons.star_24_filled
                  : FluentIcons.star_24_regular,
              tooltip: favorite ? strings.removeFavorite : strings.addFavorite,
              onTap: () => toggleFavoriteStation(station),
            );
          },
        ),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.rows});

  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.55);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: colorScheme.onSurface.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: muted,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 0.5,
                color: colorScheme.onSurface.withValues(alpha: 0.12),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$1,
                      style: TextStyle(fontSize: 15, color: muted),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    flex: 2,
                    child: Text(
                      rows[i].$2,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The station's genres; a tap lists the most played stations of one.
class _Tags extends StatelessWidget {
  const _Tags({required this.station});

  final WorldStation station;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final tag in station.tags)
            OndeaPill(
              label: SourcesStrings.of(context).genre(tag) == tag
                  ? prettyTag(tag)
                  : SourcesStrings.of(context).genre(tag),
              selected: false,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => OndeaRadioListPage(
                    title: prettyTag(tag),
                    load: () =>
                        RadioBrowserClient.shared.byTag(tag, limit: 150),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.5);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 13, color: muted)),
        ),
      ],
    );
  }
}

/// A station opened by id only (a link): asks the directory for it.
class _StationLoader extends StatefulWidget {
  const _StationLoader({required this.id});

  final String id;

  @override
  State<_StationLoader> createState() => _StationLoaderState();
}

class _StationLoaderState extends State<_StationLoader> {
  late final Future<WorldStation?> _station = _load();

  Future<WorldStation?> _load() async {
    if (!widget.id.startsWith(worldStationIdPrefix)) return null;
    try {
      final found = await RadioBrowserClient.shared.byUuids([
        widget.id.substring(worldStationIdPrefix.length),
      ]);
      return found.firstOrNull;
    } on RadioBrowserException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<WorldStation?>(
      future: _station,
      builder: (context, snapshot) {
        final station = snapshot.data;
        if (station != null) return OndeaRadioStationPage(station: station);
        return Scaffold(
          body: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(
                child: OngakuLargeTitle(title: '', showBack: true),
              ),
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: snapshot.connectionState == ConnectionState.done
                      ? Text(SourcesStrings.of(context).noStations)
                      : const CircularProgressIndicator(),
                ),
              ),
              const OndeaBottomInset(),
            ],
          ),
        );
      },
    );
  }
}
