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
import 'package:musify/ongaku/android/widget_glass.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/widgets_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/platform_utils.dart';

const _tintKey = 'breezeWidgetTint';
const _transparencyKey = 'breezeWidgetTransparency';

/// « Teinte de la pochette »: the widgets' glass takes the colour of the
/// song playing. On by default.
final breezeWidgetTint = ValueNotifier<bool>(_readTint());

/// « Transparence » of the widgets: 0 (the most see-through) to 2.
final breezeWidgetTransparency = ValueNotifier<int>(_readTransparency());

bool _readTint() {
  try {
    return Hive.box('settings').get(_tintKey, defaultValue: true) != false;
  } catch (_) {
    return true;
  }
}

int _readTransparency() {
  try {
    final value = Hive.box('settings').get(_transparencyKey);
    if (value is int && value >= 0 && value < widgetTransparencyAlphas.length) {
      return value;
    }
  } catch (_) {}
  return widgetDefaultTransparency;
}

void _save(String key, Object value) {
  try {
    unawaited(Hive.box('settings').put(key, value));
  } catch (_) {
    // Settings box closed (tests): the value still holds for this run.
  }
}

void setBreezeWidgetTint(bool value) {
  breezeWidgetTint.value = value;
  _save(_tintKey, value);
}

void setBreezeWidgetTransparency(int step) {
  final value = step.clamp(0, widgetTransparencyAlphas.length - 1);
  breezeWidgetTransparency.value = value;
  _save(_transparencyKey, value);
}

/// Words the settings search finds the row by.
List<String> breezeWidgetSettingsTerms(BuildContext context) =>
    WidgetsStrings.of(context).terms;

/// Paramètres > Apparence > « Widgets » (Android only, empty elsewhere):
/// one row, which opens the two choices in a glass sheet.
Widget breezeWidgetSettingsEntry(BuildContext context) {
  if (!isAndroidPlatform) return const SizedBox.shrink();
  final strings = WidgetsStrings.of(context);
  return Builder(
    builder: (context) => OngakuSettingsRow(
      title: strings.title,
      description: strings.description,
      icon: Icons.widgets_rounded,
      onTap: () => unawaited(
        showOndeaGlassSheet<void>(
          context,
          anchor: context,
          builder: (_) => const BreezeWidgetSettingsSheet(),
        ),
      ),
    ),
  );
}

/// The content of the « Widgets » sheet: « Teinte de la pochette » and the
/// three steps of « Transparence ». Applied at once.
class BreezeWidgetSettingsSheet extends StatelessWidget {
  const BreezeWidgetSettingsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = WidgetsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final caption = TextStyle(
      fontFamily: 'Inter',
      color: colorScheme.onSurface.withValues(alpha: 0.6),
      fontSize: 12.5,
      height: 1.3,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(strings.title),
        ValueListenableBuilder<bool>(
          valueListenable: breezeWidgetTint,
          builder: (context, tint, _) => MergeSemantics(
            child: InkWell(
              onTap: () => setBreezeWidgetTint(!tint),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            strings.artworkTint,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              color: colorScheme.onSurface,
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(strings.artworkTintHint, style: caption),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Switch(value: tint, onChanged: setBreezeWidgetTint),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 14, 6, 2),
          child: Semantics(
            header: true,
            child: Text(
              strings.transparency,
              style: caption.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        ValueListenableBuilder<int>(
          valueListenable: breezeWidgetTransparency,
          builder: (context, step, _) => OndeaMenuList(
            children: [
              for (var i = 0; i < widgetTransparencyAlphas.length; i++)
                OndeaMenuRow(
                  key: ValueKey('breeze-widget-transparency-$i'),
                  icon: null,
                  label: strings.transparencyStep(i),
                  selected: step == i,
                  onTap: () => setBreezeWidgetTransparency(i),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
          child: Text(strings.howToAdd, style: caption),
        ),
      ],
    );
  }
}
