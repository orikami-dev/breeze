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
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show OndeaEmptyMessage;
import 'package:musify/ongaku/galaxie/galaxy_camera.dart';
import 'package:musify/ongaku/galaxie/galaxy_model.dart';
import 'package:musify/ongaku/galaxie/galaxy_scene.dart';
import 'package:musify/ongaku/l10n/galaxie_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/navigation/ondea_play.dart' show ondeaPlaySongs;
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/reco/taste_signals.dart' show mainArtistKey;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_motion.dart' show BreezeTvMotion;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart'
    show OngakuCoverImage;
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userOfflineSongs;
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists;
import 'package:musify/services/router_service.dart' show NavigationManager;
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Library > Galaxie.
const galaxyPath = '/library/galaxy';

/// What the galaxy is made of.
typedef GalaxyLibrary = ({
  List<Map> songs,
  List<List> playlists,
  Map<String, double> scores,
});

/// The songs that can play now: favourites, playlists, downloads and the
/// phone's files (offline: the last two), and how much each artist is
/// listened to.
GalaxyLibrary galaxyLibrary() {
  final offline = offlineMode.value;
  final playlists = [
    if (!offline)
      for (final playlist in userCustomPlaylists.value)
        if (playlist['list'] case final List list) list,
  ];
  var scores = const <String, double>{};
  try {
    scores = {
      for (final artist in OndeaReco.profile().favoriteArtists(limit: 400))
        artist.key: artist.score,
    };
  } catch (e) {
    logger.log('Galaxy: no taste profile (${e.runtimeType})');
  }
  return (
    songs: [
      for (final list in [
        if (!offline) userLikedSongsList.value,
        userOfflineSongs.value,
        localSongs.value,
        ...playlists,
      ])
        ...list.whereType<Map>(),
    ],
    playlists: playlists,
    scores: scores,
  );
}

/// Breeze 3.2 « Galaxie »: the library in 3D, a star per artist. Swipe to
/// turn it, pinch to come closer, touch a star to fly to it and play.
class GalaxyPage extends StatefulWidget {
  const GalaxyPage({super.key, this.library, this.nowPlaying, this.play});

  /// Given by the tests.
  final GalaxyLibrary Function()? library;
  final Stream<Map?>? nowPlaying;
  final void Function(BuildContext context, List<Map> songs)? play;

  @override
  State<GalaxyPage> createState() => _GalaxyPageState();
}

class _GalaxyPageState extends State<GalaxyPage>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _frame = ValueNotifier<int>(0);
  final _random = math.Random();
  StreamSubscription<Object?>? _playing;

  GalaxyScene? _scene;
  Map? _song;
  Size _size = Size.zero;
  Duration _last = Duration.zero;
  double _zoomFrom = 1;
  bool _still = false;

  /// The hint goes away once the galaxy was turned or a star touched.
  bool _touched = false;

  /// Closer or farther than at first: « Toute la galaxie » leads back.
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    if (widget.nowPlaying case final songs?) {
      _playing = songs.listen(_nowPlaying);
    } else {
      try {
        _playing = audioHandler.mediaItem.listen(
          (MediaItem? _) => _nowPlaying(audioHandler.currentSong),
        );
      } catch (_) {
        // No player yet.
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = OngakuMotion.reduced(context) || BreezeTvMotion.lite;
  }

  @override
  void dispose() {
    unawaited(_playing?.cancel());
    _ticker.dispose();
    _scene?.dispose();
    _frame.dispose();
    super.dispose();
  }

  /// Reads the library in small steps, so the page slides in smoothly.
  Future<void> _read() async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!mounted) return;
    final library = (widget.library ?? galaxyLibrary)();
    final builder = GalaxyBuilder();
    var count = 0;
    Future<bool> pause() async {
      if (++count % 60 == 0) await Future<void>.delayed(Duration.zero);
      return mounted;
    }

    for (final song in library.songs) {
      builder.addSong(song);
      if (!await pause()) return;
    }
    for (final playlist in library.playlists) {
      builder.addPlaylist(playlist);
      if (!await pause()) return;
    }
    final galaxy = builder.build(scores: library.scores);
    if (!mounted) return;
    setState(
      () => _scene = GalaxyScene(
        galaxy,
        textScale: MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4),
      ),
    );
    _nowPlaying(_song);
  }

  void _nowPlaying(Map? song) {
    _song = song;
    final scene = _scene;
    if (scene == null || !mounted) return;
    final star = song == null ? -1 : scene.galaxy.indexOf(mainArtistKey(song));
    if (star == scene.playing) return;
    setState(() => scene.playing = star);
    _wake();
  }

  void _tick(Duration elapsed) {
    final scene = _scene;
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    if (scene == null || _size.isEmpty) return;
    final moving = scene.tick(dt, _size, still: _still);
    _frame.value++;
    if (!moving) _ticker.stop();
  }

  /// Draws again until everything is still.
  void _wake({bool spin = true}) {
    final scene = _scene;
    if (scene == null || scene.galaxy.isEmpty) return;
    if (spin && !_still) scene.spin = GalaxyScene.spinFor;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _select(int star) {
    final scene = _scene!;
    if (star >= 0) unawaited(HapticFeedback.selectionClick());
    setState(() {
      _touched = true;
      if (star < 0) _zoomed = false;
      scene.select(star, jump: _still);
    });
    _wake();
  }

  void _surprise() {
    final stars = _scene!.galaxy.stars;
    if (stars.length < 2) return _select(0);
    var star = _random.nextInt(stars.length - 1);
    if (star >= _scene!.selected && _scene!.selected >= 0) star++;
    _select(star);
  }

  void _play(List<Map> songs) {
    final list = [...songs]..shuffle(_random);
    if (widget.play case final play?) return play(context, list);
    unawaited(ondeaPlaySongs(context, list));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The sky is dark by day too.
    return Theme(
      data: theme.copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: theme.colorScheme.primary,
          brightness: Brightness.dark,
        ),
      ),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Material(
          color: const Color(0xFF05060F),
          child: LayoutBuilder(builder: _build),
        ),
      ),
    );
  }

  Widget _build(BuildContext context, BoxConstraints box) {
    final strings = GalaxieStrings.of(context);
    final padding = MediaQuery.paddingOf(context);
    final scene = _scene;
    final star = scene == null || scene.selected < 0
        ? null
        : scene.galaxy.stars[scene.selected];
    final wide = box.maxWidth >= 640;
    _size = box.biggest;
    if (scene != null) {
      // Below the title, above the card (beside it on a wide screen).
      scene.view = Rect.fromLTRB(
        padding.left,
        padding.top + 64,
        box.maxWidth - padding.right - (star != null && wide ? 380 : 0),
        box.maxHeight - padding.bottom - (star != null && !wide ? 190 : 0),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _wake(spin: false);
      });
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (scene != null && !scene.galaxy.isEmpty)
          Semantics(
            label: '${strings.title}, ${_summary(strings, scene.galaxy)}',
            image: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (_) {
                scene.camera.hold();
                _zoomFrom = scene.camera.zoom;
              },
              onScaleUpdate: (details) {
                if (details.pointerCount > 1) {
                  scene.camera.zoomTo(_zoomFrom * details.scale);
                  if (!_zoomed) setState(() => _zoomed = true);
                }
                scene.camera.drag(details.focalPointDelta, _size);
                if (!_touched) setState(() => _touched = true);
                _wake();
              },
              onScaleEnd: (details) {
                if (!_still) {
                  scene.camera.fling(details.velocity.pixelsPerSecond, _size);
                }
                _wake();
              },
              onTapUp: (details) => _select(
                galaxyStarAt(
                  details.localPosition,
                  scene.points,
                  scene.radiusOf,
                ),
              ),
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: GalaxyPainter(scene, repaint: _frame),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
        if (scene != null && scene.galaxy.isEmpty)
          Center(
            child: OndeaEmptyMessage(
              icon: Icons.auto_awesome_rounded,
              title: strings.emptyTitle,
              body: strings.emptyBody,
            ),
          ),
        Positioned(
          left: padding.left + 6,
          right: padding.right + 6,
          top: padding.top + 6,
          child: _header(context, strings, scene),
        ),
        if (scene != null && !scene.galaxy.isEmpty)
          Positioned(
            left: padding.left + 24,
            right: padding.right + 24,
            bottom: padding.bottom + 20,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _touched ? 0 : 1,
                duration: OngakuMotion.of(context, OngakuMotion.medium),
                child: Text(
                  strings.hint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ),
          ),
        Positioned(
          right: padding.right + 12,
          left: wide ? null : padding.left + 12,
          bottom: padding.bottom + 12,
          width: wide ? 356 : null,
          child: AnimatedSwitcher(
            duration: OngakuMotion.of(context, OngakuMotion.medium),
            switchInCurve: OngakuMotion.curve,
            switchOutCurve: OngakuMotion.curveIn,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: star == null
                ? const SizedBox.shrink()
                : _GalaxyCard(
                    key: ValueKey(star.key),
                    galaxy: scene!.galaxy,
                    star: scene.selected,
                    onStar: _select,
                    onPlay: _play,
                    onArtist: offlineMode.value ? null : _openArtist,
                  ),
          ),
        ),
      ],
    );
  }

  void _openArtist(String name) => unawaited(
    context.push(
      NavigationManager.artistPath(context, name),
      extra: <String, dynamic>{
        'ytid': name,
        'title': name,
        'source': 'youtube-artist',
        'isArtist': true,
        'list': <dynamic>[],
      },
    ),
  );

  String _summary(GalaxieStrings strings, Galaxy galaxy) => [
    strings.artists(galaxy.stars.length),
    if (galaxy.constellations.isNotEmpty)
      strings.constellations(galaxy.constellations.length),
  ].join(' · ');

  Widget _header(
    BuildContext context,
    GalaxieStrings strings,
    GalaxyScene? scene,
  ) {
    final alive = scene != null && !scene.galaxy.isEmpty;
    final moved = alive && (scene.selected >= 0 || _zoomed);
    return Row(
      children: [
        IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22),
          color: Colors.white,
          onPressed: () => unawaited(Navigator.of(context).maybePop()),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                strings.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  height: 1.15,
                ),
              ),
              if (alive)
                Text(
                  _summary(strings, scene.galaxy),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
            ],
          ),
        ),
        if (moved)
          IconButton(
            tooltip: strings.whole,
            icon: const Icon(Icons.zoom_out_map_rounded),
            color: Colors.white,
            onPressed: () => _select(-1),
          ),
        if (alive && scene.playing >= 0 && scene.playing != scene.selected)
          IconButton(
            tooltip: strings.playing,
            icon: const Icon(Icons.my_location_rounded),
            color: Colors.white,
            onPressed: () => _select(scene.playing),
          ),
        if (alive)
          IconButton(
            tooltip: strings.surprise,
            icon: const Icon(Icons.auto_awesome_rounded),
            color: Colors.white,
            onPressed: _surprise,
          ),
      ],
    );
  }
}

/// The star chosen: who it is, who is close, and what to play.
class _GalaxyCard extends StatelessWidget {
  const _GalaxyCard({
    super.key,
    required this.galaxy,
    required this.star,
    required this.onStar,
    required this.onPlay,
    required this.onArtist,
  });

  final Galaxy galaxy;
  final int star;
  final ValueChanged<int> onStar;
  final ValueChanged<List<Map>> onPlay;
  final ValueChanged<String>? onArtist;

  @override
  Widget build(BuildContext context) {
    final strings = GalaxieStrings.of(context);
    final it = galaxy.stars[star];
    final color = galaxyColorOf(it);
    final near = galaxy.neighbours(star).take(3).toList();
    final group = it.constellation < 0
        ? null
        : galaxy.constellations[it.constellation];
    final cover = it.songs
        .map((s) => (s['lowResImage'] ?? s['image'])?.toString() ?? '')
        .firstWhere((url) => url.isNotEmpty, orElse: () => '');
    return DecoratedBox(
      decoration: BoxDecoration(
        // No blur behind it: the sky is drawn again at every frame.
        color: const Color(0xF0151833),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 52,
                      child: OngakuCoverImage(cover),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          it.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [
                            strings.songs(it.songs.length),
                            if (group != null && group.first != star)
                              strings.constellationOf(
                                galaxy.stars[group.first].name,
                              ),
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onArtist != null)
                    IconButton(
                      tooltip: strings.openArtist,
                      icon: const Icon(Icons.chevron_right_rounded),
                      color: Colors.white70,
                      onPressed: () => onArtist!(it.name),
                    ),
                  IconButton(
                    tooltip: strings.close,
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: Colors.white70,
                    onPressed: () => onStar(-1),
                  ),
                ],
              ),
              if (near.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final i in near)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _NearStar(
                              star: galaxy.stars[i],
                              onTap: () => onStar(i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('galaxy-play'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: color,
                          foregroundColor: const Color(0xFF0B0D21),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(
                          strings.listen,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () => onPlay(it.songs),
                      ),
                    ),
                    if (group != null) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('galaxy-play-constellation'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            backgroundColor: Colors.white12,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.hub_rounded, size: 18),
                          label: Text(
                            strings.listenConstellation,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () =>
                              onPlay(galaxy.constellationSongs(star)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A star close to the one chosen: a touch flies there.
class _NearStar extends StatelessWidget {
  const _NearStar({required this.star, required this.onTap});

  final GalaxyStar star;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white10,
    shape: const StadiumBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40, maxWidth: 180),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded, size: 16, color: galaxyColorOf(star)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  star.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
