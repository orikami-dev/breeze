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
const breezeBundledNotesVersion = '3.1.0';

const breezeBundledNotes = <String, List<String>>{
  'fr': [
    'Android TV : playlists, albums, artistes et listes pensés pour la télécommande',
    'Écouter ensemble : le code secret ne circule plus sur le Wi-Fi (Breeze 3.1 requis sur les deux téléphones)',
    'Un lien pour rejoindre une écoute ou ajouter une playlist demande votre accord',
    'Android Auto : pochettes plus légères, listes plus fluides',
    'Breeze existe aussi pour les appareils ARM 32 bits',
    'Android 15 et plus : la lecture depuis un widget, la tuile ou un casque démarre de nouveau app fermée',
    "« Synchro » réunit le Wi-Fi et le dossier cloud, et l'accueil n'a plus qu'une étagère « Nouveautés de vos artistes »",
    '« Utiliser un proxy » désactivé : plus aucun proxy public',
    "Aperçu des journaux avant l'envoi, et langue de Breeze dans les réglages Android",
    'App encore plus légère',
  ],
  'en': [
    'Android TV: playlists, albums, artists and lists built for the remote',
    'Listen together: the secret code no longer travels over Wi-Fi (both phones need Breeze 3.1)',
    'A link to join a session or add a playlist now asks first',
    'Android Auto: lighter covers, smoother lists',
    'Breeze is now also available for 32-bit ARM devices',
    'Android 15 and later: playback from a widget, the tile or a headset starts again with the app closed',
    'Sync brings Wi-Fi and cloud folder together, and Home has a single new releases shelf',
    'With Use proxy off, no public proxy is ever used',
    "Preview your logs before sending them, and choose Breeze's language in Android's settings",
    'An even lighter app',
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
