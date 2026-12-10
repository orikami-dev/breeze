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
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/tile_art_logic.dart';
import 'package:musify/ongaku/navigation/ondea_cache.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/storage/storage_settings.dart' show ondeaNetwork;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/artwork_provider.dart';
import 'package:ondea_storage/ondea_storage.dart' show NetworkKind;

/// Breeze 2.3: real pictures on the genre and mood tiles, taken from what
/// the tile opens (the covers of a category's first playlists, of a
/// genre's playlists, or radio logos). Nothing is bundled and no new
/// service is used. The tile shows its gradient at once; the picture fades
/// in when it is there. Pictures are remembered 7 days in Hive (`cache`)
/// and the images go through the app's artwork cache, so later openings
/// are instant and offline shows the last ones. At most 3 lookups at once,
/// only for tiles on screen, never offline nor while « Économiser les
/// données » saves data; failures are silent (the gradient stays).

/// Where a tile's pictures come from.
class TileArtRequest {
  const TileArtRequest({required this.id, required this.remote, this.local});

  /// A YouTube Music mood or genre: the covers of its page.
  factory TileArtRequest.category(String params, String language) {
    final key = ExploreKeys.category(params, language);
    return TileArtRequest(
      id: 'explore:$language:$params',
      local: () => pickTileImages(cachedSections(key) ?? const []),
      remote: () async {
        final sections = await ondeaExploreSource.category(params, language);
        // Opening the tile is then instant too.
        if (sections.isNotEmpty) unawaited(saveSections(key, sections));
        return pickTileImages(sections);
      },
    );
  }

  /// Playlists found for [query] (tiles without a YouTube Music category).
  factory TileArtRequest.search(String id, String query) {
    final key = ExploreKeys.search(query);
    return TileArtRequest(
      id: id,
      local: () => pickTileImages(cachedSections(key) ?? const []),
      remote: () async =>
          pickTileImages(await ondeaExploreSource.searchPlaylists(query)),
    );
  }

  /// Logos of the most listened stations with a radio tag.
  factory TileArtRequest.radioTag(String tag) => TileArtRequest(
    id: 'radio-tag:$tag',
    remote: () async {
      final stations = await BreezeTileArt.radioStations(tag);
      final seen = <String>{};
      return [
        for (final logo in stations.whereType<String>())
          if (isGoodTileImage(logo) && seen.add(logo)) logo,
      ].take(tileArtMaxImages).toList();
    },
  );

  /// Stable id of what the tile opens (`explore:<params>`, `genre:pop`).
  final String id;

  /// Pictures found without the network (a saved page), or empty.
  final List<String> Function()? local;

  /// Pictures looked up on the network.
  final Future<List<String>> Function() remote;
}

abstract final class BreezeTileArt {
  static final limiter = TileArtLimiter();

  /// How every genre and mood tile lays its pictures out.
  static TileArtLayout layout = TileArtLayout.single;

  /// Replaced in tests.
  static DateTime Function() clock = DateTime.now;
  static bool Function() allowed = _allowed;
  static ImageProvider Function(String url) provider = ArtworkProvider.get;
  static Future<List<String?>> Function(String tag) radioStations =
      _radioStations;

  static final Map<String, ValueNotifier<List<String>>> _images = {};
  static final Set<String> _asked = {};

  static String cacheKey(String id) => 'breeze_tile_art_v1_${stableHash(id)}';

  /// Widget tests never reach the network (they set [allowed] themselves).
  static final bool _underTest = Platform.environment.containsKey(
    'FLUTTER_TEST',
  );

  static bool _allowed() =>
      !_underTest &&
      mayFetchTileArt(
        offline:
            offlineMode.value || ondeaNetwork.value?.kind == NetworkKind.none,
        savingData: ondeaDataMode.saving,
      );

  static Future<List<String?>> _radioStations(String tag) async => [
    for (final station in await RadioBrowserClient.shared.byTag(tag, limit: 12))
      station.favicon,
  ];

  static void resetForTests() {
    _images.clear();
    _asked.clear();
  }

  /// The pictures of [id] known now (the saved ones at first).
  static ValueListenable<List<String>> images(String id) =>
      _images.putIfAbsent(id, () {
        final kept = TileArtEntry.fromJson(OndeaCache.read(cacheKey(id)));
        return ValueNotifier(kept?.images ?? const []);
      });

  /// Whether [request] still has something to look up.
  static bool wants(TileArtRequest request) {
    if (_asked.contains(request.id)) return false;
    final kept = TileArtEntry.fromJson(OndeaCache.read(cacheKey(request.id)));
    if (kept == null && request.local != null) return true;
    return shouldFetchTileArt(kept: kept, now: clock(), allowed: allowed());
  }

  /// Looks the pictures of [request] up, once per run.
  static Future<void> request(TileArtRequest request) async {
    if (!_asked.add(request.id)) return;
    final notifier = images(request.id) as ValueNotifier<List<String>>;
    final key = cacheKey(request.id);
    var kept = TileArtEntry.fromJson(OndeaCache.read(key));
    if (kept == null && request.local != null) {
      try {
        final local = request.local!();
        if (local.isNotEmpty) {
          kept = TileArtEntry(images: local, savedAt: clock());
          notifier.value = local;
          unawaited(OndeaCache.write(key, kept.toJson()));
          return;
        }
      } catch (_) {}
    }
    if (!shouldFetchTileArt(kept: kept, now: clock(), allowed: allowed())) {
      return;
    }
    try {
      final found = await limiter.run(request.remote);
      if (found.isEmpty) return;
      notifier.value = found;
      await OndeaCache.write(
        key,
        TileArtEntry(images: found, savedAt: clock()).toJson(),
      );
    } catch (e) {
      // Silent for the user: the gradient stays.
      logger.log('Breeze tile art: lookup failed (${e.runtimeType})');
    }
  }
}

/// How a tile lays its pictures out.
enum TileArtLayout {
  /// One cover, a little zoomed toward the far corner.
  single,

  /// Four covers in a 2×2 grid (one cover when fewer).
  mosaic,
}

/// The background of a genre or mood tile: the [fallback] motif while
/// there is no picture, then the picture(s) under a wash of [tint] from
/// the title's corner. Asks for its pictures once it is near the screen.
class BreezeTileArtBackground extends StatefulWidget {
  const BreezeTileArtBackground({
    super.key,
    required this.request,
    required this.tint,
    required this.fallback,
    this.layout,
  });

  final TileArtRequest? request;
  final Color tint;
  final Widget fallback;

  /// [BreezeTileArt.layout] when null.
  final TileArtLayout? layout;

  @override
  State<BreezeTileArtBackground> createState() =>
      _BreezeTileArtBackgroundState();
}

class _BreezeTileArtBackgroundState extends State<BreezeTileArtBackground> {
  ScrollPosition? _position;

  @override
  void initState() {
    super.initState();
    _scheduleCheck();
  }

  @override
  void didUpdateWidget(BreezeTileArtBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request?.id != widget.request?.id) _scheduleCheck();
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _detach() {
    _position?.removeListener(_onScroll);
    _position = null;
  }

  bool _checkPending = false;

  /// The tile moves with the next layout: look once that frame is done.
  void _onScroll() {
    if (_checkPending) return;
    _checkPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPending = false;
      _check();
    });
  }

  void _scheduleCheck() {
    final request = widget.request;
    if (request == null || !BreezeTileArt.wants(request)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_check()) {
        final position = _scrollable()?.position;
        if (position != null && _position != position) {
          _detach();
          _position = position..addListener(_onScroll);
        }
      }
    });
  }

  /// The page's scrollable: the outermost vertical one (Explore's grids
  /// are shrink-wrapped scroll views inside the page, as tall as all their
  /// tiles).
  ScrollableState? _scrollable() {
    ScrollableState? found;
    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      if (scrollable.axisDirection == AxisDirection.down ||
          scrollable.axisDirection == AxisDirection.up) {
        found = scrollable;
      }
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
    return found;
  }

  /// Asks for the pictures when the tile is within a screen of the
  /// viewport; true once asked.
  bool _check() {
    final request = widget.request;
    if (!mounted || request == null) return true;
    final scrollable = _scrollable();
    final box = context.findRenderObject();
    final viewport = scrollable?.context.findRenderObject();
    var near = true;
    if (box is RenderBox &&
        box.hasSize &&
        box.attached &&
        viewport is RenderBox &&
        viewport.hasSize) {
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final extent = viewport.size.height;
      near = top + box.size.height > -extent * 0.5 && top < extent * 1.5;
    }
    if (!near) return false;
    _detach();
    unawaited(BreezeTileArt.request(request));
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    if (request == null) return widget.fallback;
    return ValueListenableBuilder<List<String>>(
      valueListenable: BreezeTileArt.images(request.id),
      builder: (context, images, _) => images.isEmpty
          ? widget.fallback
          : RepaintBoundary(
              child: _TileArt(
                images: images,
                tint: widget.tint,
                layout: widget.layout ?? BreezeTileArt.layout,
              ),
            ),
    );
  }
}

class _TileArt extends StatelessWidget {
  const _TileArt({
    required this.images,
    required this.tint,
    required this.layout,
  });

  final List<String> images;
  final Color tint;
  final TileArtLayout layout;

  @override
  Widget build(BuildContext context) {
    final scrim = tileScrimColor(tint);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 200.0;
        final mosaic =
            layout == TileArtLayout.mosaic && images.length >= tileArtMaxImages;
        final picture = mosaic
            ? _mosaic((width / 2 * dpr).round())
            : Transform.scale(
                scale: 1.12,
                alignment: const Alignment(0.6, 0.6),
                child: _FadeInImage(
                  url: images.first,
                  cacheWidth: (width * 1.12 * dpr).round(),
                ),
              );
        return Stack(
          fit: StackFit.expand,
          children: [
            picture,
            // The tile's colour over the whole picture, a little, so the
            // grid keeps its colours; then a wash from the title's corner.
            ColoredBox(color: tint.withValues(alpha: 0.22)),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    scrim.withValues(alpha: tileScrimOpacity),
                    scrim.withValues(alpha: 0.55),
                    scrim.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.38, 0.85],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _mosaic(int cacheWidth) => Column(
    children: [
      for (var row = 0; row < 2; row++)
        Expanded(
          child: Row(
            children: [
              for (var col = 0; col < 2; col++)
                Expanded(
                  child: _FadeInImage(
                    url: images[row * 2 + col],
                    cacheWidth: cacheWidth,
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}

/// A picture decoded at the tile's size that fades in once loaded (at
/// once when it is already in memory).
class _FadeInImage extends StatelessWidget {
  const _FadeInImage({required this.url, required this.cacheWidth});

  final String url;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    // While nothing may be fetched, the URL as saved (the one the
    // category's page showed, already in the artwork cache).
    final sized = BreezeTileArt.allowed()
        ? sizedTileImage(url, cacheWidth)
        : url;
    return Image(
      image: ResizeImage.resizeIfNeeded(
        cacheWidth,
        null,
        BreezeTileArt.provider(sized),
      ),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
      frameBuilder: (context, child, frame, sync) {
        if (sync) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: OngakuMotion.slow,
          curve: OngakuMotion.curve,
          child: child,
        );
      },
    );
  }
}

/// The picture of a « Parcourir » tile of the search page (a radio genre
/// tag): radio logos for news, talk and sports, playlist covers otherwise.
TileArtRequest searchGenreArt(String tag) => radioArtTags.contains(tag)
    ? TileArtRequest.radioTag(tag)
    : TileArtRequest.search('search-genre:$tag', searchGenreQuery(tag));
