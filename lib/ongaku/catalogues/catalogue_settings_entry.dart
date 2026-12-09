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
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';

/// Words that find the « Musique libre » row in the settings search.
List<String> freeMusicSettingsTerms(BuildContext context) => [
  CatalogueStrings.of(context).freeMusic,
  'musique libre',
  'free music',
  'creative commons',
  for (final c in FreeMusicSettings.offered) c.label,
];

/// Settings > Sources: the « Musique libre » row; it opens a sheet with
/// one switch per catalogue.
Widget freeMusicSettingsEntry(BuildContext context) =>
    const FreeMusicSettingsRow();

class FreeMusicSettingsRow extends StatelessWidget {
  const FreeMusicSettingsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    return ListenableBuilder(
      listenable: FreeMusicSettings.changes,
      builder: (context, _) {
        final on = FreeMusicSettings.enabled;
        return OngakuSettingsRow(
          key: const ValueKey('ondea-free-music-settings'),
          title: strings.freeMusic,
          icon: FluentIcons.music_note_2_24_regular,
          description: on.isEmpty
              ? strings.off
              : on.map((c) => c.label).join(', '),
          onTap: () => _openSheet(context),
        );
      },
    );
  }

  Future<void> _openSheet(BuildContext context) => showModalBottomSheet<void>(
    sheetAnimationStyle: ondeaSheetAnimation,
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (_) => const FreeMusicSwitches(),
  );
}

/// One switch per catalogue the app offers (Jamendo needs a client id).
class FreeMusicSwitches extends StatelessWidget {
  const FreeMusicSwitches({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final catalogues = FreeMusicSettings.offered;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Text(
                strings.freeMusic,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            for (final (i, catalogue) in catalogues.indexed)
              ValueListenableBuilder<bool>(
                valueListenable: FreeMusicSettings.switchOf(catalogue),
                builder: (context, value, _) => OngakuSettingsRow(
                  key: ValueKey('ondea-free-switch-${catalogue.id}'),
                  title: catalogue.label,
                  icon: FluentIcons.music_note_2_24_regular,
                  iconColor: catalogueColors(catalogue).first,
                  description: catalogueAbout(strings, catalogue),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(i == 0 ? 14 : 0),
                    bottom: Radius.circular(
                      i == catalogues.length - 1 ? 14 : 0,
                    ),
                  ),
                  trailing: Switch(
                    value: value,
                    onChanged: (v) =>
                        FreeMusicSettings.setEnabled(catalogue, v),
                  ),
                  onTap: () => FreeMusicSettings.setEnabled(catalogue, !value),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
