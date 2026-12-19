/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Diffuser »: the player's output list. « Sur ce
/// téléphone », Android's own outputs (Bluetooth, car), then the TVs and
/// speakers found on the Wi-Fi. Choosing one moves the music there; the
/// volume of a device is set here too. The search runs only while this
/// list is open.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/cast/cast_controller.dart';
import 'package:musify/ongaku/cast/cast_discovery.dart';
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/cast_strings.dart';
import 'package:musify/ongaku/l10n/ensemble_strings.dart';

/// The icon of a device in the lists.
IconData castDeviceIcon(CastDevice device) => switch (device.type) {
  CastDeviceType.tv => Icons.tv_rounded,
  CastDeviceType.speaker => Icons.speaker_rounded,
  CastDeviceType.group => Icons.speaker_group_rounded,
};

/// Opens the list next to [anchor]. [controller] makes the cast
/// controller (the first time); [otherOutputs] opens Android's panel.
Future<void> showBreezeCastSwitcher(
  BuildContext anchor, {
  required BreezeCast Function() controller,
  required String phoneOutput,
  VoidCallback? otherOutputs,
  CastDiscovery? discovery,
}) async {
  final search = discovery ?? CastDiscovery.instance;
  final cast = controller();
  search.hold();
  try {
    await showOndeaGlassSheet<void>(
      anchor,
      anchor: anchor,
      width: 360,
      builder: (sheet) => BreezeCastPanel(
        cast: cast,
        discovery: search,
        phoneOutput: phoneOutput,
        onOtherOutputs: otherOutputs == null
            ? null
            : () {
                Navigator.pop(sheet);
                otherOutputs();
              },
        onPhone: () => Navigator.pop(sheet),
      ),
    );
  } finally {
    search.release();
  }
}

class BreezeCastPanel extends StatelessWidget {
  const BreezeCastPanel({
    super.key,
    required this.cast,
    required this.discovery,
    required this.phoneOutput,
    this.onOtherOutputs,
    this.onPhone,
  });

  final BreezeCast cast;
  final CastDiscovery discovery;

  /// What the phone plays on now (« Haut-parleur », « Écouteurs »...).
  final String phoneOutput;
  final VoidCallback? onOtherOutputs;
  final VoidCallback? onPhone;

  @override
  Widget build(BuildContext context) {
    final strings = CastStrings.of(context);
    return ValueListenableBuilder<CastSession?>(
      valueListenable: BreezeCast.session,
      builder: (context, session, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OndeaSheetTitle(strings.title),
          const SizedBox(height: 6),
          OndeaMenuList(
            children: [
              OndeaMenuRow(
                key: const ValueKey('cast-phone'),
                icon: Icons.smartphone_rounded,
                label: strings.thisPhone,
                subtitle: phoneOutput,
                selected: session == null,
                onTap: () {
                  if (session != null) unawaited(cast.stop());
                  onPhone?.call();
                },
              ),
              if (onOtherOutputs != null)
                OndeaMenuRow(
                  key: const ValueKey('cast-other'),
                  icon: Icons.bluetooth_audio_rounded,
                  label: strings.otherOutputs,
                  subtitle: strings.otherOutputsHint,
                  onTap: onOtherOutputs,
                ),
            ],
          ),
          const SizedBox(height: 14),
          _SectionLabel(discovery: discovery, text: strings.devices),
          const SizedBox(height: 4),
          ValueListenableBuilder<List<CastDevice>>(
            valueListenable: discovery.devices,
            builder: (context, devices, _) {
              final shown = [
                ...devices,
                // The device in use stays listed even between answers.
                if (session != null && !devices.contains(session.device))
                  session.device,
              ];
              if (shown.isEmpty) return _Empty(discovery: discovery);
              final list = OndeaMenuList(
                children: [
                  for (final device in shown)
                    OndeaMenuRow(
                      key: ValueKey('cast-${device.id}'),
                      icon: castDeviceIcon(device),
                      label: device.name,
                      subtitle:
                          session?.device == device &&
                              session?.phase == CastPhase.connecting
                          ? strings.connecting
                          : '${strings.kind(device)} · '
                                '${strings.protocol(device)}',
                      selected:
                          session?.device == device &&
                          session?.phase == CastPhase.on,
                      onTap: () => unawaited(cast.start(device)),
                    ),
                ],
              );
              // Breeze 3.1: while casting the phone serves the song to the
              // receiver over the Wi-Fi, in plain HTTP behind a random key.
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  list,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                    child: Text(
                      EnsembleStrings.of(context).trustedWifi,
                      key: const ValueKey('cast-trusted-wifi'),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        color: Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          if (session != null && session.phase == CastPhase.on)
            _VolumeRow(cast: cast, label: strings.volume),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.discovery, required this.text});

  final CastDiscovery discovery;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: discovery.searching,
            // Built only while searching: a hidden spinner would keep
            // drawing frames.
            builder: (context, searching, _) => SizedBox.square(
              dimension: 14,
              child: searching
                  ? CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: colorScheme.onSurface.withValues(alpha: 0.5),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.discovery});

  final CastDiscovery discovery;

  @override
  Widget build(BuildContext context) {
    final strings = CastStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: discovery.searching,
      builder: (context, searching, _) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              searching ? strings.searching : strings.nothingFound,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                color: colorScheme.onSurface.withValues(alpha: 0.8),
              ),
            ),
            if (!searching) ...[
              const SizedBox(height: 2),
              Text(
                strings.nothingFoundHint,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12.5,
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VolumeRow extends StatefulWidget {
  const _VolumeRow({required this.cast, required this.label});

  final BreezeCast cast;
  final String label;

  @override
  State<_VolumeRow> createState() => _VolumeRowState();
}

class _VolumeRowState extends State<_VolumeRow> {
  double? _held;

  @override
  Widget build(BuildContext context) {
    final cast = widget.cast;
    if (!cast.canSetVolume) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final dim = colorScheme.onSurface.withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: ValueListenableBuilder<int>(
        valueListenable: cast.revision,
        builder: (context, _, _) {
          final value = (_held ?? cast.volume ?? 0.5).clamp(0.0, 1.0);
          return Row(
            children: [
              Icon(Icons.volume_mute_rounded, size: 20, color: dim),
              Expanded(
                child: Slider(
                  value: value,
                  semanticFormatterCallback: (v) =>
                      '${widget.label} ${(v * 100).round()} %',
                  onChanged: (v) {
                    setState(() => _held = v);
                    unawaited(cast.setVolume(v));
                  },
                  onChangeStart: (_) => HapticFeedback.selectionClick(),
                  onChangeEnd: (v) => setState(() => _held = null),
                ),
              ),
              Icon(Icons.volume_up_rounded, size: 20, color: dim),
            ],
          );
        },
      ),
    );
  }
}

/// The mini player's artist line while casting: the device's icon and
/// name first (« Salon · Artiste »), the artist alone otherwise.
class BreezeCastArtistLine extends StatelessWidget {
  const BreezeCastArtistLine({
    super.key,
    required this.artist,
    required this.style,
  });

  final String artist;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CastSession?>(
      valueListenable: BreezeCast.session,
      builder: (context, session, _) {
        final plain = Text(
          artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        if (session == null) return plain;
        final accent = Theme.of(context).colorScheme.primary;
        return Semantics(
          label:
              '${CastStrings.of(context).playingOn(session.device.name)}, '
              '$artist',
          excludeSemantics: true,
          child: Text.rich(
            TextSpan(
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(
                      castDeviceIcon(session.device),
                      size: (style.fontSize ?? 13) + 1,
                      color: accent,
                    ),
                  ),
                ),
                TextSpan(
                  text: session.device.name,
                  style: style.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (artist.isNotEmpty) TextSpan(text: ' · $artist'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        );
      },
    );
  }
}
