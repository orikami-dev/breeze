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

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_math.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/storage/quality_settings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';

IconData _icon(SoundLayer layer) => switch (layer) {
  SoundLayer.none => Icons.block_rounded,
  SoundLayer.auto => Icons.auto_awesome_rounded,
  SoundLayer.vocal => Icons.record_voice_over_rounded,
  _ => Icons.music_note_rounded,
};

/// Breeze 3.3: « Couche sonore » as a setting of its own, on a TV (Orikami,
/// 2026-12-26). Phones choose it on the calibrated sound's page.
class BreezeSoundLayerRow extends StatelessWidget {
  const BreezeSoundLayerRow({super.key});

  /// Tests: answers in place of Android's permission.
  @visibleForTesting
  static Future<bool> Function()? debugAllow;

  /// Auto hears the music through Android's visualizer, which asks for the
  /// microphone permission: refused, the layer stays what it was.
  static Future<void> _choose(BuildContext context, SoundLayer layer) async {
    if (layer == SoundLayer.auto) {
      final refused = OngakuStrings.of(context).autoNeedsPermission;
      final ask = debugAllow ?? OngakuSoundEngine.requestMicrophone;
      if (!await ask()) {
        if (context.mounted) showToast(context, refused);
        return;
      }
    }
    soundLayer.value = layer;
  }

  @override
  Widget build(BuildContext context) {
    final strings = OngakuStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        soundLayer,
        OngakuSoundEngine.supported,
        OngakuSoundEngine.autoLayer,
      ]),
      builder: (context, _) {
        final layer = soundLayer.value;
        final heard = OngakuSoundEngine.autoLayer.value;
        final supported = OngakuSoundEngine.supported.value;
        return OngakuSettingsRow(
          title: strings.soundLayer,
          icon: Icons.layers_rounded,
          description: !supported
              ? strings.soundUnsupported
              : layer == SoundLayer.auto && heard != null
              ? strings.autoHeard(heard)
              : strings.soundLayerDesc,
          trailing: OndeaSettingValue(strings.layerName(layer)),
          onTap: supported
              ? () => ondeaPickSetting<SoundLayer>(
                  context,
                  values: SoundLayer.values,
                  selected: layer,
                  label: strings.layerName,
                  icon: _icon,
                  onSelected: (l) => unawaited(_choose(context, l)),
                )
              : null,
        );
      },
    );
  }
}
