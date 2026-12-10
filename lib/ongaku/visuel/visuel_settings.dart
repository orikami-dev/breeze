/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/visuel_strings.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/storage/quality_settings.dart';
import 'package:musify/ongaku/visuel/animated_artwork.dart';
import 'package:musify/ongaku/visuel/animated_artwork_rules.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';
import 'package:musify/widgets/custom_bar.dart';

/// The name of a « Pochette animée » choice.
String animatedArtworkChoiceLabel(
  VisuelStrings strings,
  AnimatedArtworkChoice choice,
) => switch (choice) {
  AnimatedArtworkChoice.never => strings.never,
  AnimatedArtworkChoice.wifi => strings.wifi,
  AnimatedArtworkChoice.always => strings.always,
};

IconData _choiceIcon(AnimatedArtworkChoice choice) => switch (choice) {
  AnimatedArtworkChoice.never => Icons.image_outlined,
  AnimatedArtworkChoice.wifi => Icons.wifi_rounded,
  AnimatedArtworkChoice.always => Icons.all_inclusive_rounded,
};

/// Breeze 2.4, Paramètres > Apparence: « Couleurs de la pochette » (a
/// switch, off by default) and « Pochette animée » (Jamais, Wi-Fi,
/// Toujours).
List<OndeaSettingsItem> breezeVisuelSettingsItems(BuildContext context) {
  final strings = VisuelStrings.of(context);
  return [
    OndeaSettingsItem(
      id: 'artworkColors',
      terms: strings.artworkColorsTerms,
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: ondeaArtworkColorsOn,
        builder: (context, on, _) => CustomBar(
          strings.artworkColors,
          FluentIcons.eyedropper_24_regular,
          description: strings.artworkColorsHint,
          trailing: Switch(
            value: on,
            onChanged: (value) => ondeaArtworkColorsOn.value = value,
          ),
        ),
      ),
    ),
    OndeaSettingsItem(
      id: 'animatedArtwork',
      terms: strings.animatedArtworkTerms,
      builder: (context) => ValueListenableBuilder<String>(
        valueListenable: ondeaAnimatedArtwork,
        builder: (context, name, _) {
          final choice = animatedArtworkChoiceOf(name);
          return CustomBar(
            strings.animatedArtwork,
            FluentIcons.video_clip_24_regular,
            description: strings.animatedArtworkHint,
            trailing: OndeaSettingValue(
              animatedArtworkChoiceLabel(strings, choice),
            ),
            onTap: () => ondeaPickSetting<AnimatedArtworkChoice>(
              context,
              values: AnimatedArtworkChoice.values,
              selected: choice,
              label: (value) => animatedArtworkChoiceLabel(strings, value),
              icon: _choiceIcon,
              onSelected: (value) => ondeaAnimatedArtwork.value = value.name,
            ),
          );
        },
      ),
    ),
  ];
}
