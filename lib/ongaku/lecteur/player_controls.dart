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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/cast/cast_binding.dart'; // Breeze 3.0
import 'package:musify/ongaku/cast/cast_controller.dart';
import 'package:musify/ongaku/cast/cast_switcher.dart';
import 'package:musify/ongaku/credits/credits_sheet.dart';
import 'package:musify/ongaku/filtres/filtres_actions.dart';
import 'package:musify/ongaku/focus/focus_page.dart' show breezeFocusPath;
import 'package:musify/ongaku/l10n/cast_strings.dart';
import 'package:musify/ongaku/l10n/credits_strings.dart';
import 'package:musify/ongaku/l10n/dj_strings.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/l10n/focus_strings.dart';
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/l10n/lecture_strings.dart';
import 'package:musify/ongaku/l10n/mix_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/lecteur/playback_rate.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart' show OndeaTextAction;
import 'package:musify/ongaku/lecteur/share_card.dart';
import 'package:musify/ongaku/lecteur/sleep_clock.dart';
import 'package:musify/ongaku/lecteur/smart_sleep.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart';
import 'package:musify/ongaku/navigation/ondea_links.dart';
import 'package:musify/ongaku/screens/ongaku_sound_page.dart' show outputLabel;
import 'package:musify/ongaku/sound/ondea_sound_page.dart' show ondeaSoundPath;
import 'package:musify/ongaku/sound/player_bridge.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/widgets/ongaku_popover.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:ongaku_sound/ongaku_sound.dart';
import 'package:rxdart/rxdart.dart';

const _white = Colors.white;
Color _whiteA(double a) => Colors.white.withValues(alpha: a);

/// A key of the player's bottom row: an icon, or a short text (minutes
/// left, speed) when [label] is set; white when [on].
class OndeaSquareButton extends StatelessWidget {
  const OndeaSquareButton({
    super.key,
    required this.icon,
    required this.on,
    required this.onTap,
    this.tooltip,
    this.label,
  });

  final IconData icon;
  final bool on;
  final VoidCallback? onTap;
  final String? tooltip;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = on
        ? Colors.black.withValues(alpha: 0.75)
        : _whiteA(enabled ? 0.85 : 0.3);
    final label = this.label;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: on,
      label: [?tooltip, ?label].join(', '),
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip ?? '',
        excludeFromSemantics: true,
        // Breeze 3.0: reachable with a TV remote.
        child: BreezeTvFocusable(
          onTap: onTap,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled
                ? () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  }
                : null,
            child: AnimatedContainer(
              duration: OngakuMotion.quick,
              curve: OngakuMotion.curve,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
              padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 7),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? _whiteA(0.85) : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
              ),
              child: AnimatedSwitcher(
                duration: OngakuMotion.quick,
                child: label == null
                    ? Icon(icon, key: ValueKey(icon), size: 26, color: color)
                    : FittedBox(
                        key: ValueKey(label),
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          maxLines: 1,
                          style: TextStyle(
                            color: color,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            fontFeatures: const [FontFeature.tabularFigures()],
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

// ------------------------------------------------------------ output

IconData ondeaOutputIcon(OutputType type) => switch (type) {
  OutputType.speaker => Icons.speaker_group_rounded,
  OutputType.car => Icons.directions_car_rounded,
  OutputType.wired => Icons.headphones_rounded,
  OutputType.bluetooth => Icons.headphones_rounded,
};

/// Breeze 3.0 « Diffuser »: the output list (this phone, Bluetooth and
/// more, the TVs and speakers of the Wi-Fi; lib/ongaku/cast/).
Future<void> openOndeaOutputSwitcher(BuildContext context) =>
    showBreezeCastSwitcher(
      context,
      controller: breezeCastController,
      phoneOutput: outputLabel(
        OngakuStrings.of(context),
        OngakuSoundEngine.route.value,
      ),
      otherOutputs: kIsWeb || defaultTargetPlatform != TargetPlatform.android
          ? null
          : () => unawaited(openOndeaSystemOutputs(context)),
    );

/// Opens Android's media output panel (phone, earbuds, speakers), or the
/// Bluetooth settings on older phones; says where to look otherwise.
Future<void> openOndeaSystemOutputs(BuildContext context) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final strings = LecteurStrings.of(context);
  final opened = await OndeaPlayerBridge.showOutputSwitcher();
  if (opened == OutputSwitcher.none && overlay.mounted) {
    showOndeaBanner(
      overlay,
      strings.outputHint,
      icon: Icons.speaker_group_rounded,
    );
  }
}

/// "Sortie audio": its icon follows the output in use.
class OndeaOutputButton extends StatelessWidget {
  const OndeaOutputButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CastSession?>(
      valueListenable: BreezeCast.session, // Breeze 3.0: TV or speaker
      builder: (context, cast, _) => ValueListenableBuilder<OutputRoute>(
        valueListenable: OngakuSoundEngine.route,
        builder: (context, route, _) => OndeaSquareButton(
          icon: cast != null
              ? Icons.cast_connected_rounded
              : ondeaOutputIcon(route.type),
          on: cast != null,
          tooltip:
              '${LecteurStrings.of(context).audioOutput}: '
              '${cast != null ? cast.device.name : outputLabel(OngakuStrings.of(context), route)}',
          onTap: () => unawaited(openOndeaOutputSwitcher(context)),
        ),
      ),
    );
  }
}

/// The name of the output, under the volume, when the music does not play
/// on the phone itself: "Écouteurs Bluetooth", a car, a speaker's name.
class OndeaOutputCaption extends StatelessWidget {
  const OndeaOutputCaption({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CastSession?>(
      valueListenable: BreezeCast.session, // Breeze 3.0: « Sur Salon »
      builder: (context, cast, _) => ValueListenableBuilder<OutputRoute>(
        valueListenable: OngakuSoundEngine.route,
        builder: (context, route, _) {
          final away = cast != null || route.type != OutputType.speaker;
          final name = cast != null
              ? CastStrings.of(context).playingOn(cast.device.name)
              : outputLabel(OngakuStrings.of(context), route);
          final icon = cast != null
              ? castDeviceIcon(cast.device)
              : ondeaOutputIcon(route.type);
          return AnimatedSize(
            duration: OngakuMotion.medium,
            curve: OngakuMotion.curve,
            alignment: Alignment.topCenter,
            child: !away
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(
                      button: true,
                      label: LecteurStrings.of(context).playingOn(name),
                      excludeSemantics: true,
                      child: GestureDetector(
                        onTap: () =>
                            unawaited(openOndeaOutputSwitcher(context)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 15, color: _whiteA(0.72)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _whiteA(0.72),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------ sleep timer

/// "Minuteur": shows the time left while it runs.
class OndeaSleepButton extends StatefulWidget {
  const OndeaSleepButton({super.key});

  @override
  State<OndeaSleepButton> createState() => _OndeaSleepButtonState();
}

class _OndeaSleepButtonState extends State<OndeaSleepButton> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Desktops: the timer starts with the first player shown.
    OndeaSmartSleep.start(audioHandler);
    OndeaSleepClock.state.addListener(_onState);
    _onState();
  }

  void _onState() {
    _tick?.cancel();
    _tick = null;
    if (OndeaSleepClock.state.value is SleepAt) {
      // The time left goes down on its own: every second in the last
      // minutes, else every 15 seconds. Only this key rebuilds.
      _tick = Timer.periodic(const Duration(seconds: 1), (t) {
        final state = OndeaSleepClock.state.value;
        if (state is! SleepAt) return;
        final left = state.endsAt.difference(DateTime.now());
        if (left < const Duration(minutes: 2) || t.tick % 15 == 0) {
          if (mounted) setState(() {});
        }
      });
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    OndeaSleepClock.state.removeListener(_onState);
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    final lecture = LectureStrings.of(context);
    final state = OndeaSleepClock.state.value;
    final label = switch (state) {
      SleepAt() => OndeaSleepPlan.shortLeft(
        state.endsAt.difference(DateTime.now()),
      ),
      SleepAtEndOfSong() => strings.sleepEndShort,
      SleepAtEndOfQueue() => lecture.sleepListShort,
      SleepOff() => null,
    };
    return RepaintBoundary(
      child: OndeaSquareButton(
        icon: Icons.bedtime_rounded,
        on: state is! SleepOff,
        label: label,
        tooltip: strings.sleepTimer,
        onTap: () => showOndeaSleepSheet(context),
      ),
    );
  }
}

/// Lengths to choose (and a custom one), the end of the song or of the
/// list, then +5 min and Annuler while it runs.
void showOndeaSleepSheet(BuildContext anchor) {
  final strings = LecteurStrings.of(anchor);
  final lecture = LectureStrings.of(anchor);
  final overlay = Overlay.of(anchor, rootOverlay: true);
  const minutes = [5, 10, 15, 30, 45, 60, 90];
  final custom = ValueNotifier<bool>(false);

  void done(BuildContext sheet, String message, IconData icon) {
    Navigator.pop(sheet);
    showOndeaBanner(overlay, message, icon: icon);
  }

  void startTimer(BuildContext sheet, int m) {
    OndeaSmartSleep.setTimer(Duration(minutes: m));
    done(sheet, strings.sleepSet, Icons.bedtime_rounded);
  }

  unawaited(
    showOngakuPopover<void>(
      anchor,
      width: 280,
      builder: (sheet) => ValueListenableBuilder<SleepState>(
        valueListenable: OndeaSleepClock.state,
        builder: (context, state, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SheetTitle(strings.sleepTimer),
            if (state is! SleepOff)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: _SleepLeftText(state: state),
              ),
            const SizedBox(height: 10),
            if (state is! SleepOff) ...[
              _ChipGrid(
                columns: 2,
                children: [
                  if (state is SleepAt)
                    _Pill(
                      label: lecture.sleepPlusFive,
                      semanticLabel: lecture.sleepExtended,
                      onTap: OndeaSmartSleep.addFiveMinutes,
                    ),
                  _Pill(
                    label: lecture.sleepCancel,
                    onTap: () {
                      OndeaSmartSleep.cancel();
                      done(
                        sheet,
                        strings.sleepCancelled,
                        Icons.bedtime_off_rounded,
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            ValueListenableBuilder<bool>(
              valueListenable: custom,
              builder: (context, open, _) => open
                  ? _CustomLength(
                      startLabel: lecture.sleepStart,
                      lessLabel: lecture.less,
                      moreLabel: lecture.more,
                      onStart: (m) => startTimer(sheet, m),
                    )
                  : _ChipGrid(
                      children: [
                        for (final m in minutes)
                          _Pill(
                            label: OngakuStrings.of(context).minShort(m),
                            onTap: () => startTimer(sheet, m),
                          ),
                        _Pill(
                          label: lecture.sleepOther,
                          onTap: () => custom.value = true,
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 6),
            _ChipGrid(
              columns: 2,
              children: [
                _Pill(
                  label: lecture.sleepEndOfSong,
                  selected: state is SleepAtEndOfSong,
                  onTap: () {
                    OndeaSmartSleep.endOfSong();
                    done(sheet, strings.sleepSet, Icons.bedtime_rounded);
                  },
                ),
                _Pill(
                  label: lecture.sleepEndOfList,
                  semanticLabel: lecture.sleepEndOfListLong,
                  selected: state is SleepAtEndOfQueue,
                  onTap: () {
                    OndeaSmartSleep.endOfList();
                    done(sheet, strings.sleepSet, Icons.bedtime_rounded);
                  },
                ),
              ],
            ),
            // Breeze 2.5: « Concentration », the focus timer, next to the
            // sleep timer (lib/ongaku/focus/).
            const SizedBox(height: 6),
            _Pill(
              label: FocusStrings.of(context).title,
              onTap: () {
                Navigator.pop(sheet);
                final router = GoRouter.maybeOf(anchor);
                final navigator = Navigator.of(anchor, rootNavigator: true);
                if (router == null) return;
                if (navigator.canPop()) navigator.pop();
                unawaited(router.push<void>(breezeFocusPath));
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// "Encore 12 min", "Arrêt après ce titre": ticks on its own, alone.
class _SleepLeftText extends StatefulWidget {
  const _SleepLeftText({required this.state});

  final SleepState state;

  @override
  State<_SleepLeftText> createState() => _SleepLeftTextState();
}

class _SleepLeftTextState extends State<_SleepLeftText> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.state is SleepAt) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final lecture = LectureStrings.of(context);
    final text = switch (state) {
      SleepAt() => lecture.sleepLeft(
        OndeaSleepPlan.shortLeft(state.endsAt.difference(DateTime.now())),
      ),
      SleepAtEndOfQueue() => lecture.sleepAtListEnd,
      _ => LecteurStrings.of(context).sleepAtEnd,
    };
    return Text(
      text,
      style: TextStyle(
        color: _whiteA(0.6),
        fontSize: 13,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// A length of one's own: − 25 min + and Lancer.
class _CustomLength extends StatefulWidget {
  const _CustomLength({
    required this.onStart,
    required this.startLabel,
    required this.lessLabel,
    required this.moreLabel,
  });

  final ValueChanged<int> onStart;
  final String startLabel;
  final String lessLabel;
  final String moreLabel;

  @override
  State<_CustomLength> createState() => _CustomLengthState();
}

class _CustomLengthState extends State<_CustomLength> {
  int _minutes = 25;

  void _step(int sign) {
    final step = _minutes < 10 || (_minutes == 10 && sign < 0) ? 1 : 5;
    setState(() => _minutes = (_minutes + sign * step).clamp(1, 600));
  }

  Widget _round(IconData icon, String label, VoidCallback onTap) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: 34,
        height: 34,
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          color: _whiteA(0.12),
        ),
        child: Icon(icon, size: 18, color: _white),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final label = OngakuStrings.of(context).minShort(_minutes);
    return Row(
      children: [
        _round(Icons.remove_rounded, widget.lessLabel, () => _step(-1)),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        _round(Icons.add_rounded, widget.moreLabel, () => _step(1)),
        const SizedBox(width: 8),
        SizedBox(
          width: 84,
          child: _Pill(
            label: widget.startLabel,
            selected: true,
            onTap: () => widget.onStart(_minutes),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ speed, pitch

/// Pitch is changed by ExoPlayer, on Android.
bool get _pitchSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Semitones (−6 to +6) of a just_audio pitch factor.
@visibleForTesting
int semitonesOf(double pitch) =>
    pitch <= 0 ? 0 : (12 * math.log(pitch) / math.ln2).round().clamp(-6, 6);

/// just_audio pitch factor of [semitones].
@visibleForTesting
double pitchOf(int semitones) => math.pow(2, semitones / 12).toDouble();

/// Speeds are kept on a 0.05 step.
@visibleForTesting
double roundSpeed(double speed) => ((speed * 20).round() / 20).clamp(0.5, 2.0);

/// "Vitesse": shows the speed when it is not normal.
class OndeaSpeedButton extends StatelessWidget {
  const OndeaSpeedButton({super.key, required this.enabled});

  /// Off for live radio.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final player = audioHandler.audioPlayer;
    final strings = LecteurStrings.of(context);
    return StreamBuilder<(double, double)>(
      stream: Rx.combineLatest2(
        player.speedStream,
        player.pitchStream,
        (double speed, double pitch) => (speed, pitch),
      ),
      initialData: (player.speed, player.pitch),
      builder: (context, snapshot) {
        final (speed, pitch) = snapshot.data ?? (1.0, 1.0);
        final fast = (speed - 1).abs() > 0.001;
        final tuned = semitonesOf(pitch) != 0;
        return OndeaSquareButton(
          icon: Icons.speed_rounded,
          on: fast || tuned,
          label: fast ? strings.speedValue(speed) : null,
          tooltip: strings.speedAndPitch,
          onTap: enabled ? () => showOndeaSpeedSheet(context) : null,
        );
      },
    );
  }
}

/// Speed from 0.5× to 2× and pitch in semitones, with a way to the sound
/// settings.
void showOndeaSpeedSheet(BuildContext anchor) {
  unawaited(
    showOngakuPopover<void>(
      anchor,
      width: 300,
      builder: (sheet) => _SpeedPitchPanel(
        onSoundSettings: () {
          Navigator.pop(sheet);
          openOndeaSoundSettingsFromPlayer(anchor);
        },
      ),
    ),
  );
}

class _SpeedPitchPanel extends StatefulWidget {
  const _SpeedPitchPanel({required this.onSoundSettings});

  final VoidCallback onSoundSettings;

  @override
  State<_SpeedPitchPanel> createState() => _SpeedPitchPanelState();
}

class _SpeedPitchPanelState extends State<_SpeedPitchPanel> {
  late double _speed = roundSpeed(audioHandler.audioPlayer.speed);
  late int _semitones = semitonesOf(audioHandler.audioPlayer.pitch);

  static const _presets = [0.75, 1.0, 1.25, 1.5, 2.0];

  void _setSpeed(double value) {
    final speed = roundSpeed(value);
    if (speed == _speed) return;
    HapticFeedback.selectionClick();
    setState(() => _speed = speed);
    unawaited(audioHandler.setSpeed(speed));
    ondeaSavePlaybackRate(speed: speed);
  }

  void _setSemitones(int value) {
    if (value == _semitones) return;
    HapticFeedback.selectionClick();
    setState(() => _semitones = value);
    audioHandler.audioPlayer.setPitch(pitchOf(value)).ignore();
    ondeaSavePlaybackRate(semitones: value);
  }

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    final changed = _speed != 1 || _semitones != 0;
    final slider = SliderTheme.of(context).copyWith(
      activeTrackColor: _white,
      inactiveTrackColor: _whiteA(0.2),
      thumbColor: _white,
      overlayColor: _whiteA(0.12),
      activeTickMarkColor: Colors.transparent,
      inactiveTickMarkColor: Colors.transparent,
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      valueIndicatorColor: _white,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _SheetTitle(strings.speedAndPitch)),
            AnimatedOpacity(
              opacity: changed ? 1 : 0.35,
              duration: OngakuMotion.quick,
              child: OndeaTextAction(
                label: strings.reset,
                onTap: changed
                    ? () {
                        _setSpeed(1);
                        _setSemitones(0);
                      }
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _ValueRow(label: strings.speed, value: strings.speedValue(_speed)),
        SizedBox(
          height: 34,
          child: SliderTheme(
            data: slider,
            child: Slider(
              value: _speed,
              min: 0.5,
              max: 2,
              divisions: 30,
              semanticFormatterCallback: strings.speedValue,
              onChanged: _setSpeed,
            ),
          ),
        ),
        _ChipGrid(
          columns: 5,
          children: [
            for (final preset in _presets)
              _Pill(
                label: strings.speedValue(preset),
                selected: _speed == preset,
                onTap: () => _setSpeed(preset),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _ValueRow(
                label: strings.pitch,
                value: _pitchSupported
                    ? (_semitones == 0
                          ? strings.normal
                          : strings.semitones(_semitones))
                    : strings.androidOnly,
              ),
            ),
            const SizedBox(width: 10),
            _StepButton(
              icon: Icons.remove_rounded,
              tooltip: strings.pitch,
              onTap: _pitchSupported && _semitones > -6
                  ? () => _setSemitones(_semitones - 1)
                  : null,
            ),
            const SizedBox(width: 6),
            _StepButton(
              icon: Icons.add_rounded,
              tooltip: strings.pitch,
              onTap: _pitchSupported && _semitones < 6
                  ? () => _setSemitones(_semitones + 1)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Divider(height: 1, thickness: 0.5, color: _whiteA(0.16)),
        _MenuRow(
          icon: Icons.tune_rounded,
          label: strings.soundSettings,
          trailing: Icons.chevron_right_rounded,
          onTap: widget.onSoundSettings,
        ),
      ],
    );
  }
}

/// Closes the player and opens Réglages > Son.
void openOndeaSoundSettingsFromPlayer(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  if (router == null) return;
  // The player is the top route once its sheet or menu is closed.
  if (navigator.canPop()) navigator.pop();
  unawaited(router.push<void>(ondeaSoundPath));
}

// ------------------------------------------------------------ more

/// ⋯ of the player: download, add to a playlist, share as an image, sound
/// settings.
void showOndeaMoreMenu(BuildContext anchor, MediaItem metadata) {
  final strings = LecteurStrings.of(anchor);
  final overlay = Overlay.of(anchor, rootOverlay: true);
  final isRadio = metadata.extras?['isLive'] == true;
  final isLocal = metadata.extras?['isLocal'] == true;
  final id = metadata.extras?['ytid']?.toString();
  final saved = id != null && isSongAlreadyOffline(id);
  final canDownload = id != null && !isRadio && !isLocal;
  final canAdd = !isRadio && !offlineMode.value;

  Future<void> download() async {
    if (id == null) return;
    try {
      if (saved) {
        final ok = await OfflinePlaylistService()
            .removeSongFromOfflineAndResync(id);
        if (ok && overlay.mounted) {
          showOndeaBanner(
            overlay,
            strings.downloadRemoved,
            icon: Icons.delete_outline_rounded,
          );
        }
        return;
      }
      showOndeaBanner(
        overlay,
        strings.downloading,
        icon: Icons.arrow_circle_down_rounded,
      );
      final ok = await makeSongOffline(mediaItemToMap(metadata));
      if (!overlay.mounted) return;
      showOndeaBanner(
        overlay,
        ok ? strings.downloaded : strings.downloadFailed,
        icon: ok ? Icons.download_done_rounded : Icons.error_outline_rounded,
      );
    } catch (e) {
      logger.log('Breeze player: download failed', error: e);
    }
  }

  unawaited(
    showOngakuPopover<void>(
      anchor,
      width: 250,
      builder: (menu) {
        void run(VoidCallback action) {
          Navigator.pop(menu);
          action();
        }

        return _MenuList(
          children: [
            _MenuRow(
              icon: saved
                  ? Icons.download_done_rounded
                  : Icons.arrow_circle_down_rounded,
              label: saved ? strings.removeDownload : strings.download,
              onTap: canDownload
                  ? () => run(() => unawaited(download()))
                  : null,
            ),
            if (ondeaCanOpenLinks(metadata)) ...[
              _MenuRow(
                icon: Icons.album_rounded,
                label: strings.goToAlbum,
                onTap: () =>
                    run(() => ondeaOpenAlbumWithBanner(anchor, metadata)),
              ),
              _MenuRow(
                icon: Icons.person_rounded,
                label: strings.goToArtist,
                onTap: () =>
                    run(() => ondeaOpenArtistOrChoose(anchor, metadata)),
              ),
            ],
            // Breeze 2.4: « Crédits » (lib/ongaku/credits/).
            if (!isRadio)
              _MenuRow(
                icon: ondeaCreditsIcon,
                label: CreditsStrings.of(anchor).credits,
                onTap: () => run(
                  () => openOndeaCredits(
                    anchor,
                    mediaItemToMap(metadata),
                    anchor: anchor,
                  ),
                ),
              ),
            // Breeze 2.1: « Créer un mix » (lib/ongaku/mix/).
            if (!isRadio)
              _MenuRow(
                icon: ondeaCreateMixIcon,
                label: MixStrings.of(anchor).createMix,
                onTap: () => run(
                  () => ondeaOpenSongMix(anchor, mediaItemToMap(metadata)),
                ),
              ),
            // Breeze 2.3: « Ne plus proposer » (lib/ongaku/filtres/): the
            // song playing is skipped.
            if (!isRadio) ...[
              _MenuRow(
                icon: ondeaHideSongIcon,
                label: FiltresStrings.of(anchor).hideSong,
                onTap: () => run(
                  () => ondeaHideSong(
                    anchor,
                    mediaItemToMap(metadata),
                    fromPlayer: true,
                  ),
                ),
              ),
              _MenuRow(
                icon: ondeaHideArtistIcon,
                label: FiltresStrings.of(anchor).hideArtist,
                onTap: () => run(
                  () => ondeaHideArtist(
                    anchor,
                    mediaItemToMap(metadata),
                    fromPlayer: true,
                  ),
                ),
              ),
            ],
            _MenuRow(
              icon: Icons.playlist_add_rounded,
              label: strings.addToPlaylist,
              onTap: canAdd
                  ? () => run(
                      () => showAddToPlaylistDialog(
                        anchor,
                        song: mediaItemToMap(metadata),
                      ),
                    )
                  : null,
            ),
            _MenuRow(
              icon: Icons.ios_share_rounded,
              label: strings.shareImage,
              onTap: () => run(() => unawaited(shareNowPlayingCard(anchor))),
            ),
            _MenuRow(
              icon: Icons.tune_rounded,
              label: strings.soundSettings,
              onTap: () => run(() => openOndeaSoundSettingsFromPlayer(anchor)),
            ),
          ],
        );
      },
    ),
  );
}

// ------------------------------------------------------------ enchaînement

/// Enchaînement: off, Auto or a fixed length, in the same compact panel as
/// the speed and the timer.
void showOndeaCrossfadeSheet(BuildContext anchor) {
  unawaited(
    showOngakuPopover<void>(
      anchor,
      width: 290,
      builder: (_) => const _CrossfadePanel(),
    ),
  );
}

class _CrossfadePanel extends StatelessWidget {
  const _CrossfadePanel();

  @override
  Widget build(BuildContext context) {
    final strings = OngakuStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([crossfadeMode, crossfadeSeconds]),
      builder: (context, _) {
        final mode = crossfadeMode.value;
        final seconds = crossfadeSeconds.value.clamp(1, 12).round();
        void choose(CrossfadeMode value) {
          HapticFeedback.selectionClick();
          crossfadeMode.value = value;
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _SheetTitle(strings.crossfade)),
                Text(
                  switch (mode) {
                    CrossfadeMode.off => strings.crossfadeOff,
                    CrossfadeMode.auto => strings.crossfadeAuto,
                    CrossfadeMode.manual => strings.seconds(seconds),
                    // Breeze 3.0: « Mix DJ » (lib/ongaku/dj/).
                    CrossfadeMode.dj => DjStrings.of(context).mixDj,
                  },
                  style: TextStyle(
                    color: _whiteA(0.6),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _ChipGrid(
              columns: 2,
              children: [
                for (final (value, label) in [
                  (CrossfadeMode.off, strings.crossfadeOff),
                  (CrossfadeMode.auto, strings.crossfadeAuto),
                  (CrossfadeMode.manual, strings.crossfadeManual),
                  (CrossfadeMode.dj, DjStrings.of(context).mixDj),
                ])
                  _Pill(
                    label: label,
                    selected: mode == value,
                    onTap: () => choose(value),
                  ),
              ],
            ),
            AnimatedSize(
              duration: OngakuMotion.quick,
              curve: OngakuMotion.curve,
              alignment: Alignment.topCenter,
              child: mode == CrossfadeMode.manual
                  ? Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SizedBox(
                        height: 34,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: _white,
                            inactiveTrackColor: _whiteA(0.2),
                            thumbColor: _white,
                            overlayColor: _whiteA(0.12),
                            activeTickMarkColor: Colors.transparent,
                            inactiveTickMarkColor: Colors.transparent,
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 7,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 16,
                            ),
                          ),
                          child: Slider(
                            value: seconds.toDouble(),
                            min: 1,
                            max: 12,
                            divisions: 11,
                            semanticFormatterCallback: (v) =>
                                strings.seconds(v.round()),
                            onChanged: (v) {
                              if (v.round() != seconds) {
                                HapticFeedback.selectionClick();
                              }
                              crossfadeSeconds.value = v;
                            },
                          ),
                        ),
                      ),
                    )
                  : mode == CrossfadeMode.auto || mode == CrossfadeMode.dj
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        mode == CrossfadeMode.dj
                            ? DjStrings.of(context).mixDjHelp
                            : strings.crossfadeAutoHelp,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _whiteA(0.55),
                          fontSize: 12.5,
                          height: 1.3,
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------ links

/// The album of the song, with a banner while it is looked for or when
/// there is none.
void ondeaOpenAlbumWithBanner(BuildContext anchor, MediaItem metadata) {
  final strings = LecteurStrings.of(anchor);
  final overlay = Overlay.of(anchor, rootOverlay: true);
  unawaited(
    ondeaOpenAlbum(
      anchor,
      metadata,
      onSearching: () => showOndeaBanner(
        overlay,
        strings.findingAlbum,
        icon: Icons.album_rounded,
      ),
      onNotFound: () {
        if (overlay.mounted) {
          showOndeaBanner(
            overlay,
            strings.albumNotFound,
            icon: Icons.search_off_rounded,
          );
        }
      },
    ),
  );
}

/// The artist's page; with several artists, a small menu to choose one.
void ondeaOpenArtistOrChoose(BuildContext anchor, MediaItem metadata) {
  final names = ondeaArtistNames(metadata.artist ?? '');
  if (names.isEmpty) return;
  if (names.length == 1) {
    ondeaOpenArtist(anchor, metadata, names.single);
    return;
  }
  unawaited(
    showOngakuPopover<void>(
      anchor,
      width: 250,
      builder: (menu) => _MenuList(
        children: [
          for (final name in names)
            _MenuRow(
              icon: Icons.person_rounded,
              label: name,
              onTap: () => ondeaOpenArtist(anchor, metadata, name),
            ),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------ pieces

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: _white,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: _whiteA(0.7),
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      Text(
        value,
        style: const TextStyle(
          color: _white,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

/// Equal chips, [columns] to a row.
class _ChipGrid extends StatelessWidget {
  const _ChipGrid({required this.children, this.columns = 4});

  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 6.0;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.onTap,
    this.selected = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          height: 34,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: selected ? _whiteA(0.9) : _whiteA(0.12),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: TextStyle(
              color: selected ? Colors.black.withValues(alpha: 0.85) : _white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small round − / + of the pitch.
class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.tooltip, this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: tooltip,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      child: Container(
        width: 34,
        height: 34,
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          color: _whiteA(onTap == null ? 0.06 : 0.12),
        ),
        child: Icon(icon, size: 18, color: _whiteA(onTap == null ? 0.35 : 1)),
      ),
    ),
  );
}

/// Rows of a menu, with hairlines between them.
class _MenuList extends StatelessWidget {
  const _MenuList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) Divider(height: 1, thickness: 0.5, color: _whiteA(0.12)),
        children[i],
      ],
    ],
  );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = _whiteA(enabled ? 1 : 0.35);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                trailing ?? icon,
                size: 20,
                color: _whiteA(enabled ? 0.85 : 0.35),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
