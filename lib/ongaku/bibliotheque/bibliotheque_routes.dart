/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/backup_page.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/recap/recap_banner.dart';
import 'package:musify/ongaku/recap/recap_page.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

export 'package:musify/ongaku/bibliotheque/backup_page.dart'
    show ondeaBackupPath, ondeaBackupSettingsEntry;
export 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener, registerOndeaBackupBox;
export 'package:musify/ongaku/bibliotheque/ongaku_import.dart'
    show breezeOfferOngakuImport, ondeaFormerAppImportSettingsEntry;
export 'package:musify/ongaku/recap/recap_banner.dart'
    show OndeaRecapBanner, ondeaRecapPath, openOndeaRecap;

/// Settings > Sauvegarde ([ondeaBackupPath]). Goes in the settings
/// branch's routes.
GoRoute ondeaBackupRoute(PushPageBuilder pushPage) => GoRoute(
  path: 'backup',
  pageBuilder: (context, state) => pushPage(
    child: OndeaBackupPage(
      // Breeze 2.3: `?from=former` (`?from=ongaku` from 2.2 links too).
      fromFormerApp: state.uri.queryParameters['from'] != null,
    ),
    state: state,
  ),
);

/// "Ton année en musique", above the tabs and the mini player. Goes in the
/// router's top-level routes, next to the shell.
GoRoute ondeaRecapRoute() => GoRoute(
  path: ondeaRecapPath,
  pageBuilder: (context, state) => CustomTransitionPage<void>(
    key: state.pageKey,
    fullscreenDialog: true,
    transitionDuration: OngakuMotion.slow,
    child: const OndeaRecapPage(),
    transitionsBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: OngakuMotion.curve,
        reverseCurve: OngakuMotion.curveIn,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  ),
);
