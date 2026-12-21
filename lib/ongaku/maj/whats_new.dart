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
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/maj_strings.dart';

/// Breeze 2.3 « Quoi de neuf »: the notes of the version installed, shown
/// once after an update (never on a fresh install).
///
/// Copied by hand from `docs/releases/<version>.md` at each release: set
/// [breezeBundledNotesVersion] to the new version and replace the bullets
/// (short ones: a few words each).
const breezeBundledNotesVersion = '3.1.1';

const breezeBundledNotes = <String, List<String>>{
  'fr': [
    "Android TV : pages plus fluides, sans images fantômes, et l'app tient dans l'écran avec des marges",
    "Android TV : le lecteur affiche les paroles et la file d'attente en même temps, sans rien de coupé",
    'Android TV : tous les réglages se changent à la télécommande, thème compris, et les options inutiles sur une télé sont masquées',
    "Android TV : nouvelle bannière en forme de carte, et l'app ne se referme plus à son premier lancement",
    "Grosses playlists sur les appareils lents : un titre trop lent est réessayé au lieu d'arrêter la lecture",
    "Correction d'un plantage de l'égaliseur sur les appareils qui n'en ont pas",
    "Import depuis SoundCloud réparé : les playlists publiques s'importent de nouveau",
    'Imports de playlists : bien plus de titres retrouvés',
    "Pochette animée : la boucle tourne de nouveau sans s'arrêter",
  ],
  'en': [
    'Android TV: smoother pages with no ghost images, and the app fits the screen with margins',
    'Android TV: the player shows lyrics and the queue together, nothing cut off',
    'Android TV: every setting, the theme included, can be changed with the remote, and options useless on a TV are hidden',
    'Android TV: a new card-style banner, and the app no longer closes on its first launch',
    'Big playlists on slow devices: a slow song is tried again instead of stopping playback',
    'Fixed an equalizer crash on devices that have none',
    'SoundCloud import fixed: public playlists import again',
    'Playlist imports: many more songs found',
    'Animated artwork: the loop no longer stops after a while',
  ],
};

/// The bundled notes in [language], else English.
List<String> breezeBundledNotesFor(String language) =>
    breezeBundledNotes[language] ?? breezeBundledNotes['en'] ?? const [];

/// Opens « Quoi de neuf dans la 2.4 ».
Future<void> showBreezeWhatsNew(BuildContext context, String version) {
  return showOndeaGlassSheet<void>(
    context,
    builder: (sheet) => BreezeWhatsNew(version: version),
  );
}

class BreezeWhatsNew extends StatelessWidget {
  const BreezeWhatsNew({super.key, required this.version});

  final String version;

  @override
  Widget build(BuildContext context) {
    final strings = MajStrings.of(context);
    final notes = breezeBundledNotesFor(strings.language);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(strings.whatsNewIn(version)),
        const SizedBox(height: 4),
        BreezeNoteList(notes: notes),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            key: const ValueKey('breeze-whats-new-ok'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.ok),
          ),
        ),
      ],
    );
  }
}

/// Release notes as simple bullets.
class BreezeNoteList extends StatelessWidget {
  const BreezeNoteList({super.key, required this.notes});

  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurface.withValues(alpha: 0.85),
      height: 1.3,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3, right: 10),
                  child: Icon(
                    FluentIcons.checkmark_circle_16_filled,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                ),
                Expanded(child: Text(note, style: style)),
              ],
            ),
          ),
      ],
    );
  }
}
