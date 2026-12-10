/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/stats_strings.dart';
import 'package:musify/ongaku/reco/imported_taste.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/scrobble/lastfm_client.dart'
    show lastFmApiAccountUrl;
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/ongaku/stats/lastfm_import_client.dart';
import 'package:musify/ongaku/stats/lastfm_importer.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart'
    show MusifyTransferLibrary;
import 'package:musify/ongaku/widgets/glass_motion.dart' show showOndeaDialog;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of « Importer depuis Last.fm », under Settings.
const ondeaLastFmImportPath = '/settings/lastfm-import';

const _lastFmColor = Color(0xFFD51007);

/// The settings row (Scrobbling page, « Vos goûts »).
class OndeaLastFmImportRow extends StatelessWidget {
  const OndeaLastFmImportRow({super.key});

  @override
  Widget build(BuildContext context) {
    final s = StatsStrings.of(context);
    return ListenableBuilder(
      listenable: OndeaReco.store,
      builder: (context, _) {
        final imported = OndeaReco.store.imported;
        return OngakuSettingsRow(
          key: const ValueKey('lastfmImport'),
          title: s.importTitle,
          icon: Icons.download_rounded,
          description: imported == null
              ? s.importDescription
              : s.importedOn(_date(context, imported.at), imported.user),
          onTap: () => context.push(ondeaLastFmImportPath),
        );
      },
    );
  }
}

String _date(BuildContext context, DateTime date) {
  final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
  try {
    return DateFormat.yMMMMd(locale).format(date);
  } catch (_) {
    return DateFormat.yMMMMd('en').format(date);
  }
}

/// Settings > Sources > Scrobbling > « Importer depuis Last.fm »: the user
/// name (the scrobbling account's by default) and the user's own API key;
/// a bounded, read-only import with progress and « Annuler »; then
/// « Retirer l'import » and the « Last.fm – Coups de cœur » playlist.
class OndeaLastFmImportPage extends StatefulWidget {
  const OndeaLastFmImportPage({
    super.key,
    this.scrobbler,
    this.importer,
    this.createPlaylist,
  });

  /// For tests.
  final OndeaScrobbler? scrobbler;
  final LastFmImporter? importer;

  /// Creates the playlist (tests); the transfer assistant's way when null.
  final void Function(String name, List<Map<String, dynamic>> songs)?
  createPlaylist;

  @override
  State<OndeaLastFmImportPage> createState() => _OndeaLastFmImportPageState();
}

class _OndeaLastFmImportPageState extends State<OndeaLastFmImportPage> {
  late final OndeaScrobbler _scrobbler =
      (widget.scrobbler ?? OndeaScrobbler.instance)..load();
  late final TextEditingController _user = TextEditingController(
    text: _scrobbler.lastFmUser.value ?? '',
  );
  LastFmImporter? _importer;
  String? _created;

  LastFmImporter? _importerFor(String apiKey) {
    final given = widget.importer;
    if (given != null) return _importer ??= given..addListener(_changed);
    final current = _importer;
    if (current != null && current.client.apiKey == apiKey) return current;
    current?.removeListener(_changed);
    return _importer = LastFmImporter(
      client: LastFmImportClient(apiKey: apiKey),
      save: OndeaReco.setImported,
    )..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final importer = _importer;
    if (importer != null) {
      importer
        ..cancel()
        ..removeListener(_changed);
    }
    _user.dispose();
    super.dispose();
  }

  String _error(StatsStrings s, LastFmImportFailure? failure) =>
      switch (failure) {
        LastFmImportFailure.user =>
          cleanLastFmUser(_user.text) == null ? s.errorUserFormat : s.errorUser,
        LastFmImportFailure.key => s.errorKey,
        LastFmImportFailure.rate => s.errorRate,
        LastFmImportFailure.cancelled => s.cancelled,
        _ => s.errorNetwork,
      };

  Future<void> _start(LastFmImporter importer) async {
    FocusScope.of(context).unfocus();
    setState(() => _created = null);
    // The result shows in the « Importé le … » group below.
    await importer.run(_user.text);
  }

  Future<void> _remove() async {
    final s = StatsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.removeQuestion),
        content: Text(s.removeBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.remove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    OndeaReco.removeImported();
    setState(() => _created = null);
  }

  Future<void> _playlist(LastFmImporter importer, ImportedTaste taste) async {
    final s = StatsStrings.of(context);
    final result = await importer.matchLoved(taste.loved);
    if (!mounted || result == null) return;
    if (result.found.isNotEmpty) {
      try {
        final create = widget.createPlaylist;
        if (create != null) {
          create(s.playlistName, result.found);
        } else {
          MusifyTransferLibrary().create(s.playlistName, null, result.found);
        }
      } catch (_) {
        if (mounted) setState(() => _created = s.errorNetwork);
        return;
      }
    }
    if (!mounted) return;
    setState(
      () => _created = [
        s.playlistCreated(result.found.length),
        if (result.rateLimited) s.youtubeLimited,
      ].join(' '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = StatsStrings.of(context);
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.55);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([_scrobbler.changes, OndeaReco.store]),
        builder: (context, _) {
          final keys = _scrobbler.lastFmKeys;
          final importer = keys == null ? null : _importerFor(keys.apiKey);
          final imported = OndeaReco.store.imported;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(title: s.importTitle, showBack: true),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                            child: Text(
                              s.importDescription,
                              style: TextStyle(color: muted, fontSize: 15),
                            ),
                          ),
                          if (importer == null)
                            _noKey(s)
                          else
                            _form(s, importer),
                          if (imported != null && imported.source == 'lastfm')
                            _imported(s, imported, importer),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                            child: Text(
                              s.neverWrites,
                              style: TextStyle(fontSize: 12.5, color: muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
              const SliverMiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }

  Widget _noKey(StatsStrings s) => OngakuSettingsGroup(
    title: '',
    tint: _lastFmColor,
    children: [
      OngakuSettingsRow(
        key: const ValueKey('lastfmNeedKey'),
        title: 'Last.fm',
        icon: Icons.key_rounded,
        description: s.needKey,
      ),
      OngakuSettingsRow(
        title: s.keyLink,
        icon: Icons.open_in_new_rounded,
        onTap: () => launchURL(Uri.parse(lastFmApiAccountUrl)),
      ),
      OngakuSettingsRow(
        title: s.keySettings,
        icon: Icons.podcasts_rounded,
        onTap: () => context.push('/settings/scrobbling'),
      ),
    ],
  );

  Widget _form(StatsStrings s, LastFmImporter importer) {
    final colorScheme = Theme.of(context).colorScheme;
    final running = importer.running;
    final failed =
        importer.state == LastFmJobState.failed ||
        importer.state == LastFmJobState.cancelled;
    final step = switch (importer.step) {
      LastFmImportStep.artists => s.stepArtists,
      LastFmImportStep.tracks => s.stepTracks,
      LastFmImportStep.loved => s.stepLoved,
      null => '',
    };
    return OngakuSettingsGroup(
      title: '',
      tint: _lastFmColor,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            key: const ValueKey('lastfmUser'),
            controller: _user,
            enabled: !running,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 32,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _start(importer),
            decoration: InputDecoration(
              labelText: s.userLabel,
              counterText: '',
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        if (running) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: LinearProgressIndicator(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(step),
          ),
        ],
        if (failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _error(s, importer.failure),
              style: TextStyle(
                color: importer.state == LastFmJobState.cancelled
                    ? colorScheme.onSurface
                    : colorScheme.error,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: running
                ? OutlinedButton(
                    onPressed: importer.cancel,
                    child: Text(s.cancel),
                  )
                : FilledButton(
                    key: const ValueKey('lastfmStart'),
                    onPressed: () => _start(importer),
                    child: Text(s.start),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _imported(
    StatsStrings s,
    ImportedTaste taste,
    LastFmImporter? importer,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final matching = importer?.matching ?? false;
    final matched = importer?.matched;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: OngakuSettingsGroup(
        title: '',
        tint: _lastFmColor,
        children: [
          OngakuSettingsRow(
            title: s.importedOn(_date(context, taste.at), taste.user),
            icon: Icons.check_circle_outline_rounded,
            description: s.done(
              taste.artists.length,
              taste.tracks.length,
              taste.loved.length,
            ),
          ),
          if (importer != null && taste.loved.isNotEmpty) ...[
            OngakuSettingsRow(
              key: const ValueKey('lastfmPlaylist'),
              title: s.createPlaylist,
              icon: Icons.playlist_add_rounded,
              description: matching
                  ? s.matching(importer.matchDone, importer.matchTotal)
                  : _created,
              trailing: matching
                  ? TextButton(
                      onPressed: importer.cancel,
                      child: Text(s.cancel),
                    )
                  : null,
              onTap: matching ? null : () => _playlist(importer, taste),
            ),
            if (matching)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: LinearProgressIndicator(
                  value: importer.matchTotal == 0
                      ? null
                      : importer.matchDone / importer.matchTotal,
                ),
              ),
            if (!matching && matched != null && matched.missing.isNotEmpty)
              Material(
                type: MaterialType.transparency,
                child: ExpansionTile(
                  title: Text('${s.unmatched} (${matched.missing.length})'),
                  children: [
                    for (final track in matched.missing.take(500))
                      ListTile(
                        dense: true,
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
          ] else if (taste.loved.isEmpty)
            OngakuSettingsRow(
              title: s.noLoved,
              icon: Icons.favorite_border_rounded,
            ),
          OngakuSettingsRow(
            key: const ValueKey('lastfmRemove'),
            title: s.remove,
            icon: Icons.delete_outline_rounded,
            textColor: colorScheme.error,
            onTap: _remove,
          ),
        ],
      ),
    );
  }
}
