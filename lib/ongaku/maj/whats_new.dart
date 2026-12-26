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
const breezeBundledNotesVersion = '3.2.0';

const breezeBundledNotes = <String, List<String>>{
  'fr': [
    "Galaxie : votre bibliothèque en 3D, une étoile par artiste, à tourner du doigt et à écouter d'une touche",
    'Import de playlists plus simple : dans le « + » de la bibliothèque, depuis un lien copié ou collé dans la recherche',
    'Import SoundCloud : les titres absents de YouTube se lisent directement depuis SoundCloud',
    'Chaque titre lu depuis SoundCloud est signalé dans la liste, avec un lien vers sa page',
  ],
  'en': [
    'Galaxy: your library in 3D, a star per artist, to turn with a finger and play with a touch',
    "Simpler playlist import: in the library's + menu, from a copied link or one pasted in Search",
    'SoundCloud import: songs missing from YouTube now play straight from SoundCloud',
    'Songs played from SoundCloud say so in the list, with a link to their page',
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
