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
import 'package:musify/ongaku/filtres/filtres_actions.dart';
import 'package:musify/ongaku/filtres/offline_radio_service.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart' show userOfflineSongs;

/// Breeze 2.3: « Radio hors ligne » card. On Home ([onlyOffline]) it shows
/// itself only without a network; in the Library it is always there once
/// something plays offline.
class OndeaOfflineRadioCard extends StatelessWidget {
  const OndeaOfflineRadioCard({super.key, this.onlyOffline = false});

  final bool onlyOffline;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        ondeaOfflineChanges,
        ondeaOfflineSongsView,
        localSongs,
      ]),
      builder: (context, _) {
        if (onlyOffline && !ondeaIsOffline()) return const SizedBox.shrink();
        if (userOfflineSongs.value.isEmpty && localSongs.value.isEmpty) {
          return const SizedBox.shrink();
        }
        return RepaintBoundary(child: _Card(prominent: onlyOffline));
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.prominent});

  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final strings = FiltresStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final accent = colorScheme.primary;
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, prominent ? 12 : 14, margin, 6),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Semantics(
            button: true,
            label: strings.offlineRadio,
            child: OngakuPressable(
              key: const ValueKey('ondea-offline-radio'),
              onTap: () => ondeaStartOfflineRadio(context),
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(18),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        accent.withValues(alpha: prominent ? 0.9 : 0.22),
                        Color.alphaBlend(
                          colorScheme.tertiary.withValues(
                            alpha: prominent ? 0.75 : 0.16,
                          ),
                          colorScheme.surfaceContainerLow,
                        ),
                      ],
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(prominent ? 18 : 14),
                    child: Row(
                      children: [
                        Icon(
                          Icons.radio_rounded,
                          size: prominent ? 34 : 28,
                          color: prominent ? colorScheme.onPrimary : accent,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                strings.offlineRadio,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: prominent ? 20 : 17,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: prominent
                                      ? colorScheme.onPrimary
                                      : colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                prominent
                                    ? strings.offlineRadioHome
                                    : strings.offlineRadioDesc,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color:
                                      (prominent
                                              ? colorScheme.onPrimary
                                              : colorScheme.onSurface)
                                          .withValues(alpha: 0.75),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(
                          Icons.play_circle_fill_rounded,
                          size: 40,
                          color: prominent ? colorScheme.onPrimary : accent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
