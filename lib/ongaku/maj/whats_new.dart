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
const breezeBundledNotesVersion = '3.0.0';

const breezeBundledNotes = <String, List<String>>{
  'fr': [
    'Écouter ensemble : le même titre au même moment sur plusieurs téléphones du même Wi-Fi, avec un QR code',
    'Mode soirée : vos amis ajoutent des titres depuis leur navigateur, sans app',
    'Playlists partagées : vos invités ajoutent des titres en direct',
    'Diffuser vers une TV Chromecast ou une enceinte DLNA, le téléphone sert de télécommande',
    'Mix DJ : le titre suivant se cale sur le tempo du titre en cours',
    'Profils : chacun a sa bibliothèque, ses goûts, son thème et son son',
    'Synchro entre appareils par un dossier Google Drive, sans compte en plus',
    'Android TV et Google TV : une interface pensée pour la télécommande',
    "Montre Wear OS : J'aime, Aléatoire et Répéter dans les commandes multimédia",
    'Application plus légère : 1,3 Mo de moins',
  ],
  'en': [
    'Listen together: the same song at the same moment on several phones on the same Wi-Fi, joined with a QR code',
    'Party mode: friends add songs from their browser, no app needed',
    'Shared playlists: your guests add songs live',
    'Cast to a Chromecast TV or a DLNA speaker, with the phone as the remote',
    'DJ mix: the next song matches the tempo of the one playing',
    'Profiles: everyone gets their own library, taste, theme and sound',
    'Sync between devices through a Google Drive folder, with no extra account',
    'Android TV and Google TV: an interface built for the remote',
    'Wear OS watch: Like, Shuffle and Repeat in the media controls',
    'A lighter app: 1.3 MB smaller',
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
