/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/import/track_matcher.dart';
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_queue.dart';
import 'package:musify/ongaku/transfert/transfer_readers.dart';
import 'package:musify/ongaku/transfert/transfer_store.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

/// The music transfer: playlists shared to Ondéa (or pasted, or offered
/// from the clipboard) go through one [TransferQueue].
class OndeaTransfer {
  OndeaTransfer({
    TransferStore? store,
    MusicAppDetector? detector,
    TransferQueue Function(TransferStore store)? queue,
    Future<String?> Function()? readClipboard,
  }) : store = store ?? HiveTransferStore(),
       detector = detector ?? MusicAppDetector(),
       _readClipboard = readClipboard ?? _systemClipboard {
    this.queue = queue?.call(this.store) ?? _defaultQueue(this.store);
  }

  static OndeaTransfer? _instance;
  static OndeaTransfer get instance => _instance ??= OndeaTransfer();

  /// Replaces the shared instance (tests).
  @visibleForTesting
  static set instance(OndeaTransfer value) => _instance = value;

  final TransferStore store;
  final MusicAppDetector detector;
  late final TransferQueue queue;
  final Future<String?> Function() _readClipboard;

  /// The music apps found on the phone; null until looked for.
  final installedApps = ValueNotifier<List<MusicApp>?>(null);

  /// A link that needs a yes first: a YouTube song shared from a playlist
  /// (Musify plays the song; the card asks about the whole playlist).
  final offer = ValueNotifier<PlaylistLink?>(null);

  /// Counts the playlists shared to Ondéa: the card above the app opens
  /// again at each one, even a playlist already in line.
  final shared = ValueNotifier<int>(0);

  /// How many assistant pages are open: the card above the app hides
  /// meanwhile (the page shows the same list).
  final assistantOpen = ValueNotifier<int>(0);

  /// The card in the library was closed.
  late final promoHidden = ValueNotifier<bool>(store.cardHidden);

  bool _started = false;
  StreamSubscription<String>? _shares;

  static TransferQueue _defaultQueue(TransferStore store) => TransferQueue(
    reader: OndeaTransferReader(),
    matcher: matchTracks,
    library: MusifyTransferLibrary(),
    store: store,
    fallbackName: (link) => TransfertStrings.forLanguage(
      PlatformDispatcher.instance.locale.languageCode,
    ).playlistOf(link.service.label),
  );

  static Future<String?> _systemClipboard() async {
    // hasStrings only looks at the clip's type: Android 12+ shows its
    // "pasted from your clipboard" notice for getData alone.
    if (!await Clipboard.hasStrings()) return null;
    return (await Clipboard.getData(Clipboard.kTextPlain))?.text;
  }

  /// Listens to shares (once; Android only).
  void start() {
    if (_started) return;
    _started = true;
    if (!isAndroidPlatform) return;
    try {
      _shares = ReceiveSharingIntent.getTextStream().listen(
        handleSharedText,
        onError: (Object _) {},
      );
      unawaited(_initialShare());
    } on Object catch (_) {
      // No sharing plugin (desktop builds, tests).
    }
  }

  Future<void> _initialShare() async {
    try {
      final text = await ReceiveSharingIntent.getInitialText();
      handleSharedText(text, initial: true);
    } on Object catch (_) {}
  }

  Future<void> dispose() async {
    await _shares?.cancel();
    _shares = null;
    _started = false;
  }

  /// A text shared to Ondéa. Playlist links start an import; anything
  /// else is left to Musify (YouTube songs). [initial]: the share that
  /// opened the app, which Android gives again when the app is reopened
  /// from the recent apps: a playlist already imported is then ignored.
  SubmitResult? handleSharedText(String? text, {bool initial = false}) {
    final link = recognizePlaylistLink(text);
    if (link == null) return null;
    if (link.hasSong) {
      if (!initial && !queue.knows(link)) offer.value = link;
      return null;
    }
    final result = queue.submit(link, quietIfKnown: initial);
    if (!initial) shared.value++;
    return result;
  }

  /// Imports [link] from the assistant's field or the clipboard prompt.
  SubmitResult submit(
    PlaylistLink link, {
    TransferOrigin origin = TransferOrigin.link,
  }) {
    if (offer.value == link) offer.value = null;
    return queue.submit(link, origin: origin);
  }

  /// A playlist link in the clipboard, not imported yet and never offered
  /// before (each link is offered once). Reads the clipboard: call it only
  /// when the assistant opens or comes back to the front.
  Future<PlaylistLink?> clipboardOffer() async {
    try {
      final link = recognizePlaylistLink(await _readClipboard());
      if (link == null || link.hasSong) return null;
      if (store.wasOffered(link.key) || queue.knows(link)) return null;
      await store.markOffered(link.key);
      return link;
    } on Object catch (_) {
      return null;
    }
  }

  /// Looks for the music apps (cheap: one question per known package).
  Future<List<MusicApp>> refreshApps() async {
    final apps = await detector.installed();
    installedApps.value = apps;
    return apps;
  }

  /// Opens [app] so the listener can share a playlist from it.
  Future<bool> openApp(MusicApp app) => detector.open(app);

  /// Hides the library card for good.
  Future<void> hidePromo() async {
    promoHidden.value = true;
    await store.hideCard();
  }

  /// Whether nothing was ever transferred (the library card shows only
  /// then).
  bool get nothingImported => store.records.isEmpty && queue.jobs.isEmpty;
}

/// Writes transferred playlists with Musify's own playlist functions, so
/// they are ordinary custom playlists (folders, downloads, backups).
class MusifyTransferLibrary implements TransferLibrary {
  // Musify's functions only use the context for their messages.
  BuildContext get _context => NavigationManager().context;

  @override
  String create(String name, String? image, List<Map<String, dynamic>> songs) {
    final (_, id) = createCustomPlaylist(name, image, _context);
    addSongsInCustomPlaylist(_context, id, songs);
    return id;
  }

  @override
  int addSongs(String playlistId, List<Map<String, dynamic>> songs) {
    final before = _count(playlistId);
    addSongsInCustomPlaylist(_context, playlistId, songs);
    return _count(playlistId) - before;
  }

  int _count(String playlistId) {
    for (final playlist in getUserCustomPlaylists()) {
      if (playlist['ytid']?.toString() == playlistId) {
        return (playlist['list'] as List?)?.length ?? 0;
      }
    }
    return 0;
  }

  @override
  bool exists(String playlistId) => getUserCustomPlaylists().any(
    (playlist) => playlist['ytid']?.toString() == playlistId,
  );
}
