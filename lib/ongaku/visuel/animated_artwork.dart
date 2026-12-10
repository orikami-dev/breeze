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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/video/clip_match.dart';
import 'package:musify/ongaku/video/clip_resolver.dart';
import 'package:musify/ongaku/video/clip_streams.dart';
import 'package:musify/ongaku/video/clip_video.dart';
import 'package:musify/ongaku/visuel/animated_artwork_player.dart';
import 'package:musify/ongaku/visuel/animated_artwork_rules.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:ondea_storage/ondea_storage.dart';

/// Breeze 2.4 « Pochette animée » (Paramètres > Apparence): Jamais, Wi-Fi
/// (the default) or Toujours, kept under the choice's name.
final ondeaAnimatedArtwork = StoredSetting<String>(
  'breezeAnimatedArtwork',
  AnimatedArtworkChoice.wifi.name,
  isValid: (name) => AnimatedArtworkChoice.values.any((c) => c.name == name),
);

/// A silent loop of a clip, ready to show. The app's is a video player
/// (`animated_artwork_player.dart`); tests give their own.
abstract class ArtworkLoopPlayer {
  /// True once pictures are seen moving: the cover hides only then.
  ValueListenable<bool> get moving;

  /// The picture's size, to crop it to the artwork's square.
  Size get size;

  /// The picture.
  Widget buildView();

  Future<void> play();
  Future<void> pause();
  Future<void> dispose();
}

/// Loads the loop of the clip [videoId] ([gaps]: its non-music parts), or
/// null when there is none to show.
typedef ArtworkLoopOpener = Future<ArtworkLoopPlayer?> Function(
  String videoId,
  List<ClipGap> gaps,
);

/// The one loop of the app: loads it, plays it, lets go of it. At most one
/// video decoder, for the artwork that asked last; nothing is loaded ahead
/// for the next song.
class OndeaAnimatedArtworkEngine {
  OndeaAnimatedArtworkEngine({
    required this.findClip,
    required this.open,
    this.startDelay = const Duration(milliseconds: 350),
    this.holdFor = const Duration(seconds: 12),
  });

  /// The app's; tests put their own.
  static OndeaAnimatedArtworkEngine instance = OndeaAnimatedArtworkEngine(
    findClip: _findOfficialClip,
    open: openArtworkLoop,
  );

  /// The official music video of a song (see `clip_resolver.dart`), null
  /// when it is not known; a match without a video when there is none.
  final Future<ClipMatch?> Function(MediaItem item) findClip;

  final ArtworkLoopOpener open;

  /// How long the conditions must hold before anything is loaded (the
  /// player has just opened: nothing more in those frames).
  final Duration startDelay;

  /// How long a paused loop keeps its frozen picture before the decoder
  /// is released.
  final Duration holdFor;

  /// The loop to show, for the song [shownKey]; null: the cover.
  final shown = ValueNotifier<ArtworkLoopPlayer?>(null);
  String? shownKey;

  Object? _owner;
  int _ownerOrder = -1;
  String? _wantedKey;
  MediaItem? _wanted;
  AnimatedArtworkState _state = AnimatedArtworkState.off;
  int _generation = 0;
  bool _loading = false;
  Timer? _start;
  Timer? _release;
  final _failedAt = <String, DateTime>{};

  /// A song whose loop could not be had is left alone this long (it has
  /// no official clip, the video did not load).
  static const _retryAfter = Duration(minutes: 10);

  bool _hasFailed(String? key) {
    final at = _failedAt[key];
    if (at == null) return false;
    if (DateTime.now().difference(at) < _retryAfter) return true;
    _failedAt.remove(key);
    return false;
  }

  void _fail(String key) {
    if (_failedAt.length > 200) _failedAt.remove(_failedAt.keys.first);
    _failedAt[key] = DateTime.now();
  }

  /// What the artwork [owner] wants for [item] now. The artwork shown
  /// last ([order]: the higher, the later) is the one served: the last
  /// song's, still fading out under the new one, is told nothing more.
  void update(
    Object owner,
    MediaItem item,
    AnimatedArtworkState state, {
    required int order,
  }) {
    final key = clipSongKey(item);
    if (!identical(owner, _owner)) {
      if (_owner != null && order < _ownerOrder) return;
      _owner = owner;
      _ownerOrder = order;
    }
    if (key != _wantedKey) {
      // Another song: its own loop, never the last one's.
      _drop();
      _wantedKey = key;
    }
    _wanted = item;
    _setState(key == null ? AnimatedArtworkState.off : state);
  }

  /// The artwork [owner] went away.
  void leave(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _ownerOrder = -1;
    _wantedKey = null;
    _wanted = null;
    _setState(AnimatedArtworkState.off);
  }

  void _setState(AnimatedArtworkState state) {
    _state = state;
    switch (state) {
      case AnimatedArtworkState.off:
        _drop();
      case AnimatedArtworkState.hold:
        _start?.cancel();
        _start = null;
        final player = shown.value;
        if (player == null) {
          // Nothing shown: nothing is loaded for a paused song.
          _generation++;
          return;
        }
        unawaited(_quietly(player.pause));
        _release ??= Timer(holdFor, _drop);
      case AnimatedArtworkState.run:
        _release?.cancel();
        _release = null;
        final player = shown.value;
        if (player != null) {
          unawaited(_quietly(player.play));
          return;
        }
        _schedule();
    }
  }

  /// Loads the wanted song's loop after [startDelay], unless one is on
  /// its way (it asks again when it ends) or the song has none.
  void _schedule() {
    if (_loading || _start != null) return;
    if (_wantedKey == null || _hasFailed(_wantedKey)) return;
    _start = Timer(startDelay, () {
      _start = null;
      final item = _wanted;
      if (_state == AnimatedArtworkState.run && item != null) {
        unawaited(_load(item));
      }
    });
  }

  /// Lets go of the loop and of anything on its way.
  void _drop() {
    _generation++;
    _start?.cancel();
    _start = null;
    _release?.cancel();
    _release = null;
    final player = shown.value;
    shownKey = null;
    if (player == null) return;
    shown.value = null;
    unawaited(_quietly(player.dispose));
  }

  Future<void> _load(MediaItem item) async {
    final key = clipSongKey(item);
    if (key == null || key != _wantedKey || _loading) return;
    final generation = ++_generation;
    _loading = true;
    try {
      final match = await findClip(item);
      if (generation != _generation) return;
      final videoId = match?.videoId;
      if (videoId == null) {
        // No official clip: left alone for a while. Not known (no
        // network): asked again when the conditions next change; the
        // resolver spaces its own searches.
        if (match != null) _fail(key);
        return;
      }
      final player = await open(videoId, match!.gaps);
      if (player == null) {
        if (generation == _generation) _fail(key);
        return;
      }
      if (generation != _generation) {
        await _quietly(player.dispose);
        return;
      }
      shownKey = key;
      shown.value = player;
      if (_state == AnimatedArtworkState.run) await _quietly(player.play);
    } catch (e) {
      logger.log('Breeze animated artwork: not loaded', error: e);
      if (generation == _generation) _fail(key);
    } finally {
      _loading = false;
      // Dropped on the way, and wanted again since (or another song is).
      if (generation != _generation &&
          _state == AnimatedArtworkState.run &&
          shown.value == null) {
        _schedule();
      }
    }
  }

  static Future<void> _quietly(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      logger.log('Breeze animated artwork: player error', error: e);
    }
  }
}

Future<ClipMatch?> _findOfficialClip(MediaItem item) async {
  final key = clipSongKey(item);
  final song = clipSongOf(item);
  if (key == null || song == null) return const ClipMatch.none();
  return OndeaClipResolver.instance.resolve(
    key,
    song,
    maySearch: clipSearchAllowed,
  );
}

/// What the artwork reads from the app to decide (see
/// `animated_artwork_rules.dart`); tests give their own values.
class AnimatedArtworkProbe {
  const AnimatedArtworkProbe({
    required this.changes,
    required this.choice,
    required this.playing,
    required this.clipModeOn,
    required this.networkFree,
    required this.savingData,
    required this.offline,
    this.batterySaver = _never,
  });

  /// Tells when any of the values below changed.
  final Listenable changes;
  final AnimatedArtworkChoice Function() choice;
  final bool Function() playing;
  final bool Function() clipModeOn;
  final bool Function() networkFree;
  final bool Function() savingData;
  final bool Function() offline;

  /// The phone's battery saver. The app has no cheap way to read it yet
  /// (it would take native code): always false.
  final bool Function() batterySaver;

  static bool _never() => false;

  /// The app's own.
  static final AnimatedArtworkProbe app = _appProbe();
}

/// Whether [state] is Wi-Fi or another network that is not counted. On
/// Android a network not known yet (the first instants after the app
/// starts) is not taken for Wi-Fi.
bool artworkNetworkIsFree(NetworkState? state, {required bool android}) =>
    state == null ? !android : isFreeNetwork(state);

AnimatedArtworkProbe _appProbe() {
  final playing = ValueNotifier<bool>(
    audioHandler.playbackState.valueOrNull?.playing ?? false,
  );
  // Lives as long as the app.
  audioHandler.playbackState
      .map((state) => state.playing)
      .distinct()
      .listen((value) => playing.value = value);
  return AnimatedArtworkProbe(
    changes: Listenable.merge([
      playing,
      ondeaAnimatedArtwork,
      OndeaClipVideo.instance.on,
      ondeaNetwork,
      ondeaDataSaver,
      offlineMode,
    ]),
    choice: () => animatedArtworkChoiceOf(ondeaAnimatedArtwork.value),
    playing: () => playing.value,
    clipModeOn: () => OndeaClipVideo.instance.on.value,
    networkFree: () => artworkNetworkIsFree(
      ondeaNetwork.value,
      android: defaultTargetPlatform == TargetPlatform.android,
    ),
    savingData: () => ondeaDataMode.saving,
    offline: () => offlineMode.value,
  );
}

/// The player's artwork ([child], the still cover), with a short silent
/// loop of the song's music video over it when the rules allow (see
/// [animatedArtworkState]). The cover stays under the picture: it is what
/// shows until pictures move, when the loop goes, and when there is none.
/// Same square, same rounded corners; the shadow is the cover's.
class OndeaAnimatedArtworkFrame extends StatefulWidget {
  const OndeaAnimatedArtworkFrame({
    super.key,
    required this.metadata,
    required this.child,
    this.borderRadius = 12,
    this.probe,
    this.engine,
  });

  final MediaItem metadata;
  final Widget child;
  final double borderRadius;

  /// The app's own unless a test gives them.
  final AnimatedArtworkProbe? probe;
  final OndeaAnimatedArtworkEngine? engine;

  @override
  State<OndeaAnimatedArtworkFrame> createState() =>
      _OndeaAnimatedArtworkFrameState();
}

class _OndeaAnimatedArtworkFrameState extends State<OndeaAnimatedArtworkFrame>
    with WidgetsBindingObserver {
  late AnimatedArtworkProbe _probe;
  late OndeaAnimatedArtworkEngine _engine;
  ModalRoute<dynamic>? _route;
  Animation<double>? _opening;
  bool _resumed = true;
  bool _reduceMotion = false;

  /// The artworks in the order they appeared.
  static int _shown = 0;
  final int _order = _shown++;

  @override
  void initState() {
    super.initState();
    _probe = widget.probe ?? AnimatedArtworkProbe.app;
    _engine = widget.engine ?? OndeaAnimatedArtworkEngine.instance;
    _probe.changes.addListener(_decide);
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tells when a page, a sheet or the full-screen clip covers the player
    // and when it is back on top.
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      _opening?.removeStatusListener(_onOpening);
      _route = route;
      _opening = route?.animation?..addStatusListener(_onOpening);
    }
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _decideLater();
  }

  @override
  void didUpdateWidget(OndeaAnimatedArtworkFrame old) {
    super.didUpdateWidget(old);
    final probe = widget.probe ?? AnimatedArtworkProbe.app;
    if (!identical(probe, _probe)) {
      _probe.changes.removeListener(_decide);
      _probe = probe..changes.addListener(_decide);
    }
    final engine = widget.engine ?? OndeaAnimatedArtworkEngine.instance;
    if (!identical(engine, _engine)) {
      _engine.leave(this);
      _engine = engine;
    }
    _decideLater();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _decide();
  }

  void _onOpening(AnimationStatus status) => _decide();

  /// After the frame being built (the engine's notifier is listened to).
  void _decideLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _decide();
    });
  }

  AnimatedArtworkState get _state {
    final opening = _opening;
    return animatedArtworkState(
      AnimatedArtworkConditions(
        choice: _probe.choice(),
        songHasVideoId: clipVideoIdOf(widget.metadata) != null,
        // No route (a test): open. Else the opening must have ended; a
        // closing or dragged player is not settled.
        playerSettled: opening == null || opening.isCompleted,
        artworkVisible: _route?.isCurrent ?? true,
        appResumed: _resumed,
        playing: _probe.playing(),
        clipModeOn: _probe.clipModeOn(),
        networkFree: _probe.networkFree(),
        savingData: _probe.savingData(),
        offline: _probe.offline(),
        reduceMotion: _reduceMotion,
        batterySaver: _probe.batterySaver(),
      ),
    );
  }

  void _decide() {
    if (!mounted) return;
    _engine.update(this, widget.metadata, _state, order: _order);
  }

  @override
  void dispose() {
    _probe.changes.removeListener(_decide);
    _opening?.removeStatusListener(_onOpening);
    WidgetsBinding.instance.removeObserver(this);
    _engine.leave(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = clipSongKey(widget.metadata);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: ValueListenableBuilder<ArtworkLoopPlayer?>(
            valueListenable: _engine.shown,
            builder: (context, player, _) {
              if (player == null || key == null || _engine.shownKey != key) {
                return const SizedBox.shrink();
              }
              return _LoopPicture(
                key: ObjectKey(player),
                player: player,
                borderRadius: widget.borderRadius,
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The loop's picture over the cover: cropped to the square, fading in
/// once pictures move.
class _LoopPicture extends StatelessWidget {
  const _LoopPicture({
    super.key,
    required this.player,
    required this.borderRadius,
  });

  final ArtworkLoopPlayer player;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final size = player.size;
    final picture = RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: size.width <= 0 ? 16 : size.width,
            height: size.height <= 0 ? 9 : size.height,
            child: player.buildView(),
          ),
        ),
      ),
    );
    return IgnorePointer(
      child: ValueListenableBuilder<bool>(
        valueListenable: player.moving,
        child: picture,
        builder: (context, moving, child) => AnimatedOpacity(
          key: const ValueKey('breeze-animated-artwork'),
          opacity: moving ? 1 : 0,
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeInOut,
          child: child,
        ),
      ),
    );
  }
}
