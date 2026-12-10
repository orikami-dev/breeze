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
import 'package:musify/ongaku/l10n/maj_strings.dart';
import 'package:musify/ongaku/maj/update_service.dart';
import 'package:musify/widgets/custom_bar.dart';

/// Breeze 2.3 « Mises à jour »: Paramètres > À propos >
/// « Rechercher une mise à jour », which says « Breeze 2.4 disponible »
/// when one waits.
class BreezeCheckUpdateRow extends StatelessWidget {
  const BreezeCheckUpdateRow({
    super.key,
    required this.title,
    required this.onTap,
  });

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: breezeUpdatePending,
      builder: (context, version, _) => CustomBar(
        title,
        FluentIcons.arrow_sync_24_regular,
        description: version == null
            ? null
            : MajStrings.of(context).availableShort(version),
        trailing: version == null ? null : const BreezeUpdateDot(),
        onTap: onTap,
      ),
    );
  }
}

/// The small dot of an update waiting.
class BreezeUpdateDot extends StatelessWidget {
  const BreezeUpdateDot({super.key, this.size = 10});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('breeze-update-dot'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colorScheme.primary,
        shape: BoxShape.circle,
        border: Border.all(color: colorScheme.surface, width: 1.5),
      ),
    );
  }
}

/// [child] with the dot at its top right while an update waits.
class BreezeUpdateBadge extends StatelessWidget {
  const BreezeUpdateBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: breezeUpdatePending,
      child: child,
      builder: (context, version, child) => Stack(
        clipBehavior: Clip.none,
        children: [
          child!,
          if (version != null)
            const Positioned(top: 1, right: 1, child: BreezeUpdateDot()),
        ],
      ),
    );
  }
}
