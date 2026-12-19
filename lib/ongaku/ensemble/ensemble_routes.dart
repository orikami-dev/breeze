/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Ensemble »: its route (Library > Ensemble) and the links
/// that open it: `musify://ensemble/join?…` (the web page's « Ouvrir dans
/// Breeze ») and shared playlist links marked `?collab=1`.
///
/// Breeze 3.1: both ask first (`link_confirm.dart`). Until the listener
/// says yes a link connects to nothing and changes nothing.
library;

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/ensemble/collab_store.dart';
import 'package:musify/ongaku/ensemble/ensemble_controller.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/ensemble_page.dart';
import 'package:musify/ongaku/ensemble/link_confirm.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';
import 'package:musify/ongaku/l10n/ensemble_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/services/router_service.dart' show NavigationManager;
import 'package:musify/utilities/flutter_toast.dart';

/// Library > Ensemble.
const breezeEnsemblePath = '/library/ensemble';

/// Under the Library branch.
List<GoRoute> breezeEnsembleRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'ensemble',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeEnsemblePage(), state: state),
  ),
];

BuildContext? _context() {
  try {
    final context = NavigationManager().context;
    return context.mounted ? context : null;
  } catch (_) {
    return null;
  }
}

void _toast(String Function(EnsembleStrings strings) text) {
  final context = _context();
  if (context != null) showToast(context, text(EnsembleStrings.of(context)));
}

bool _endingsWatched = false;

/// Says how a guest session ended, wherever the listener is in the app.
void breezeEnsembleWatchEndings() {
  if (_endingsWatched) return;
  _endingsWatched = true;
  final ending = BreezeEnsemble.instance.lastEnding;
  ending.addListener(() {
    final why = ending.value;
    if (why != null && why != GuestEnding.left) {
      _toast((s) => s.ending(why));
    }
  });
}

/// Handles a link meant for « Ensemble »; false when it is not one.
bool breezeEnsembleLink(Uri? uri) {
  if (uri == null || uri.scheme != 'musify') return false;
  if (uri.host == 'ensemble') {
    unawaited(_join(uri));
    return true;
  }
  if (uri.host == 'playlist' && uri.queryParameters['collab'] == '1') {
    unawaited(_collab(uri));
    return true;
  }
  return false;
}

/// What a confirmed link does (replaced in tests: no socket, no lookup).
Future<void> Function(EnsembleJoinTarget target) breezeLinkJoin =
    BreezeEnsemble.instance.join;
Future<({String title, int added})?> Function(Uri uri) breezeLinkCollab =
    CollabStore.receive;

Future<void> _join(Uri uri) async {
  final target = EnsembleJoinTarget.parseAppLink(uri);
  if (target == null) {
    _toast((s) => s.linkError);
    return;
  }
  final ensemble = BreezeEnsemble.instance;
  if (ensemble.role.value == EnsembleRole.host) {
    _toast((s) => s.alreadyIn);
    return;
  }
  // Breeze 3.1: « Rejoindre l'écoute de <nom> ? » first.
  if (!await breezeConfirmJoin(target)) return;
  // A session may have started while the question was shown.
  if (ensemble.role.value == EnsembleRole.host) {
    _toast((s) => s.alreadyIn);
    return;
  }
  breezeEnsembleWatchEndings();
  try {
    unawaited(NavigationManager.router.push(breezeEnsemblePath));
  } catch (_) {}
  await breezeLinkJoin(target);
}

Future<void> _collab(Uri uri) async {
  try {
    // Breeze 3.1: « Ajouter la playlist « <nom> » ? » first, read from the
    // link alone (nothing is looked up before the answer).
    if (uri.pathSegments.length < 2) {
      _toast((s) => s.linkError);
      return;
    }
    final encoded = uri.pathSegments[1];
    final summary = breezeSharedPlaylistSummary(encoded);
    final go = await breezeConfirmPlaylistLink(
      encoded,
      merges: summary != null && CollabStore.wouldMerge(summary.title),
    );
    if (!go) return;
    final result = await breezeLinkCollab(uri);
    if (result == null) {
      _toast((s) => s.linkError);
    } else if (result.added < 0) {
      _toast((s) => s.collabImported(result.title));
    } else {
      _toast((s) => s.collabMerged(result.title, result.added));
    }
  } catch (e) {
    logger.log('Ensemble: shared playlist link failed: $e');
    _toast((s) => s.linkError);
  }
}
