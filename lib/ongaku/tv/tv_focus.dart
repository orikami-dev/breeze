/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: the remote control on a TV.
///
/// * [BreezeTvLayer], above the whole app (MaterialApp's builder): on a TV
///   only, a slightly larger text, Flutter's directional navigation mode,
///   a glass ring around whatever the remote has selected (drawn once, over
///   everything, so every page gets it without being touched), and the
///   remote's search key (voice search, then the Search tab).
/// * [BreezeTvFocusable]: makes a widget that only listens to taps (a
///   GestureDetector) reachable with the arrows and OK on a TV; the very
///   same widget elsewhere.
///
/// The arrows move between focusable widgets with Flutter's own directional
/// traversal (WidgetsApp's default shortcuts), OK activates them
/// (ActivateIntent), Back goes back (the shell's PopScope).
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/credits/search_request.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart'
    show BreezeTvTransport, breezeTvSeekBy, breezeTvSeekStep;
import 'package:musify/ongaku/tv/tv_shell.dart' show breezeTvFirstFocus;
import 'package:musify/ongaku/tv/tv_widgets.dart' show breezeTvDrawsOwnFocus;
import 'package:musify/services/router_service.dart';

/// On a TV, [child] becomes focusable and OK runs [onTap]; elsewhere it is
/// returned as it is. For widgets built on a bare GestureDetector (Material
/// buttons and InkWells are focusable already).
class BreezeTvFocusable extends StatelessWidget {
  const BreezeTvFocusable({
    super.key,
    required this.child,
    required this.onTap,
    this.autofocus = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: BreezeTv.active,
      child: child,
      builder: (context, tv, child) {
        final onTap = this.onTap;
        if (!tv || onTap == null) return child!;
        return FocusableActionDetector(
          autofocus: autofocus,
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                onTap();
                return null;
              },
            ),
          },
          child: child!,
        );
      },
    );
  }
}

/// Above the whole app: nothing on a phone; on a TV, the 10-foot text, the
/// focus ring and the search key.
class BreezeTvLayer extends StatelessWidget {
  const BreezeTvLayer({super.key, required this.child});

  final Widget child;

  /// Breeze 3.1.1: the TV's safe area on a screen of [size]: 5 % of each
  /// side (Android TV's overscan margins; 48 x 27 dp at 960 x 540).
  static EdgeInsets safeInsets(Size size) => EdgeInsets.symmetric(
    horizontal: (size.width * 0.05).roundToDouble(),
    vertical: (size.height * 0.05).roundToDouble(),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: BreezeTv.active,
      child: child,
      builder: (context, tv, child) {
        if (!tv) return child!;
        final media = MediaQuery.of(context);
        // Breeze 3.1.1: the TV's safe area (overscan) for every page,
        // sheet and dialog: what reads the screen's insets keeps 5 % of the
        // screen free on each side, as if the TV's edges were bars.
        final safe = BreezeTvLayer.safeInsets(media.size);
        EdgeInsets atLeast(EdgeInsets insets) => EdgeInsets.fromLTRB(
          insets.left < safe.left ? safe.left : insets.left,
          insets.top < safe.top ? safe.top : insets.top,
          insets.right < safe.right ? safe.right : insets.right,
          insets.bottom < safe.bottom ? safe.bottom : insets.bottom,
        );
        return MediaQuery(
          data: media.copyWith(
            padding: atLeast(media.padding),
            viewPadding: atLeast(media.viewPadding),
            navigationMode: NavigationMode.directional,
            // Breeze 3.1.1: the system's « remove animations », which the
            // app's helpers follow (sheets and dialogs as a short fade, still
            // artwork, the cover's colour at once): see BreezeTvMotion.
            disableAnimations: true,
            textScaler: TextScaler.linear(
              media.textScaler.scale(16) / 16 * BreezeTv.textScale,
            ),
          ),
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: BreezeTvFocusRing(child: child!),
          ),
        );
      },
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    // tv10: the remote's media keys, wherever the remote is.
    if (breezeTvMediaKey(key, repeat: event is KeyRepeatEvent)) {
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.browserSearch) {
      final context = node.context;
      if (context != null) unawaited(breezeTvVoiceSearch(context));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

/// Breeze 3.0 (tv10): the media keys of a TV remote: ⏯ (and ▶, ⏸, ⏹),
/// ⏭, ⏮, ⏩ and ⏪ (10 s, again while held). True when [key] is one.
bool breezeTvMediaKey(LogicalKeyboardKey key, {bool repeat = false}) {
  if (key == LogicalKeyboardKey.mediaFastForward) {
    unawaited(breezeTvSeekBy(breezeTvSeekStep));
    return true;
  }
  if (key == LogicalKeyboardKey.mediaRewind) {
    unawaited(breezeTvSeekBy(-breezeTvSeekStep));
    return true;
  }
  final toggle = key == LogicalKeyboardKey.mediaPlayPause;
  final play = key == LogicalKeyboardKey.mediaPlay;
  final pause =
      key == LogicalKeyboardKey.mediaPause ||
      key == LogicalKeyboardKey.mediaStop;
  final next = key == LogicalKeyboardKey.mediaTrackNext;
  final previous = key == LogicalKeyboardKey.mediaTrackPrevious;
  if (!toggle && !play && !pause && !next && !previous) return false;
  // Held: once is enough.
  if (repeat) return true;
  final transport = BreezeTvTransport.instance;
  if (next) {
    unawaited(transport.next());
  } else if (previous) {
    unawaited(transport.previous());
  } else if (play || (toggle && !transport.playing)) {
    unawaited(transport.play());
  } else {
    unawaited(transport.pause());
  }
  return true;
}

/// The remote's search key: Android's speech recognition, then the words
/// searched in the Search tab (or the Search tab alone when nothing was
/// heard or no recognition service is installed).
Future<void> breezeTvVoiceSearch(BuildContext context) async {
  final locale = Localizations.maybeLocaleOf(context);
  final prompt = TvStrings.of(context).voicePrompt;
  String? text;
  if (await OndeaVoiceSearch.isAvailable()) {
    text = await OndeaVoiceSearch.listen(
      languageTag: locale?.toLanguageTag(),
      prompt: prompt,
    );
  }
  NavigationManager.router.go(NavigationManager.searchPath);
  if (text != null && text.isNotEmpty) ondeaSearchRequest.value = text;
}

/// Draws the glass focus ring around the widget the remote has selected.
/// Follows focus changes and scrolling; draws nothing while the app is
/// used by touch or a mouse (FocusHighlightMode.touch).
class BreezeTvFocusRing extends StatefulWidget {
  const BreezeTvFocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<BreezeTvFocusRing> createState() => _BreezeTvFocusRingState();
}

class _BreezeTvFocusRingState extends State<BreezeTvFocusRing> {
  final _rect = ValueNotifier<Rect?>(null);
  final _layerKey = GlobalKey();
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_modeChanged);
    _changed();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_changed);
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    _rect.dispose();
    super.dispose();
  }

  void _modeChanged(FocusHighlightMode mode) => _changed();

  /// Measured after the frame: the focused widget may just have been
  /// scrolled into view or laid out.
  void _changed() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _rect.value = _measure();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  Rect? _measure() {
    final node = FocusManager.instance.primaryFocus;
    // tv10: a sheet, a dialog or a page just opened holds the remote
    // itself: the remote goes to its first button, so it is never lost.
    if (node is FocusScopeNode && node.context != null) {
      final route = ModalRoute.of(node.context!);
      if (route != null && route.isCurrent && !route.isFirst) {
        breezeTvFirstFocus(node)?.requestFocus();
      }
    }
    if (FocusManager.instance.highlightMode == FocusHighlightMode.touch) {
      return null;
    }
    // Cards and buttons draw their own focus.
    if (breezeTvDrawsOwnFocus(node)) return null;
    final rect = breezeTvRingRect(node, MediaQuery.sizeOf(context));
    if (rect == null) return null;
    // From the screen to this layer (the same, unless something above
    // moved it).
    final box = _layerKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return rect;
    return rect.shift(-box.localToGlobal(Offset.zero));
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        _changed();
        return false;
      },
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _changed();
          return false;
        },
        child: Stack(
          key: _layerKey,
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<Rect?>(
                    valueListenable: _rect,
                    builder: (context, rect, _) => CustomPaint(
                      painter: BreezeTvRingPainter(
                        rect: rect,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where the ring goes for [node], in screen coordinates, or null when no
/// ring should show: nothing focused, a whole scope or page (a ring around
/// the screen says nothing), or something off screen.
Rect? breezeTvRingRect(FocusNode? node, Size screen) {
  if (node == null || node is FocusScopeNode || node.context == null) {
    return null;
  }
  final Rect rect;
  try {
    rect = node.rect;
  } on Object {
    return null; // Not laid out.
  }
  if (rect.isEmpty || !rect.isFinite) return null;
  if (rect.width * rect.height > screen.width * screen.height * 0.6) {
    return null;
  }
  if (!rect.overlaps(Offset.zero & screen)) return null;
  return rect;
}

/// The ring: a soft glow of the theme's colour, a solid line of it, and a
/// thin light rim inside, like the edge of the app's glass.
class BreezeTvRingPainter extends CustomPainter {
  const BreezeTvRingPainter({required this.rect, required this.color});

  final Rect? rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = this.rect;
    if (rect == null) return;
    final outer = rect.inflate(4);
    final short = outer.shortestSide;
    // Round things (play button, artist photos) get a round ring.
    final round = (outer.width - outer.height).abs() < 6 && short <= 96;
    final radius = round ? short / 2 : (short / 2).clamp(0.0, 16.0);
    final rrect = RRect.fromRectAndRadius(outer, Radius.circular(radius));
    // Breeze 3.1.1: a wide soft line instead of a blurred glow (a blur is
    // costly for a TV's graphics chip).
    canvas
      ..drawRRect(
        rrect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      )
      ..drawRRect(
        rrect.inflate(3),
        Paint()
          ..color = color.withValues(alpha: 0.3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      )
      ..drawRRect(
        rrect.deflate(2),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(BreezeTvRingPainter old) =>
      old.rect != rect || old.color != color;
}
