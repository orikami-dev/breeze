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

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/l10n/reveil_strings.dart';
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/reveil/reveil_widgets.dart';
import 'package:musify/services/router_service.dart';

/// Breeze 2.5 « Réveil »: the ringing screen. The time, what plays, and
/// two large buttons: « Arrêter » and « Répéter ».
///
/// It shows over the lock screen (Android lets the app's window through
/// only while an alarm rings), so it covers the whole app and cannot be
/// left: the only ways out are its two buttons.
class ReveilRingPage extends StatelessWidget {
  const ReveilRingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = ReveilStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        body: DecoratedBox(
          // A glow of the theme's colour, as if the sun came up behind
          // the glass. One gradient: nothing to blur, nothing to animate.
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.55),
              radius: 1.15,
              colors: [
                Color.alphaBlend(
                  colorScheme.primary.withValues(alpha: 0.34),
                  colorScheme.surface,
                ),
                Color.alphaBlend(
                  colorScheme.primary.withValues(alpha: 0.1),
                  colorScheme.surface,
                ),
                colorScheme.surface,
              ],
              stops: const [0, 0.55, 1],
            ),
          ),
          child: SafeArea(
            minimum: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: ValueListenableBuilder<ReveilRing?>(
              valueListenable: BreezeReveil.ringing,
              builder: (context, ring, _) => LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _Top(ring: ring, strings: strings),
                            Padding(
                              padding: const EdgeInsets.only(top: 28),
                              child: _Buttons(ring: ring, strings: strings),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Top extends StatelessWidget {
  const _Top({required this.ring, required this.strings});

  final ReveilRing? ring;
  final ReveilStrings strings;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ring = this.ring;
    final use24 =
        MediaQuery.maybeAlwaysUse24HourFormatOf(context) ??
        strings.language != 'en';
    final song = ring == null
        ? ''
        : ring.phase == 'held'
        ? strings.held
        : ring.title.isNotEmpty
        ? ring.title
        : ring.phase == 'native'
        ? strings.phoneSound
        : strings.starting;
    final by = ring?.title.isNotEmpty == true ? ring!.artist : '';
    return Column(
      children: [
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.alarm_rounded, size: 20, color: colorScheme.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                ring == null
                    ? strings.title
                    : '${strings.title} · '
                          '${strings.clock(ring.hour, ring.minute, use24: use24)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _Clock(use24: use24, strings: strings),
        const SizedBox(height: 26),
        // What plays, on a pane of glass.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: ShapeDecoration(
            color: ondeaGlassFill(context, strength: 1.2),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: ondeaGlassHairline(context)),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.music_note_rounded,
                size: 22,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        by.isNotEmpty ? by : (ring?.label ?? ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          color: colorScheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The time it is, large. The only part of the screen that changes by
/// itself: it rebuilds once a second, alone.
class _Clock extends StatefulWidget {
  const _Clock({required this.use24, required this.strings});

  final bool use24;
  final ReveilStrings strings;

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final now = BreezeReveil.clock();
    final width = MediaQuery.sizeOf(context).width;
    return RepaintBoundary(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          widget.strings.clock(now.hour, now.minute, use24: widget.use24),
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: math.min(104, width * 0.27),
            height: 1,
            fontWeight: FontWeight.w300,
            letterSpacing: -2,
            color: colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.ring, required this.strings});

  final ReveilRing? ring;
  final ReveilStrings strings;

  @override
  Widget build(BuildContext context) {
    final ring = this.ring;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ring != null && ring.snoozable) ...[
          BreezeBigButton(
            label: strings.snoozeFor(ring.snoozeMinutes),
            icon: Icons.snooze_rounded,
            height: 64,
            onTap: BreezeReveil.snoozeRing,
          ),
          const SizedBox(height: 14),
        ],
        BreezeBigButton(
          label: strings.stop,
          icon: Icons.alarm_off_rounded,
          primary: true,
          height: 72,
          onTap: BreezeReveil.stopRing,
        ),
      ],
    );
  }
}

/// Puts the ringing screen over the app while an alarm rings, and takes
/// it away when it ends.
abstract final class ReveilRingPresenter {
  static Route<void>? _route;
  static Timer? _retry;
  static int _tries = 0;

  static void attach() {
    BreezeReveil.ringing.removeListener(_changed);
    BreezeReveil.ringing.addListener(_changed);
    _changed();
  }

  static void _changed() {
    final ringing = BreezeReveil.ringing.value != null;
    if (ringing && _route == null) {
      _tries = 0;
      _show();
    } else if (!ringing) {
      _retry?.cancel();
      final route = _route;
      _route = null;
      if (route != null && route.isActive) {
        route.navigator?.removeRoute(route);
      }
    }
  }

  static void _show() {
    _retry?.cancel();
    if (BreezeReveil.ringing.value == null || _route != null) return;
    final navigator = NavigationManager.parentNavigatorKey.currentState;
    if (navigator == null) {
      // The app is still starting (the alarm launched it).
      if (_tries++ < 60) {
        _retry = Timer(const Duration(milliseconds: 250), _show);
      }
      return;
    }
    final route = PageRouteBuilder<void>(
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => const ReveilRingPage(),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    _route = route;
    unawaited(
      navigator.push(route).whenComplete(() {
        if (identical(_route, route)) _route = null;
      }),
    );
  }
}
