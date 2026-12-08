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

import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/reprise_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';

const _key = 'ondeaResumeSession';

/// « Reprendre la lecture » (Settings > Lecture). On by default.
final ondeaResumeEnabled = ValueNotifier<bool>(_read());

bool _read() {
  try {
    return Hive.box('settings').get(_key, defaultValue: true) != false;
  } catch (_) {
    return true;
  }
}

void setOndeaResumeEnabled(bool value) {
  ondeaResumeEnabled.value = value;
  try {
    unawaited(Hive.box('settings').put(_key, value));
  } catch (_) {
    // Settings box closed (tests): the value still holds for this run.
  }
}

/// Words the settings search finds the row by.
List<String> ondeaResumeSettingsTerms(BuildContext context) {
  final strings = RepriseStrings.of(context);
  return [strings.title, strings.description, ...strings.terms];
}

/// The settings row: a switch.
Widget ondeaResumeSettingsEntry(BuildContext context) {
  final strings = RepriseStrings.of(context);
  return ValueListenableBuilder<bool>(
    valueListenable: ondeaResumeEnabled,
    builder: (context, enabled, _) => OngakuSettingsRow(
      title: strings.title,
      description: strings.description,
      icon: Icons.history_rounded,
      onTap: () => setOndeaResumeEnabled(!enabled),
      trailing: Switch(value: enabled, onChanged: setOndeaResumeEnabled),
    ),
  );
}
