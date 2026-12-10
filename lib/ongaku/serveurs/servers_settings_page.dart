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

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show OndeaEmptyMessage;
import 'package:musify/ongaku/l10n/serveurs_strings.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart' show OndeaPill;
import 'package:musify/ongaku/serveurs/server_art_proxy.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_net.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Colour of a server's icon tile: Jellyfin's violet, Navidrome's blue.
Color serverKindColor(ServerKind kind) => switch (kind) {
  ServerKind.jellyfin => const Color(0xFFAA5CC3),
  ServerKind.subsonic => const Color(0xFF0A84FF),
};

String serverKindLabel(ServeursStrings s, ServerKind kind) => switch (kind) {
  ServerKind.jellyfin => s.typeJellyfin,
  ServerKind.subsonic => s.typeSubsonic,
};

/// Search words of the settings row (for `OndeaSettingsItem.terms`).
List<String> breezeServersSettingsTerms(BuildContext context) {
  final s = ServeursStrings.of(context);
  return [
    s.servers,
    s.entryDescription,
    'serveur',
    'server',
    'jellyfin',
    'navidrome',
    'subsonic',
    'airsonic',
    'gonic',
  ];
}

/// The « Serveurs » row of Settings > Sources.
Widget breezeServersSettingsEntry(BuildContext context) =>
    const _ServersEntry();

class _ServersEntry extends StatelessWidget {
  const _ServersEntry();

  @override
  Widget build(BuildContext context) {
    final s = ServeursStrings.of(context);
    final store = ServerStore.instance..load();
    return ValueListenableBuilder<List<MusicServer>>(
      valueListenable: store.servers,
      builder: (context, servers, _) => OngakuSettingsRow(
        title: s.servers,
        icon: FluentIcons.server_24_regular,
        description: servers.isEmpty
            ? s.entryDescription
            : s.serverCount(servers.length),
        onTap: () => Navigator.of(
          context,
        ).push(CupertinoPageRoute<void>(builder: (_) => const ServersPage())),
      ),
    );
  }
}

/// Settings > Sources > Serveurs: the servers added, each with its state,
/// and « Ajouter un serveur ».
class ServersPage extends StatefulWidget {
  const ServersPage({super.key, this.store});

  /// Tests pass their own; [ServerStore.instance] by default.
  final ServerStore? store;

  @override
  State<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<ServersPage> {
  late final ServerStore _store = widget.store ?? ServerStore.instance;

  @override
  void initState() {
    super.initState();
    _store.load();
    _checkAll();
  }

  void _checkAll() {
    if (offlineMode.value) return;
    for (final server in _store.servers.value) {
      unawaited(_store.check(server));
    }
  }

  Future<void> _open(MusicServer? server) async {
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => ServerEditPage(server: server, store: _store),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ServeursStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([_store.servers, _store.statuses]),
        builder: (context, _) {
          final servers = _store.servers.value;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(title: s.servers, showBack: true),
              ),
              if (servers.isEmpty)
                SliverToBoxAdapter(
                  child: OndeaEmptyMessage(
                    icon: FluentIcons.server_24_regular,
                    title: s.emptyTitle,
                    body: s.emptyBody,
                    action: s.addServer,
                    onAction: () => _open(null),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(margin, 18, margin, 0),
                  sliver: SliverList.list(
                    children: [
                      OngakuSettingsGroup(
                        title: '',
                        tint: const Color(0xFF0A84FF),
                        children: [
                          for (final server in servers)
                            OngakuSettingsRow(
                              key: ValueKey('server-${server.id}'),
                              title: server.displayName,
                              icon: FluentIcons.server_24_regular,
                              iconColor: serverKindColor(server.kind),
                              description: _caption(s, server),
                              onTap: () => _open(server),
                            ),
                        ],
                      ),
                      OngakuSettingsGroup(
                        title: '',
                        tint: const Color(0xFF34C759),
                        children: [
                          OngakuSettingsRow(
                            title: s.addServer,
                            icon: Icons.add_rounded,
                            onTap: () => _open(null),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              const SliverMiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }

  String _caption(ServeursStrings s, MusicServer server) {
    final status = s.status(_store.statusOf(server.id));
    return [
      serverKindLabel(s, server.kind),
      server.username,
      if (status.isNotEmpty) status,
    ].join(' · ');
  }
}

/// Adding or editing a server: type, address, user, password, then
/// « Se connecter ». Removing it, when editing.
class ServerEditPage extends StatefulWidget {
  const ServerEditPage({super.key, this.server, this.store});

  final MusicServer? server;
  final ServerStore? store;

  @override
  State<ServerEditPage> createState() => _ServerEditPageState();
}

class _ServerEditPageState extends State<ServerEditPage> {
  late final ServerStore _store = widget.store ?? ServerStore.instance;
  late final _address = TextEditingController(text: widget.server?.address);
  late final _user = TextEditingController(text: widget.server?.username);
  final _password = TextEditingController();
  late ServerKind? _kind = widget.server?.kind;
  bool _busy = false;
  bool _showPassword = false;
  ServerFailure? _error;

  @override
  void dispose() {
    _address.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _plainHttp {
    final text = _address.text.trim();
    if (text.isEmpty) return false;
    return normalizeServerAddress(text)?.isScheme('http') ?? false;
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final server = await _store.connect(
        kind: _kind,
        address: _address.text,
        username: _user.text,
        password: _password.text,
        previous: widget.server,
      );
      if (server.kind == ServerKind.subsonic) {
        unawaited(ServerArtProxy.ensureStarted(_store).catchError((_) {}));
      }
      // The list shows « Connecté » under it.
      if (mounted) unawaited(Navigator.of(context).maybePop());
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.failure);
    } catch (_) {
      if (mounted) setState(() => _error = ServerFailure.unreachable);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final server = widget.server;
    if (server == null) return;
    final s = ServeursStrings.of(context);
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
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
        );
      },
    );
    if (confirmed != true) return;
    await _store.remove(server);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final s = ServeursStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final canConnect =
        !_busy &&
        _address.text.trim().isNotEmpty &&
        _user.text.trim().isNotEmpty &&
        _password.text.isNotEmpty;

    InputDecoration field(String label, {String? hint, Widget? suffix}) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          suffixIcon: suffix,
          filled: true,
          fillColor: colorScheme.surfaceContainerLow,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        );

    return Scaffold(
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(
              title: widget.server?.displayName ?? s.addServer,
              showBack: true,
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 18, margin, 24),
            sliver: SliverList.list(
              children: [
                Text(
                  s.type,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kind in <ServerKind?>[
                      null,
                      ...ServerKind.values,
                    ])
                      OndeaPill(
                        key: ValueKey('server-kind-${kind?.name ?? 'auto'}'),
                        label: kind == null
                            ? s.typeAuto
                            : serverKindLabel(s, kind),
                        selected: _kind == kind,
                        onTap: _busy
                            ? () {}
                            : () => setState(() => _kind = kind),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                TextField(
                  key: const ValueKey('server-address'),
                  controller: _address,
                  enabled: !_busy,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: field(s.address, hint: s.addressHint),
                  onChanged: (_) => setState(() => _error = null),
                ),
                if (_plainHttp)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    child: Row(
                      children: [
                        Icon(
                          FluentIcons.lock_open_24_regular,
                          size: 16,
                          color: colorScheme.onSurface.withValues(alpha: 0.55),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            s.httpWarning,
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('server-user'),
                  controller: _user,
                  enabled: !_busy,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                  decoration: field(s.user),
                  onChanged: (_) => setState(() => _error = null),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('server-password'),
                  controller: _password,
                  enabled: !_busy,
                  obscureText: !_showPassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  decoration: field(
                    s.password,
                    suffix: IconButton(
                      tooltip: s.password,
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                      icon: Icon(
                        _showPassword
                            ? FluentIcons.eye_off_24_regular
                            : FluentIcons.eye_24_regular,
                      ),
                    ),
                  ),
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) {
                    if (canConnect) _connect();
                  },
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        s.error(_error!),
                        key: const ValueKey('server-error'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 22),
                FilledButton(
                  key: const ValueKey('server-connect'),
                  onPressed: canConnect ? _connect : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _busy
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colorScheme.onPrimary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(s.connecting),
                          ],
                        )
                      : Text(s.connect),
                ),
                if (widget.server != null) ...[
                  const SizedBox(height: 12),
                  TextButton(
                    key: const ValueKey('server-remove'),
                    onPressed: _busy ? null : _remove,
                    style: TextButton.styleFrom(
                      foregroundColor: colorScheme.error,
                      minimumSize: const Size.fromHeight(46),
                    ),
                    child: Text(s.remove),
                  ),
                ],
              ],
            ),
          ),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}
