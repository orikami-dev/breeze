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

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/focus/focus_logic.dart';
import 'package:musify/ongaku/focus/focus_service.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/focus_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/reveil/reveil_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of the « Concentration » page.
const breezeFocusPath = '/home/focus';

/// Home > Concentration (opened from the sleep timer's menu).
List<GoRoute> breezeFocusRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'focus',
    pageBuilder: (context, state) =>
        pushPage(child: const FocusPage(), state: state),
  ),
];

/// Breeze 2.5 « Concentration »: a Pomodoro timer with calm music. Before
/// a session: its lengths, its music and what breaks do; during it: a ring
/// that empties, the time left, and its three buttons.
class FocusPage extends StatelessWidget {
  const FocusPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = FocusStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: strings.title, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 4, margin, 24),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      BreezeFocus.session,
                      BreezeFocus.period,
                    ]),
                    builder: (context, _) {
                      final session = BreezeFocus.session.value;
                      return AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: session == null
                            ? const _Setup(key: ValueKey('setup'))
                            : _Running(
                                key: const ValueKey('running'),
                                session: session,
                              ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- setup

class _Setup extends StatefulWidget {
  const _Setup({super.key});

  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  late FocusPlan _plan;
  late FocusMusic _music;
  late FocusBreakMode _breakMode;
  late bool _custom;

  @override
  void initState() {
    super.initState();
    final choices = BreezeFocus.choices;
    _plan = choices.plan;
    _music = choices.music;
    _breakMode = choices.breakMode;
    _custom = !FocusPlan.presets.any(
      (p) => p.work == _plan.work && p.rest == _plan.rest,
    );
  }

  Future<void> _pick(FocusMusicKind kind) async {
    final strings = FocusStrings.of(context);
    final library = BreezeFocus.library;
    final items = kind == FocusMusicKind.playlist
        ? library.playlists
        : library.stations;
    final picked = await showOndeaGlassSheet<FocusMusic>(
      context,
      width: 360,
      builder: (sheet) {
        final colorScheme = Theme.of(sheet).colorScheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OndeaSheetTitle(
              kind == FocusMusicKind.playlist
                  ? strings.playlist
                  : strings.radio,
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Text(
                  kind == FocusMusicKind.playlist
                      ? strings.noPlaylist
                      : strings.noRadio,
                  style: TextStyle(
                    fontSize: 14,
                    color: colorScheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              )
            else
              OndeaMenuList(
                children: [
                  for (final item in items.take(40))
                    OndeaMenuRow(
                      icon: kind == FocusMusicKind.playlist
                          ? Icons.queue_music_rounded
                          : Icons.radio_rounded,
                      label: item.name,
                      selected: _music.kind == kind && _music.id == item.id,
                      onTap: () => Navigator.of(sheet)
                          .pop(FocusMusic(kind, id: item.id, name: item.name)),
                    ),
                ],
              ),
          ],
        );
      },
    );
    if (picked != null && mounted) setState(() => _music = picked);
  }

  Future<void> _start() async {
    final strings = FocusStrings.of(context);
    final ok = await BreezeFocus.begin(
      plan: _plan,
      music: _music,
      breakMode: _breakMode,
    );
    if (!ok && mounted && _music.kind == FocusMusicKind.calm) {
      showToast(context, strings.noCalm);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = FocusStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    String musicLabel(FocusMusicKind kind, String fallback) =>
        _music.kind == kind && _music.name.isNotEmpty ? _music.name : fallback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
          child: Text(
            strings.intro,
            style: TextStyle(
              fontSize: 15,
              height: 1.3,
              color: colorScheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
        ),
        Center(
          child: _Dial(
            progress: 0,
            phase: FocusPhase.work,
            big: _clock(Duration(minutes: _plan.work)),
            small: strings.total(_plan.total),
          ),
        ),
        BreezeFieldLabel(strings.length),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in FocusPlan.presets)
              BreezePill(
                label: strings.preset(preset.work, preset.rest),
                selected:
                    !_custom &&
                    _plan.work == preset.work &&
                    _plan.rest == preset.rest,
                onTap: () => setState(() {
                  _custom = false;
                  _plan = preset;
                }),
              ),
            BreezePill(
              label: strings.custom,
              selected: _custom,
              onTap: () => setState(() => _custom = true),
            ),
          ],
        ),
        if (_custom) ...[
          const SizedBox(height: 6),
          _Stepper(
            label: strings.work,
            value: strings.minutes(_plan.work),
            onLess: () => setState(
              () => _plan = _plan.copyWith(
                work: _plan.work - (_plan.work > 30 ? 10 : 5),
              ),
            ),
            onMore: () => setState(
              () => _plan = _plan.copyWith(
                work: _plan.work + (_plan.work >= 30 ? 10 : 5),
              ),
            ),
          ),
          _Stepper(
            label: strings.rest,
            value: strings.minutes(_plan.rest),
            onLess: () =>
                setState(() => _plan = _plan.copyWith(rest: _plan.rest - 1)),
            onMore: () =>
                setState(() => _plan = _plan.copyWith(rest: _plan.rest + 1)),
          ),
        ],
        _Stepper(
          label: strings.rounds,
          value: '${_plan.rounds}',
          onLess: () =>
              setState(() => _plan = _plan.copyWith(rounds: _plan.rounds - 1)),
          onMore: () =>
              setState(() => _plan = _plan.copyWith(rounds: _plan.rounds + 1)),
        ),
        BreezeFieldLabel(strings.music),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            BreezePill(
              label: strings.calm,
              icon: Icons.spa_rounded,
              selected: _music.kind == FocusMusicKind.calm,
              onTap: () => setState(() => _music = FocusMusic.calm),
            ),
            BreezePill(
              label: musicLabel(FocusMusicKind.playlist, strings.playlist),
              icon: Icons.queue_music_rounded,
              selected: _music.kind == FocusMusicKind.playlist,
              onTap: () => _pick(FocusMusicKind.playlist),
            ),
            BreezePill(
              label: musicLabel(FocusMusicKind.radio, strings.radio),
              icon: Icons.radio_rounded,
              selected: _music.kind == FocusMusicKind.radio,
              onTap: () => _pick(FocusMusicKind.radio),
            ),
            BreezePill(
              label: strings.keep,
              icon: Icons.music_note_rounded,
              selected: _music.kind == FocusMusicKind.keep,
              onTap: () => setState(() => _music = FocusMusic.keep),
            ),
          ],
        ),
        if (_music.kind == FocusMusicKind.calm)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(
              strings.calmBody,
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ),
        BreezeFieldLabel(strings.duringBreaks),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            BreezePill(
              label: strings.pauseMusic,
              icon: Icons.pause_rounded,
              selected: _breakMode == FocusBreakMode.pause,
              onTap: () => setState(() => _breakMode = FocusBreakMode.pause),
            ),
            BreezePill(
              label: strings.lowerMusic,
              icon: Icons.volume_down_rounded,
              selected: _breakMode == FocusBreakMode.lower,
              onTap: () => setState(() => _breakMode = FocusBreakMode.lower),
            ),
          ],
        ),
        const SizedBox(height: 22),
        BreezeBigButton(
          label: strings.start,
          icon: Icons.play_arrow_rounded,
          primary: true,
          onTap: _start,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
          child: Text(
            strings.chimeNote,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              color: colorScheme.onSurface.withValues(alpha: 0.5),
            ),
          ),
        ),
      ],
    );
  }
}

/// « Tours  –  4  + ».
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onLess,
    required this.onMore,
  });

  final String label;
  final String value;
  final VoidCallback onLess;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          BreezePill(
            label: '–',
            semanticLabel: '$label –',
            round: true,
            onTap: onLess,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 72),
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          BreezePill(
            label: '+',
            semanticLabel: '$label +',
            round: true,
            onTap: onMore,
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- running

String _clock(Duration left) {
  final seconds = (left.inMilliseconds / 1000).ceil();
  final m = seconds ~/ 60;
  final s = seconds % 60;
  if (m >= 60) {
    return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

class _Running extends StatelessWidget {
  const _Running({super.key, required this.session});

  final FocusSession session;

  @override
  Widget build(BuildContext context) {
    final strings = FocusStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final moment = session.at(BreezeFocus.clock());
    final done = moment.phase == FocusPhase.done;
    final use24 =
        MediaQuery.maybeAlwaysUse24HourFormatOf(context) ??
        strings.language != 'en';
    final end = session.endsAt;
    final endText = use24
        ? '${end.hour.toString().padLeft(2, '0')}:'
              '${end.minute.toString().padLeft(2, '0')}'
        : '${end.hour % 12 == 0 ? 12 : end.hour % 12}:'
              '${end.minute.toString().padLeft(2, '0')} '
              '${end.hour < 12 ? 'AM' : 'PM'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        const Center(child: _LiveDial()),
        const SizedBox(height: 10),
        Text(
          done
              ? strings.doneBody
              : session.paused
              ? strings.paused
              : strings.endsAt(endText),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurface.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 24),
        if (done)
          BreezeBigButton(
            label: strings.again,
            icon: Icons.replay_rounded,
            primary: true,
            onTap: () => BreezeFocus.begin(
              plan: session.plan,
              music: session.music,
              breakMode: session.breakMode,
            ),
          )
        else
          Row(
            children: [
              Expanded(
                child: BreezeBigButton(
                  label: session.paused ? strings.resume : strings.hold,
                  icon: session.paused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  onTap: session.paused ? BreezeFocus.resume : BreezeFocus.hold,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BreezeBigButton(
                  label: strings.skip,
                  icon: Icons.skip_next_rounded,
                  onTap: BreezeFocus.skip,
                ),
              ),
            ],
          ),
        const SizedBox(height: 12),
        BreezeBigButton(
          label: strings.stop,
          icon: Icons.stop_rounded,
          primary: !done,
          onTap: BreezeFocus.stop,
        ),
      ],
    );
  }
}

/// The dial of the session under way: the only part that follows the
/// seconds (a small leaf; the page itself is built again only when the
/// session changes).
class _LiveDial extends StatefulWidget {
  const _LiveDial();

  @override
  State<_LiveDial> createState() => _LiveDialState();
}

class _LiveDialState extends State<_LiveDial> {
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
    final session = BreezeFocus.session.value;
    if (session == null) return const SizedBox.shrink();
    final strings = FocusStrings.of(context);
    final moment = session.at(BreezeFocus.clock());
    final label = switch (moment.phase) {
      FocusPhase.work => strings.work,
      FocusPhase.rest => strings.rest,
      FocusPhase.done => strings.done,
    };
    return _Dial(
      progress: moment.phase == FocusPhase.done ? 1 : moment.progress,
      phase: moment.phase,
      big: moment.phase == FocusPhase.done ? '00:00' : _clock(moment.left),
      small: moment.phase == FocusPhase.done
          ? label
          : '$label · ${strings.roundOf(moment.round, session.plan.rounds)}',
    );
  }
}

/// A ring of glass that fills as the period goes, the time in its middle.
class _Dial extends StatelessWidget {
  const _Dial({
    required this.progress,
    required this.phase,
    required this.big,
    required this.small,
  });

  final double progress;
  final FocusPhase phase;
  final String big;
  final String small;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final growth = breezeTextGrowth(context);
    final width = MediaQuery.sizeOf(context).width;
    final size = (width - 80).clamp(180.0, 260.0);
    final color = phase == FocusPhase.rest
        ? colorScheme.tertiary
        : colorScheme.primary;
    return Semantics(
      label: '$small, $big',
      liveRegion: true,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _RingPainter(
              progress: progress,
              color: color,
              track: ondeaGlassFill(context, strength: 1.6),
            ),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      big,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 52,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -1,
                        color: colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    small,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.linear(math.min(growth, 1.3)),
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: color,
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

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 12.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (progress <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}
