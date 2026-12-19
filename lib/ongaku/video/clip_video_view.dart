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
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show OndeaEmptyMessage;
import 'package:musify/ongaku/l10n/clip_strings.dart';
import 'package:musify/ongaku/l10n/motion_strings.dart';
import 'package:musify/ongaku/l10n/reseau_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/video/clip_resolver.dart';
import 'package:musify/ongaku/video/clip_video.dart';
import 'package:musify/widgets/spinner.dart';
import 'package:video_player/video_player.dart';

/// The artwork of [metadata], or its music video when video mode is on and
/// the clip is ready. [compact] (the mini player) crops the video to the
/// square; otherwise it shows whole in a 16:9 frame with its buttons.
class OndeaClipFrame extends StatefulWidget {
  const OndeaClipFrame({
    super.key,
    required this.metadata,
    required this.size,
    required this.artwork,
    this.borderRadius = 12,
    this.compact = false,
    this.fullScreen = false,
  });

  final MediaItem metadata;
  final double size;
  final Widget artwork;
  final double borderRadius;
  final bool compact;

  /// The full-screen page: the whole picture, its own controls.
  final bool fullScreen;

  @override
  State<OndeaClipFrame> createState() => _OndeaClipFrameState();
}

class _OndeaClipFrameState extends State<OndeaClipFrame> {
  final _clip = OndeaClipVideo.instance;
  bool _attached = false;

  late final Listenable _changes = Listenable.merge([
    _clip.on,
    _clip.controller,
    _clip.loading,
    _clip.failed,
    // Breeze 2.2: the clip of the song was found (or not).
    OndeaClipResolver.instance.changes,
  ]);

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(OndeaClipFrame old) {
    super.didUpdateWidget(old);
    if (clipSongKey(old.metadata) != clipSongKey(widget.metadata)) _prepare();
  }

  /// Breeze 2.2: the big artwork looks for the song's music video, to
  /// offer it only when there is one.
  void _prepare() {
    if (!widget.compact) OndeaClipVideo.prepare(widget.metadata);
  }

  @override
  void dispose() {
    if (_attached) _clip.detach();
    super.dispose();
  }

  void _setAttached(bool value) {
    if (value == _attached) return;
    _attached = value;
    value ? _clip.attach() : _clip.detach();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final id = clipSongKey(widget.metadata);
        final video = _clip.controller.value;
        final showing =
            _clip.on.value &&
            id != null &&
            video != null &&
            _clip.shownId == id &&
            video.value.isInitialized;
        // After this frame: attach and detach change listeners' state.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _setAttached(showing);
        });
        final loading =
            _clip.on.value && id != null && _clip.loading.value == id;
        // Offers the video on the artwork of a song that has one.
        final offer =
            !widget.compact &&
            !widget.fullScreen &&
            !_clip.on.value &&
            _clip.failed.value != id &&
            OndeaClipVideo.available(widget.metadata);
        final Widget child = showing
            ? KeyedSubtree(
                key: ValueKey('video-$id'),
                child: widget.fullScreen
                    ? Center(
                        child: AspectRatio(
                          aspectRatio: video.value.aspectRatio <= 0
                              ? 16 / 9
                              : video.value.aspectRatio,
                          child: VideoPlayer(video),
                        ),
                      )
                    : widget.compact
                    ? _CroppedVideo(
                        controller: video,
                        size: widget.size,
                        radius: widget.borderRadius,
                      )
                    : _FramedVideo(
                        controller: video,
                        size: widget.size,
                        radius: widget.borderRadius,
                      ),
              )
            : KeyedSubtree(
                key: const ValueKey('artwork'),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    widget.artwork,
                    if (loading)
                      SizedBox.square(
                        dimension: widget.compact ? 18 : 36,
                        child: const Spinner(),
                      ),
                    if (offer)
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: _ClipChip(onTap: _clip.start),
                      ),
                  ],
                ),
              );
        return AnimatedSwitcher(
          duration: OngakuMotion.medium,
          switchInCurve: OngakuMotion.curve,
          switchOutCurve: OngakuMotion.curveIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
              child: child,
            ),
          ),
          child: child,
        );
      },
    );
  }
}

class _CroppedVideo extends StatelessWidget {
  const _CroppedVideo({
    required this.controller,
    required this.size,
    required this.radius,
  });

  final VideoPlayerController controller;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final videoSize = controller.value.size;
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: videoSize.width <= 0 ? 16 : videoSize.width,
            height: videoSize.height <= 0 ? 9 : videoSize.height,
            child: VideoPlayer(controller),
          ),
        ),
      ),
    );
  }
}

/// The whole picture in the artwork's square, with two glass buttons:
/// back to the artwork, full screen.
class _FramedVideo extends StatelessWidget {
  const _FramedVideo({
    required this.controller,
    required this.size,
    required this.radius,
  });

  final VideoPlayerController controller;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final strings = ClipStrings.of(context);
    final ratio = controller.value.aspectRatio <= 0
        ? 16 / 9
        : controller.value.aspectRatio;
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: AspectRatio(
          aspectRatio: ratio,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 40,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  VideoPlayer(controller),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Row(
                      children: [
                        OndeaGlassRoundButton(
                          icon: Icons.image_rounded,
                          tooltip: strings.showArtwork,
                          onTap: OndeaClipVideo.instance.stop,
                        ),
                        const SizedBox(width: 8),
                        OndeaGlassRoundButton(
                          icon: Icons.fullscreen_rounded,
                          tooltip: strings.fullScreen,
                          onTap: () => openClipFullScreen(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Clip" in frosted glass on the artwork: the song has a video to watch.
class _ClipChip extends StatelessWidget {
  const _ClipChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = ClipStrings.of(context);
    return Semantics(
      button: true,
      label: strings.showVideo,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: Colors.black.withValues(alpha: 0.34),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.3),
                  width: 0.8,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 7, 13, 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.play_circle_fill_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      strings.clipChip,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small round button of frosted glass, for use over pictures.
class OndeaGlassRoundButton extends StatelessWidget {
  const OndeaGlassRoundButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 38,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ClipOval(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.32),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.28),
                  width: 0.8,
                ),
              ),
              child: SizedBox.square(
                dimension: size,
                child: Icon(icon, color: Colors.white, size: size * 0.55),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The phone's own orientation rule (OngakuShell): phones stay in
/// portrait, larger screens turn freely.
void ondeaRestoreOrientations(Size screen) {
  SystemChrome.setPreferredOrientations(
    screen.shortestSide < 600
        ? const [DeviceOrientation.portraitUp]
        : const <DeviceOrientation>[],
  );
}

bool _fullScreenOpen = false;

/// The clip in full screen, turning with the phone, over everything.
/// Only once: a second tap while it is open does nothing.
Future<void> openClipFullScreen(BuildContext context) async {
  if (_fullScreenOpen) return;
  _fullScreenOpen = true;
  try {
    await _pushClipFullScreen(context);
  } finally {
    _fullScreenOpen = false;
  }
}

Future<void> _pushClipFullScreen(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(ondeaVideoRoute(context, (_) => const _ClipFullScreenPage()));

/// Breeze 2.1: the player and the video cross-fade both ways (no cut), so
/// what is on screen never jumps and the way back is the way in (Orikami).
/// The picture settles from a touch smaller, like the app's glass.
PageRoute<void> ondeaVideoRoute(BuildContext context, WidgetBuilder builder) {
  final reduced = OngakuMotion.reduced(context);
  return PageRouteBuilder<void>(
    transitionDuration: reduced ? OngakuMotion.fast : OngakuMotion.slow,
    reverseTransitionDuration: reduced
        ? OngakuMotion.fast
        : OngakuMotion.medium,
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: OngakuMotion.curve,
        reverseCurve: OngakuMotion.curveIn,
      ),
      child: reduced
          ? child
          : ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: OngakuMotion.settle,
                  reverseCurve: OngakuMotion.settleBack,
                ),
              ),
              child: child,
            ),
    ),
  );
}

class _ClipFullScreenPage extends StatefulWidget {
  const _ClipFullScreenPage();

  @override
  State<_ClipFullScreenPage> createState() => _ClipFullScreenPageState();
}

class _ClipFullScreenPageState extends State<_ClipFullScreenPage> {
  Size? _screen;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screen ??= MediaQuery.sizeOf(context);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final screen = _screen;
    if (screen != null) ondeaRestoreOrientations(screen);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.valueOrNull,
      builder: (context, snapshot) {
        final item = snapshot.data;
        return _FullScreenShell(
          title: item?.title ?? '',
          subtitle: item?.artist ?? '',
          onClose: () => Navigator.of(context).pop(),
          video: item == null
              ? const SizedBox.shrink()
              : LayoutBuilder(
                  builder: (context, c) => OndeaClipFrame(
                    metadata: item,
                    size: c.biggest.shortestSide,
                    borderRadius: 0,
                    fullScreen: true,
                    artwork: const SizedBox.shrink(),
                  ),
                ),
          playing: audioHandler.playbackState.map((s) => s.playing).distinct(),
          onPlayPause: (playing) =>
              playing ? audioHandler.pause() : audioHandler.play(),
          positions: audioHandler.positionDataStream,
          onSeek: audioHandler.seek,
        );
      },
    );
  }
}

/// Black page, the picture in the middle, controls in glass that hide
/// after a few seconds and come back on a tap.
class _FullScreenShell extends StatefulWidget {
  const _FullScreenShell({
    required this.title,
    required this.subtitle,
    required this.onClose,
    required this.video,
    required this.playing,
    required this.onPlayPause,
    this.positions,
    this.onSeek,
    this.live = false,
    this.canPlay = true,
  });

  final String title;
  final String subtitle;
  final VoidCallback onClose;
  final Widget video;
  final Stream<bool> playing;
  final ValueChanged<bool> onPlayPause;
  final Stream<PositionData>? positions;
  final ValueChanged<Duration>? onSeek;
  final bool live;

  /// Breeze 3.1: false while there is nothing to play (the live failed).
  final bool canPlay;

  @override
  State<_FullScreenShell> createState() => _FullScreenShellState();
}

class _FullScreenShellState extends State<_FullScreenShell>
    with SingleTickerProviderStateMixin {
  bool _controls = true;
  Timer? _hide;

  /// Right after the video opens, a tap anywhere goes back: it may have
  /// opened by mistake (Orikami). Then a tap shows or hides the controls.
  bool _justOpened = true;
  Timer? _grace;

  /// How far a finger pulled the video down, in points.
  late final _pull = AnimationController.unbounded(vsync: this);

  /// How long a tap goes back after the video opens.
  static const grace = Duration(milliseconds: 2500);

  @override
  void initState() {
    super.initState();
    _scheduleHide();
    _grace = Timer(grace, () {
      if (mounted) setState(() => _justOpened = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    _grace?.cancel();
    _pull.dispose();
    super.dispose();
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  void _toggle() {
    if (_justOpened) {
      widget.onClose();
      return;
    }
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  void _pullBy(double dy) => _pull.value = math.max(0, _pull.value + dy);

  void _letGo(double velocity) {
    if (_pull.value > 120 || velocity > 700) {
      HapticFeedback.selectionClick();
      widget.onClose();
    } else {
      _pull.animateTo(
        0,
        duration: OngakuMotion.medium,
        curve: OngakuMotion.settle,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ClipStrings.of(context);
    final height = MediaQuery.sizeOf(context).height;
    final reduced = OngakuMotion.reduced(context);
    final shown = _controls || _justOpened;
    final controls = IgnorePointer(
      ignoring: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: OngakuMotion.of(context, OngakuMotion.medium),
        curve: OngakuMotion.curve,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                AnimatedSlide(
                  offset: shown || reduced
                      ? Offset.zero
                      : const Offset(0, -0.3),
                  duration: OngakuMotion.medium,
                  curve: OngakuMotion.settle,
                  child: Row(
                    children: [
                      // Always there with the controls: the way back.
                      OndeaGlassRoundButton(
                        key: const ValueKey('ondea-video-close'),
                        icon: Icons.keyboard_arrow_down_rounded,
                        tooltip: strings.exitFullScreen,
                        size: 44,
                        onTap: widget.onClose,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              widget.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.live) _LiveBadge(label: strings.live),
                    ],
                  ),
                ),
                const Spacer(),
                AnimatedSwitcher(
                  duration: OngakuMotion.of(context, OngakuMotion.medium),
                  child: _justOpened
                      ? _Hint(text: MotionStrings.of(context).tapToGoBack)
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 14),
                AnimatedSlide(
                  offset: shown || reduced ? Offset.zero : const Offset(0, 0.3),
                  duration: OngakuMotion.medium,
                  curve: OngakuMotion.settle,
                  child: Row(
                    children: [
                      if (widget.canPlay)
                        StreamBuilder<bool>(
                          stream: widget.playing,
                          builder: (context, snapshot) {
                            final playing = snapshot.data ?? false;
                            return OndeaGlassRoundButton(
                              size: 48,
                              icon: playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              onTap: () {
                                widget.onPlayPause(playing);
                                _scheduleHide();
                              },
                            );
                          },
                        ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: widget.positions != null
                            ? _Scrubber(
                                positions: widget.positions!,
                                onSeek: (d) {
                                  widget.onSeek?.call(d);
                                  _scheduleHide();
                                },
                              )
                            : const SizedBox.shrink(),
                      ),
                      const SizedBox(width: 14),
                      OndeaGlassRoundButton(
                        key: const ValueKey('ondea-video-exit'),
                        icon: Icons.fullscreen_exit_rounded,
                        tooltip: strings.exitFullScreen,
                        onTap: widget.onClose,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        // Swipe down to go back: the picture follows the finger.
        onVerticalDragUpdate: (d) => _pullBy(d.delta.dy),
        onVerticalDragEnd: (d) => _letGo(d.primaryVelocity ?? 0),
        child: AnimatedBuilder(
          animation: _pull,
          builder: (context, child) {
            final share = (_pull.value / (height * 0.6)).clamp(0.0, 1.0);
            return Opacity(
              opacity: 1 - share * 0.5,
              child: Transform.translate(
                offset: Offset(0, _pull.value),
                child: Transform.scale(scale: 1 - share * 0.12, child: child),
              ),
            );
          },
          child: Stack(
            children: [
              Positioned.fill(child: Center(child: widget.video)),
              Positioned.fill(child: controls),
            ],
          ),
        ),
      ),
    );
  }
}

/// A short line on glass, for a moment.
class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: Colors.black.withValues(alpha: 0.4),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.24),
              width: 0.8,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: const Color(0xFFFF2D55).withValues(alpha: 0.9),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    ),
  );
}

class _Scrubber extends StatefulWidget {
  const _Scrubber({required this.positions, required this.onSeek});

  final Stream<PositionData> positions;
  final ValueChanged<Duration> onSeek;

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PositionData>(
      stream: widget.positions,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final total = data?.duration.inMilliseconds ?? 0;
        final now = data?.position.inMilliseconds ?? 0;
        final value =
            _dragging ?? (total <= 0 ? 0.0 : (now / total).clamp(0.0, 1.0));
        return SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: Colors.white,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.25),
            thumbColor: Colors.white,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: value,
            onChanged: total <= 0 ? null : (v) => setState(() => _dragging = v),
            onChangeEnd: (v) {
              setState(() => _dragging = null);
              widget.onSeek(Duration(milliseconds: (v * total).round()));
            },
          ),
        );
      },
    );
  }
}

/// A radio's live video in full screen, with its own sound: the radio's
/// stream pauses meanwhile (the two can't be in step) and plays again on
/// close.
Future<void> openLiveVideo(
  BuildContext context, {
  required String title,
  required Future<Uri> Function() url,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    ondeaVideoRoute(context, (_) => _LiveVideoPage(title: title, url: url)),
  );
}

/// Breeze 3.1: how long a live video may take to start before the page
/// says so (tests shorten it).
@visibleForTesting
Duration breezeLiveVideoStartLimit = const Duration(seconds: 20);

/// Makes the player of a live video (tests give a fake).
@visibleForTesting
VideoPlayerController Function(Uri url) breezeLiveVideoController =
    VideoPlayerController.networkUrl;

class _LiveVideoPage extends StatefulWidget {
  const _LiveVideoPage({required this.title, required this.url});

  final String title;
  final Future<Uri> Function() url;

  @override
  State<_LiveVideoPage> createState() => _LiveVideoPageState();
}

class _LiveVideoPageState extends State<_LiveVideoPage> {
  VideoPlayerController? _video;
  bool _failed = false;
  bool _radioWasPlaying = false;
  Size? _screen;
  final _playing = StreamController<bool>.broadcast();

  /// Breeze 3.1: the try under way; a late answer of an older one (after
  /// the time limit or « Réessayer ») is stopped, never shown.
  int _attempt = 0;
  Timer? _limit;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    _radioWasPlaying = audioHandler.audioPlayer.playing;
    if (_radioWasPlaying) unawaited(audioHandler.pause());
    unawaited(_load());
  }

  Future<void> _load() async {
    final attempt = ++_attempt;
    // Breeze 3.1: a live that never starts (no network, a stalled stream)
    // ends on a message with « Réessayer », not an endless spinner.
    _limit?.cancel();
    _limit = Timer(breezeLiveVideoStartLimit, () {
      if (mounted && attempt == _attempt) _fail('timeout');
    });
    VideoPlayerController? video;
    try {
      final url = await widget.url();
      if (!mounted || attempt != _attempt) return;
      final loading = video = breezeLiveVideoController(url);
      await loading.initialize();
      if (mounted && attempt == _attempt) {
        loading.addListener(() {
          if (!_playing.isClosed) _playing.add(loading.value.isPlaying);
          // Breeze 3.1: the stream broke after it started.
          if (loading.value.hasError &&
              identical(loading, _video) &&
              mounted &&
              !_failed) {
            _fail(loading.value.errorDescription ?? 'error');
          }
        });
        await loading.play();
      }
      // Breeze 3.0.3: closed while the video was starting: it is stopped
      // (it kept playing its sound behind the app, with nothing to stop
      // it: dispose() only knows a video that reached the screen).
      if (!mounted || attempt != _attempt) {
        await loading.dispose();
        return;
      }
      _limit?.cancel();
      setState(() => _video = loading);
    } catch (error) {
      if (!identical(video, _video)) unawaited(video?.dispose());
      if (mounted && attempt == _attempt) _fail(error);
    }
  }

  void _fail(Object reason) {
    logger.log('Breeze radio: live video did not start', error: reason);
    _limit?.cancel();
    _attempt++;
    setState(() => _failed = true);
  }

  void _retry() {
    final old = _video;
    _video = null;
    if (old != null) unawaited(old.dispose());
    setState(() => _failed = false);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screen ??= MediaQuery.sizeOf(context);
  }

  @override
  void dispose() {
    _limit?.cancel();
    unawaited(_video?.dispose());
    unawaited(_playing.close());
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final screen = _screen;
    if (screen != null) ondeaRestoreOrientations(screen);
    if (_radioWasPlaying) unawaited(audioHandler.play());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ClipStrings.of(context);
    final video = _video;
    return _FullScreenShell(
      title: widget.title,
      subtitle: strings.liveVideo,
      live: true,
      canPlay: !_failed,
      onClose: () => Navigator.of(context).pop(),
      playing: _playing.stream,
      onPlayPause: (playing) => playing ? video?.pause() : video?.play(),
      video: _failed
          ? _LiveFailed(onRetry: _retry)
          : video != null
          ? AspectRatio(
              aspectRatio: video.value.aspectRatio <= 0
                  ? 16 / 9
                  : video.value.aspectRatio,
              child: VideoPlayer(video),
            )
          : const SizedBox.square(dimension: 40, child: Spinner()),
    );
  }
}

/// Breeze 3.1: the live did not start (no network, the station's stream
/// down, too long): the app's empty message on the black page, with
/// « Réessayer ».
class _LiveFailed extends StatelessWidget {
  const _LiveFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = ReseauStrings.of(context);
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          brightness: Brightness.dark,
          onSurface: Colors.white,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: OndeaEmptyMessage(
            key: const ValueKey('breeze-live-failed'),
            icon: Icons.live_tv_rounded,
            title: strings.liveFailedTitle,
            body: strings.liveFailedBody,
            action: strings.liveRetry,
            onAction: onRetry,
          ),
        ),
      ),
    );
  }
}
