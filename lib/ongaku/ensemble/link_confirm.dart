/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: a link that would act alone asks first.
///
/// Any app or web page can open `musify://ensemble/join?…` (follow another
/// phone's playback) or `musify://playlist/custom/…` (add a playlist). The
/// link is only a proposal: Breeze shows what it would do, with the names
/// the link gives, and does nothing (no connection, no lookup, no change)
/// until the listener says yes. One question at a time: links that arrive
/// while one is shown are dropped.
library;

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/l10n/ensemble_strings.dart';
import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/services/router_service.dart' show NavigationManager;

/// Where the question is shown: the app's navigator (a test's own).
BuildContext? Function() breezeLinkContext = _appContext;

BuildContext? _appContext() {
  try {
    final context = NavigationManager().context;
    return context.mounted ? context : null;
  } catch (_) {
    return null;
  }
}

/// A link may be what started the app: its first screen comes a moment
/// later.
Future<BuildContext?> _context() async {
  for (var i = 0; i < 50; i++) {
    final context = breezeLinkContext();
    if (context != null) return context;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

bool _asking = false;

Future<bool> _ask({
  required IconData icon,
  required String Function(EnsembleStrings strings) title,
  required String Function(EnsembleStrings strings) body,
  required String Function(EnsembleStrings strings) action,
}) async {
  if (_asking) return false;
  _asking = true;
  try {
    final context = await _context();
    if (context == null || !context.mounted) return false;
    final strings = EnsembleStrings.of(context);
    final yes = await showOndeaDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        key: const ValueKey('breeze-link-ask'),
        scrollable: true,
        icon: Icon(icon, color: Theme.of(dialog).colorScheme.primary),
        title: Text(title(strings), textAlign: TextAlign.center),
        content: Text(body(strings), textAlign: TextAlign.center),
        actions: [
          TextButton(
            key: const ValueKey('breeze-link-no'),
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            key: const ValueKey('breeze-link-yes'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(action(strings)),
          ),
        ],
      ),
    );
    return yes ?? false;
  } finally {
    _asking = false;
  }
}

/// « Rejoindre l'écoute de <nom> ? » for a join link: the host's name as
/// the link gives it, and that it is a phone of the local network.
Future<bool> breezeConfirmJoin(EnsembleJoinTarget target) {
  final name = target.name;
  return _ask(
    icon: Icons.groups_rounded,
    title: (s) => name == null ? s.joinAskAnon : s.joinAsk(name),
    body: (s) => s.joinAskBody(target.host),
    action: (s) => s.join,
  );
}

/// What a playlist link holds, read from the link alone (no network).
({String title, int songs})? breezeSharedPlaylistSummary(String encoded) {
  try {
    final playlist = ondeaSafeSharedPlaylist(
      jsonDecode(utf8.decode(base64Url.decode(encoded))),
    );
    if (playlist == null) return null;
    return (
      title: playlist['title'] as String,
      songs: (playlist['list'] as List).length,
    );
  } catch (_) {
    return null;
  }
}

/// « Ajouter la playlist « <nom> » ? (<n> titres) » for a shared playlist
/// link; [merges] when its songs go into a playlist the listener shares.
/// True to go on. A link that cannot be read is not a question: true too,
/// so that the caller says so as it always did (it adds nothing).
Future<bool> breezeConfirmPlaylistLink(String encoded, {bool merges = false}) {
  final summary = breezeSharedPlaylistSummary(encoded);
  if (summary == null) return Future.value(true);
  return _ask(
    icon: Icons.playlist_add_rounded,
    title: (s) => s.playlistAsk(summary.title),
    body: (s) => merges
        ? '${s.songCount(summary.songs)}\n${s.playlistMerge}'
        : s.songCount(summary.songs),
    action: (s) => s.add,
  );
}
