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
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/lecteur/playback_rate.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart' show OndeaTextAction;
import 'package:musify/ongaku/lecteur/share_card.dart';
import 'package:musify/ongaku/lecteur/sleep_clock.dart';
import 'package:musify/ongaku/screens/ongaku_sound_page.dart' show outputLabel;
import 'package:musify/ongaku/sound/ondea_sound_page.dart' show ondeaSoundPath;
import 'package:musify/ongaku/sound/player_bridge.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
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
            curve: Curves.easeOutCubic,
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

/// Opens Android's media output panel (phone, earbuds, speakers), or the
/// Bluetooth settings on older phones; says where to look otherwise.
Future<void> openOndeaOutputSwitcher(BuildContext context) async {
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
    return ValueListenableBuilder<OutputRoute>(
      valueListenable: OngakuSoundEngine.route,
      builder: (context, route, _) => OndeaSquareButton(
        icon: ondeaOutputIcon(route.type),
        on: false,
        tooltip:
            '${LecteurStrings.of(context).audioOutput}: '
            '${outputLabel(OngakuStrings.of(context), route)}',
        onTap: () => unawaited(openOndeaOutputSwitcher(context)),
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
    return ValueListenableBuilder<OutputRoute>(
      valueListenable: OngakuSoundEngine.route,
      builder: (context, route, _) {
        final away = route.type != OutputType.speaker;
        final name = outputLabel(OngakuStrings.of(context), route);
        return AnimatedSize(
          duration: OngakuMotion.medium,
          curve: Curves.easeOutCubic,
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
                      onTap: () => unawaited(openOndeaOutputSwitcher(context)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            ondeaOutputIcon(route.type),
                            size: 15,
                            color: _whiteA(0.72),
                          ),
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
    );
  }
}

// ------------------------------------------------------------ sleep timer

/// "Minuteur": shows the minutes left while it runs.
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
    // Already running on phones; on desktops it starts here.
    OndeaSleepClock.start();
    OndeaSleepClock.state.addListener(_onState);
    _onState();
  }

  void _onState() {
    _tick?.cancel();
    _tick = null;
    if (OndeaSleepClock.state.value is SleepAt) {
      // The minutes left go down on their own.
      _tick = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) setState(() {});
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
    final state = OndeaSleepClock.state.value;
    final label = switch (state) {
      SleepAt() => strings.sleepLeft(
        math.max(1, state.minutesLeft(DateTime.now())),
      ),
      SleepAtEndOfSong() => strings.sleepEndShort,
      SleepOff() => null,
    };
    return OndeaSquareButton(
      icon: Icons.bedtime_rounded,
      on: state is! SleepOff,
      label: label,
      tooltip: strings.sleepTimer,
      onTap: () => showOndeaSleepSheet(context),
    );
  }
}

/// Lengths to choose, the end of the song, and Désactiver while it runs.
void showOndeaSleepSheet(BuildContext anchor) {
  final strings = LecteurStrings.of(anchor);
  final overlay = Overlay.of(anchor, rootOverlay: true);
  const minutes = [5, 10, 15, 30, 45, 60, 90];

  void done(BuildContext sheet, String message, IconData icon) {
    Navigator.pop(sheet);
    showOndeaBanner(overlay, message, icon: icon);
  }

  unawaited(
    showOngakuPopover<void>(
      anchor,
      builder: (sheet) => ValueListenableBuilder<SleepState>(
        valueListenable: OndeaSleepClock.state,
        builder: (context, state, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _SheetTitle(strings.sleepTimer)),
                if (state is! SleepOff)
                  OndeaTextAction(
                    label: strings.sleepOff,
                    onTap: () {
                      audioHandler.cancelSleepTimer();
                      sleepTimerNotifier.value = null;
                      done(
                        sheet,
                        strings.sleepCancelled,
                        Icons.bedtime_off_rounded,
                      );
                    },
                  ),
              ],
            ),
            if (state is! SleepOff)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(switch (state) {
                  SleepAt() => strings.sleepRemaining(
                    math.max(1, state.minutesLeft(DateTime.now())),
                  ),
                  _ => strings.sleepAtEnd,
                }, style: TextStyle(color: _whiteA(0.65), fontSize: 14)),
              ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final m in minutes)
                  _Pill(
                    label: OngakuStrings.of(context).minShort(m),
                    onTap: () {
                      audioHandler.setSleepTimer(Duration(minutes: m));
                      OndeaSleepClock.restarted();
                      done(sheet, strings.sleepSet, Icons.bedtime_rounded);
                    },
                  ),
                _Pill(
                  label: strings.sleepEndOfSong,
                  selected: state is SleepAtEndOfSong,
                  onTap: () {
                    audioHandler.setSleepTimerEndOfSong();
                    OndeaSleepClock.restarted();
                    done(sheet, strings.sleepSet, Icons.bedtime_rounded);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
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
      width: 340,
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
      trackHeight: 4,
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
        const SizedBox(height: 12),
        _ValueRow(label: strings.speed, value: strings.speedValue(_speed)),
        SliderTheme(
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
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in _presets)
              _Pill(
                label: strings.speedValue(preset),
                selected: _speed == preset,
                compact: true,
                onTap: () => _setSpeed(preset),
              ),
          ],
        ),
        const SizedBox(height: 18),
        _ValueRow(
          label: strings.pitch,
          value: _semitones == 0
              ? strings.normal
              : strings.semitones(_semitones),
        ),
        SliderTheme(
          data: slider,
          child: Slider(
            value: _semitones.toDouble(),
            min: -6,
            max: 6,
            divisions: 12,
            semanticFormatterCallback: (v) =>
                v.round() == 0 ? strings.normal : strings.semitones(v.round()),
            onChanged: _pitchSupported ? (v) => _setSemitones(v.round()) : null,
          ),
        ),
        Text(
          _pitchSupported ? strings.pitchHelp : strings.androidOnly,
          style: TextStyle(color: _whiteA(0.6), fontSize: 12.5, height: 1.3),
        ),
        const SizedBox(height: 12),
        Divider(height: 1, thickness: 0.5, color: _whiteA(0.2)),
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
      logger.log('Ondéa player: download failed', error: e);
    }
  }

  unawaited(
    showOngakuPopover<void>(
      anchor,
      width: 290,
      builder: (menu) {
        void run(VoidCallback action) {
          Navigator.pop(menu);
          action();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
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

// ------------------------------------------------------------ pieces

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: const TextStyle(
        color: _white,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: _white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: _whiteA(0.75),
            fontSize: 15,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.onTap,
    this.selected = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 14 : 18,
            vertical: compact ? 8 : 11,
          ),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: selected ? _whiteA(0.85) : _whiteA(0.14),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.black.withValues(alpha: 0.8) : _white,
              fontSize: compact ? 14 : 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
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
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null)
                Icon(trailing, size: 22, color: _whiteA(0.5)),
            ],
          ),
        ),
      ),
    );
  }
}
