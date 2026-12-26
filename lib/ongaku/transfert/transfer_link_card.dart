/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';

/// « Importer cette playlist ? », for a playlist link pasted in the search
/// field (Breeze 3.2).
class OndeaLinkCard extends StatelessWidget {
  const OndeaLinkCard({super.key, required this.link, required this.onImport});

  final PlaylistLink link;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    // Unknown until a short link is followed: « playlist » then.
    final album = !link.short && link.kind == PlaylistKind.album;
    return Material(
      color: colorScheme.surfaceContainerLow,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            ServiceLogo(link.service, size: 44),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.importThis(album: album),
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    link.service.label,
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(onPressed: onImport, child: Text(s.importAction)),
          ],
        ),
      ),
    );
  }
}
