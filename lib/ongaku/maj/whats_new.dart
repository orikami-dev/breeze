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
const breezeBundledNotesVersion = '3.3.0';

const breezeBundledNotes = <String, List<String>>{
  'fr': [
    'Android TV et Android Auto : le même accueil, avec les mêmes rubriques, dans votre ordre',
    'Android TV : « Radios » dans la barre, avec vos stations favorites, les genres et les pays',
    "Android TV : « Personnaliser l'accueil » se règle à la télécommande",
    "Android Auto : vos mixes, les découvertes de la semaine et « Parce que vous avez écouté » sur l'accueil",
    'Android TV : humeurs et genres avec leurs icônes dans Explorer, et des radios dans la recherche',
    'Android TV : ouverture nettement plus rapide, directement au bon format',
    "Android TV : le lecteur s'ouvre dès que vous choisissez un titre",
    'Android TV : la carte de Breeze et son logo au démarrage prennent les couleurs du thème choisi',
    'Lecture : bien moins de demandes à YouTube, et un message clair quand il les limite',
    'Android TV : « Couche sonore » est maintenant un réglage à part, dans Son',
  ],
  'en': [
    'Android TV and Android Auto: the same Home, with the same sections, in your order',
    'Android TV: Radios in the side bar, with your favourite stations, genres and countries',
    'Android TV: Customize Home now works with the remote',
    'Android Auto: your mixes, Discover Weekly and "Because you listened to" on Home',
    'Android TV: moods and genres with their icons in Explore, and radio stations in Search',
    'Android TV: opens much faster, straight in the right format',
    'Android TV: the player opens as soon as you choose a song',
    "Android TV: Breeze's card and its opening logo take the colours of the chosen theme",
    'Playback: far fewer requests to YouTube, and a clear message when it limits them',
    'Android TV: Sound layer is now its own setting, in Sound',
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
