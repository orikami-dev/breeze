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
const breezeBundledNotesVersion = '2.3.0';

const breezeBundledNotes = <String, List<String>>{
  'fr': [
    'Sources : votre serveur Jellyfin ou Navidrome, podcasts, radios du monde, musique libre (Audius, Jamendo)',
    'Lecteur : clips vidéo sans pub, paroles traduites, Enchaînement, minuteur, gestes',
    'Bibliothèque : playlists intelligentes, playlist par phrase, dossiers, export M3U et CSV, sauvegarde .breeze',
    'Découverte : vos goûts appris sur le téléphone, Mix du jour, sorties des artistes suivis, récap du mois',
    'Accueil : un bonjour qui change au fil de la journée, de vraies pochettes sur les tuiles de genres',
    'Stockage : Optimiser, mode voyage, radio hors ligne, téléchargements plus fluides',
    'Android Auto, nouveaux widgets en verre, écrans pliables et tablettes',
    "Mises à jour proposées à l'ouverture, avec leur taille et leurs nouveautés",
    'Aucun compte, aucun pistage',
  ],
  'en': [
    'Sources: your Jellyfin or Navidrome server, podcasts, world radios, free music (Audius, Jamendo)',
    'Player: ad-free music videos, translated lyrics, Seamless mix, sleep timer, gestures',
    'Library: smart playlists, playlists from a phrase, folders, M3U and CSV export, .breeze backups',
    'Discovery: your taste learned on the phone, Daily Mix, releases from followed artists, monthly recap',
    'Home: a greeting that changes through the day, real covers on genre tiles',
    'Storage: Optimiser, Travel mode, offline radio, smoother downloads',
    'Android Auto, new glass widgets, foldables and tablets',
    'Updates offered when the app opens, with their size and what is new',
    'No account, no tracking',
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
