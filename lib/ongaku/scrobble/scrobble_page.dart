/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/scrobble_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/scrobble/scrobble_errors.dart';
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of the Scrobbling page, under Settings.
const ondeaScrobblePath = '/settings/scrobbling';

/// Routes to add under the settings route: `/settings/scrobbling`.
List<GoRoute> ondeaScrobbleRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'scrobbling',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaScrobblePage(), state: state),
  ),
];

/// Search words of the settings row (for `OndeaSettingsItem.terms`).
List<String> ondeaScrobbleSettingsTerms(BuildContext context) {
  final s = ScrobbleStrings.of(context);
  return [
    s.title,
    s.entryDescription,
    'scrobble',
    'listenbrainz',
    'last.fm',
    'lastfm',
    'écoutes',
  ];
}

/// The "Scrobbling" row for the Sources section of the settings.
Widget ondeaScrobbleSettingsEntry(BuildContext context) =>
    const _ScrobbleEntry();

const _listenBrainzColor = Color(0xFFEB743B);
const _lastFmColor = Color(0xFFD51007);

class _ScrobbleEntry extends StatelessWidget {
  const _ScrobbleEntry();

  @override
  Widget build(BuildContext context) {
    final s = ScrobbleStrings.of(context);
    final scrobbler = OndeaScrobbler.instance..load();
    return ListenableBuilder(
      listenable: scrobbler.changes,
      builder: (context, _) {
        final names = [
          if (scrobbler.listenBrainzUser.value != null) 'ListenBrainz',
          if (scrobbler.lastFmAvailable && scrobbler.lastFmUser.value != null)
            'Last.fm',
        ];
        return OngakuSettingsRow(
          title: s.title,
          icon: Icons.podcasts_rounded,
          description: names.isEmpty ? s.entryDescription : names.join(' · '),
          onTap: () => context.push(ondeaScrobblePath),
        );
      },
    );
  }
}

/// Settings > Sources > Scrobbling: ListenBrainz (user token), Last.fm
/// (only when the app has its API keys), pause, listens waiting.
class OndeaScrobblePage extends StatefulWidget {
  const OndeaScrobblePage({super.key, this.scrobbler});

  /// The scrobbler shown (tests); [OndeaScrobbler.instance] by default.
  final OndeaScrobbler? scrobbler;

  @override
  State<OndeaScrobblePage> createState() => _OndeaScrobblePageState();
}

class _OndeaScrobblePageState extends State<OndeaScrobblePage> {
  late final OndeaScrobbler _scrobbler =
      widget.scrobbler ?? OndeaScrobbler.instance;

  @override
  void initState() {
    super.initState();
    _scrobbler.load();
  }

  Future<void> _connectListenBrainz() async {
    await showOndeaDialog<void>(
      context: context,
      builder: (_) => _ListenBrainzDialog(scrobbler: _scrobbler),
    );
  }

  Future<void> _connectLastFm() async {
    await showOndeaDialog<void>(
      context: context,
      builder: (_) => _LastFmDialog(scrobbler: _scrobbler),
    );
  }

  Future<void> _disconnect(ScrobbleService service, String name) async {
    final s = ScrobbleStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.disconnectQuestion(name)),
        content: _scrobbler.queue.countFor(service) > 0
            ? Text(s.disconnectBody)
            : null,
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
            child: Text(s.disconnect),
          ),
        ],
      ),
    );
    if (confirmed == true) await _scrobbler.disconnect(service);
  }

  @override
  Widget build(BuildContext context) {
    final s = ScrobbleStrings.of(context);
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: ListenableBuilder(
        listenable: _scrobbler.changes,
        builder: (context, _) => CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(title: s.title, showBack: true),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _account(
                          context,
                          service: ScrobbleService.listenBrainz,
                          name: 'ListenBrainz',
                          tint: _listenBrainzColor,
                          icon: Icons.headphones_rounded,
                          user: _scrobbler.listenBrainzUser.value,
                          hint: s.listenBrainzHint,
                          onConnect: _connectListenBrainz,
                        ),
                        if (_scrobbler.lastFmAvailable)
                          _account(
                            context,
                            service: ScrobbleService.lastFm,
                            name: 'Last.fm',
                            tint: _lastFmColor,
                            icon: Icons.graphic_eq_rounded,
                            user: _scrobbler.lastFmUser.value,
                            hint: s.lastFmHint,
                            onConnect: _connectLastFm,
                          ),
                        _sending(context, s),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            s.rule,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.3,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.5,
                              ),
                            ),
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
        ),
      ),
    );
  }

  Widget _account(
    BuildContext context, {
    required ScrobbleService service,
    required String name,
    required Color tint,
    required IconData icon,
    required String? user,
    required String hint,
    required VoidCallback onConnect,
  }) {
    final s = ScrobbleStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final expired = _scrobbler.expired.value.contains(service);
    return OngakuSettingsGroup(
      // The row names the service: no caption above it.
      title: '',
      tint: tint,
      children: [
        if (user == null)
          OngakuSettingsRow(
            title: name,
            icon: icon,
            description: hint,
            trailing: _action(context, s.connect),
            onTap: onConnect,
          )
        else ...[
          OngakuSettingsRow(
            title: name,
            icon: icon,
            description: expired
                ? s.expired
                : user.isEmpty
                ? null
                : s.connectedAs(user),
            trailing: expired ? _action(context, s.connect) : null,
            onTap: expired ? onConnect : null,
          ),
          OngakuSettingsRow(
            title: s.disconnect,
            icon: Icons.logout_rounded,
            textColor: colorScheme.error,
            onTap: () => _disconnect(service, name),
          ),
        ],
      ],
    );
  }

  Widget _action(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.primary,
    ),
  );

  Widget _sending(BuildContext context, ScrobbleStrings s) {
    final waiting = _scrobbler.pending.value;
    return OngakuSettingsGroup(
      title: s.groupSending,
      tint: const Color(0xFF8E8E93),
      children: [
        OngakuSettingsRow(
          title: s.pause,
          icon: Icons.pause_rounded,
          description: s.pauseDescription,
          trailing: Switch(
            value: _scrobbler.paused.value,
            onChanged: (value) => unawaited(_scrobbler.setPaused(value)),
          ),
        ),
        OngakuSettingsRow(
          title: s.pending,
          icon: Icons.schedule_rounded,
          description: waiting > 0 ? s.pendingDescription : null,
          trailing: Text(
            '$waiting',
            key: const ValueKey('scrobblePending'),
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: 0.5),
            ),
          ),
          onTap: waiting > 0 ? () => unawaited(_scrobbler.flush()) : null,
        ),
      ],
    );
  }
}

/// Message for a failed sign-in.
String _errorText(ScrobbleStrings s, Object error, {required bool token}) =>
    error is ScrobbleException && error.failure == ScrobbleFailure.auth
    ? (token ? s.tokenRefused : s.loginRefused)
    : s.networkError;

class _ListenBrainzDialog extends StatefulWidget {
  const _ListenBrainzDialog({required this.scrobbler});

  final OndeaScrobbler scrobbler;

  @override
  State<_ListenBrainzDialog> createState() => _ListenBrainzDialogState();
}

class _ListenBrainzDialogState extends State<_ListenBrainzDialog> {
  final _token = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final s = ScrobbleStrings.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.scrobbler.connectListenBrainz(_token.text);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _errorText(s, e, token: true);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ScrobbleStrings.of(context);
    return AlertDialog(
      title: const Text('ListenBrainz'),
      content: TextField(
        key: const ValueKey('scrobbleToken'),
        controller: _token,
        autofocus: true,
        enabled: !_busy,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        maxLength: 128,
        decoration: InputDecoration(
          labelText: s.tokenLabel,
          helperText: s.tokenHelp,
          errorText: _error,
          counterText: '',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy ? const _Spinner() : Text(s.connect),
        ),
      ],
    );
  }
}

class _LastFmDialog extends StatefulWidget {
  const _LastFmDialog({required this.scrobbler});

  final OndeaScrobbler scrobbler;

  @override
  State<_LastFmDialog> createState() => _LastFmDialogState();
}

class _LastFmDialogState extends State<_LastFmDialog> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final s = ScrobbleStrings.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.scrobbler.connectLastFm(_user.text, _password.text);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _errorText(s, e, token: false);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ScrobbleStrings.of(context);
    return AlertDialog(
      title: const Text('Last.fm'),
      content: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('scrobbleUser'),
              controller: _user,
              autofocus: true,
              enabled: !_busy,
              autocorrect: false,
              maxLength: 64,
              autofillHints: const [AutofillHints.username],
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: s.username,
                counterText: '',
              ),
            ),
            TextField(
              key: const ValueKey('scrobblePassword'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 256,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: s.password,
                helperText: s.passwordNote,
                errorText: _error,
                counterText: '',
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy ? const _Spinner() : Text(s.connect),
        ),
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
