/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: the player gestures, two rows of Settings > Lecture.
library;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/gestes_strings.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';

/// Double tap on the big artwork likes the song. On by default.
final ondeaDoubleTapLike = StoredSetting<bool>('ondeaDoubleTapLike', true);

/// Shaking the phone plays the next song. Off by default.
final ondeaShakeToSkip = StoredSetting<bool>('ondeaShakeToSkip', false);

/// Words the settings search finds the rows by.
List<String> ondeaDoubleTapSettingsTerms(BuildContext context) {
  final strings = GestesStrings.of(context);
  return [
    strings.doubleTapTitle,
    strings.doubleTapDescription,
    ...strings.terms,
  ];
}

List<String> ondeaShakeSettingsTerms(BuildContext context) {
  final strings = GestesStrings.of(context);
  return [strings.shakeTitle, strings.shakeDescription, ...strings.terms];
}

Widget ondeaDoubleTapSettingsEntry(BuildContext context) {
  final strings = GestesStrings.of(context);
  return _SwitchRow(
    setting: ondeaDoubleTapLike,
    title: strings.doubleTapTitle,
    description: strings.doubleTapDescription,
    icon: Icons.star_border_rounded, // Breeze 3.0.3: the favourites' star
  );
}

Widget ondeaShakeSettingsEntry(BuildContext context) {
  final strings = GestesStrings.of(context);
  return _SwitchRow(
    setting: ondeaShakeToSkip,
    title: strings.shakeTitle,
    description: strings.shakeDescription,
    icon: Icons.vibration_rounded,
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.setting,
    required this.title,
    required this.description,
    required this.icon,
  });

  final StoredSetting<bool> setting;
  final String title;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: setting,
    builder: (context, on, _) => OngakuSettingsRow(
      title: title,
      description: description,
      icon: icon,
      onTap: () => setting.value = !on,
      trailing: Switch(value: on, onChanged: (value) => setting.value = value),
    ),
  );
}
