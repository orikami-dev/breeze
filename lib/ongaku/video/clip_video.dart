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

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/clients.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/video/clip_match.dart';
import 'package:musify/ongaku/video/clip_resolver.dart';
import 'package:musify/ongaku/video/clip_streams.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:video_player/video_player.dart';

/// Whether tapping the artwork of a clip shows its video (Orikami: an
/// option, on by default).
final ondeaClipVideos = StoredSetting<bool>('ondeaClipVideos', true);

/// The music video of the song playing (Orikami): muted, video only, kept
/// on the music's clock. The music stays the master: pausing, seeking,
/// the queue and the crossfade all go through the audio player, and the
/// picture follows. Once on, it stays on from song to song; songs without
/// a video show their artwork.
class OndeaClipVideo with WidgetsBindingObserver {
  OndeaClipVideo._();

  static final instance = OndeaClipVideo._();

  /// Video mode, off at start.
  final on = ValueNotifier<bool>(false);

  /// The video ready to show, for the song [shownId] (a song key, see
  /// [clipSongKey]; the video itself may be another YouTube video).
  final controller = ValueNotifier<VideoPlayerController?>(null);

  /// The clip being loaded, null when none is.
  final loading = ValueNotifier<String?>(null);

  /// A clip that could not be loaded this session.
  final failed = ValueNotifier<String?>(null);

  String? shownId;

  /// Breeze 2.2: where the picture is for each moment of the song.
  ClipTimeline _timeline = const ClipTimeline();
  int _generation = 0;
  int _surfaces = 0;
  bool _resumed = true;
  bool _bound = false;
  StreamSubscription<MediaItem?>? _items;
  Timer? _sync;
  DateTime _lastFix = DateTime.fromMillisecondsSinceEpoch(0);

  /// Stream addresses already found, per clip, for this session.
  static final _urls = <String, Uri>{};

  /// Whether the song [item] has a video to show: Breeze 2.2, its music
  /// video was found (see `clip_resolver.dart`), not merely "it comes
  /// from YouTube".
  static bool available(MediaItem? item) =>
      ondeaClipVideos.value &&
      !offlineMode.value &&
      // Breeze 2.2: no clip on mobile data with « Économiser les données »
      // (the setting itself is left as it is).
      ondeaDataMode.mayLoadClipVideos &&
      clipVideoIdOf(item) != null;
      (OndeaClipResolver.instance.known(clipSongKey(item))?.found ?? false);

  /// Looks for the clip of [item] (once: the answer is remembered), so
  /// that the artwork can offer it.
  static void prepare(MediaItem? item) {
    if (!ondeaClipVideos.value || offlineMode.value) return;
    final key = clipSongKey(item);
    final song = clipSongOf(item);
    if (key == null || song == null) return;
    final resolver = OndeaClipResolver.instance;
    if (resolver.known(key) != null) return;
    unawaited(resolver.resolve(key, song, maySearch: clipSearchAllowed));
  }

  void toggle() => on.value ? stop() : start();

  void start() {
    if (on.value) return;
    on.value = true;
    _bind();
    unawaited(_follow(audioHandler.mediaItem.valueOrNull));
  }

  void stop() {
    on.value = false;
    _generation++;
    loading.value = null;
    _unbind();
    unawaited(_drop());
  }

  /// A place showing the video appeared or went away: the picture only
  /// plays while one is on screen.
  void attach() {
    _surfaces++;
    _tick();
  }

  void detach() {
    _surfaces = (_surfaces - 1).clamp(0, 1 << 20);
    _tick();
  }

  void _bind() {
    if (_bound) return;
    _bound = true;
    WidgetsBinding.instance.addObserver(this);
    _items = audioHandler.mediaItem.listen((item) => unawaited(_follow(item)));
    _sync = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  void _unbind() {
    if (!_bound) return;
    _bound = false;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_items?.cancel());
    _items = null;
    _sync?.cancel();
    _sync = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _tick();
  }

  Future<void> _drop() async {
    final old = controller.value;
    controller.value = null;
    shownId = null;
    _timeline = const ClipTimeline();
    await old?.dispose();
  }

  Future<void> _follow(MediaItem? item) async {
    if (!on.value) return;
    final song = ondeaClipVideos.value && !offlineMode.value
        ? clipSongOf(item)
        : null;
    final id = song == null ? null : clipSongKey(item);
    if (id == shownId && controller.value != null) return;
    if (id != null && id == loading.value) return;
    final generation = ++_generation;
    await _drop();
    if (id == null || song == null || failed.value == id) {
      loading.value = null;
      return;
    }
    loading.value = id;
    try {
      final match = await OndeaClipResolver.instance.resolve(
        id,
        song,
        maySearch: clipSearchAllowed,
      );
      if (generation != _generation) return;
      final videoId = match?.videoId;
      // No music video for this song: its artwork stays.
      if (videoId == null) return;
      final url = await _streamUrl(videoId);
      if (generation != _generation) return;
      final next = VideoPlayerController.networkUrl(
        url,
        httpHeaders: streamPlaybackHeaders(videoId),
        // The music keeps the audio focus: the picture is silent.
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await next.initialize();
      await next.setVolume(0);
      if (generation != _generation) {
        await next.dispose();
        return;
      }
      _timeline = match!.timeline;
      await next.seekTo(_seen() + const Duration(milliseconds: 150));
      shownId = id;
      controller.value = next;
      _lastFix = DateTime.now();
      _tick();
    } catch (e) {
      logger.log('Breeze clip: video not loaded', error: e);
      if (generation == _generation) failed.value = id;
    } finally {
      if (generation == _generation) loading.value = null;
    }
  }

  static Future<Uri> _streamUrl(String id) async {
    final known = _urls[id];
    if (known != null) return known;
    final manifest = await getManifestWithFallback(
      ytClient,
      id,
      timeout: const Duration(seconds: 12),
    );
    final streams = manifest.videoOnly.toList();
    final index = pickClipStream(
      [
        for (final s in streams)
          ClipStreamOption(
            height: s.videoResolution.height,
            codec: s.videoCodec,
            mp4: s.container.name == 'mp4',
            bitrate: s.bitrate.bitsPerSecond,
          ),
      ],
      clipMaxHeight(
        metered: ondeaOnMeteredNetwork,
        dataSaver: ondeaDataSaver.value,
      ),
    );
    if (index == null) throw StateError('no video stream');
    final url = streams[index].url;
    if (_urls.length > 40) _urls.remove(_urls.keys.first);
    return _urls[id] = url;
  }

  /// Where the music is in the song's own timeline (a song with skipped
  /// SponsorBlock parts plays as pieces: the piece's start is added).
  static Duration _heard() {
    final player = audioHandler.audioPlayer;
    final source = player.sequenceState.currentSource;
    final start = source is ClippingAudioSource
        ? source.start ?? Duration.zero
        : Duration.zero;
    return start + player.position;
  }

  /// Where the picture must be now (Breeze 2.2: a clip with an intro or a
  /// spoken break jumps over them, see [ClipTimeline]).
  Duration _seen() => _timeline.videoAt(_heard());

  /// Keeps the picture with the music: plays when the music plays and the
  /// video is on screen, follows the speed, catches up a drift smoothly
  /// (a seek only for a real gap). The video's own position is read from
  /// the player each time: the cached one can be half a second old.
  bool _ticking = false;
  double _rate = 1;

  void _tick() {
    if (_ticking) return;
    _ticking = true;
    unawaited(_keepInSync().whenComplete(() => _ticking = false));
  }

  Future<void> _keepInSync() async {
    final video = controller.value;
    if (video == null || !video.value.isInitialized) return;
    final player = audioHandler.audioPlayer;
    final shouldPlay = player.playing && _surfaces > 0 && _resumed;
    if (!shouldPlay) {
      if (video.value.isPlaying) await video.pause();
      return;
    }
    if (!video.value.isPlaying) {
      final at = await video.position ?? video.value.position;
      if ((at - _seen()).abs() > const Duration(milliseconds: 600)) {
        await video.seekTo(_seen() + const Duration(milliseconds: 200));
        _lastFix = DateTime.now();
      }
      await video.play();
      return;
    }
    final at = await video.position ?? video.value.position;
    if (!identical(video, controller.value)) return;
    final plan = decideClipSync(
      audio: _seen(),
      video: at,
      buffering: video.value.isBuffering,
      sinceLastFix: DateTime.now().difference(_lastFix),
      speed: player.speed,
    );
    if (plan.action == ClipSync.seek) {
      _lastFix = DateTime.now();
      await video.seekTo(_seen() + const Duration(milliseconds: 250));
    }
    if ((plan.rate - _rate).abs() > 0.004 ||
        (video.value.playbackSpeed - plan.rate).abs() > 0.004) {
      _rate = plan.rate;
      await video.setPlaybackSpeed(plan.rate);
    }
  }
}
