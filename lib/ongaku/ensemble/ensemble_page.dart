/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Ensemble »: the page. Without a session: start one, or
/// join one nearby. As host: the QR code, guests, Party Mode and its
/// queue. As guest: how in step it is, what plays, leave. Shared
/// playlists in every case. Each part listens to its own notifier, so the
/// page is never rebuilt as a whole by a session's ticking.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/ensemble/collab_store.dart';
import 'package:musify/ongaku/ensemble/ensemble_controller.dart';
import 'package:musify/ongaku/ensemble/ensemble_discovery.dart';
import 'package:musify/ongaku/ensemble/ensemble_host.dart';
import 'package:musify/ongaku/ensemble/ensemble_routes.dart'
    show breezeEnsembleWatchEndings;
import 'package:musify/ongaku/ensemble/ensemble_widgets.dart';
import 'package:musify/ongaku/ensemble/party_queue.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/ensemble_strings.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists;
import 'package:musify/services/router_service.dart' show NavigationManager;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:share_plus/share_plus.dart';

class BreezeEnsemblePage extends StatefulWidget {
  const BreezeEnsemblePage({super.key, this.scan});

  /// Look for sessions nearby when the page opens; by default yes, except
  /// in tests (no broadcast leaves the machine).
  final bool? scan;

  static final bool _testing = Platform.environment.containsKey('FLUTTER_TEST');

  @override
  State<BreezeEnsemblePage> createState() => _BreezeEnsemblePageState();
}

class _BreezeEnsemblePageState extends State<BreezeEnsemblePage> {
  final _nearby = ValueNotifier<List<NearbySession>>(const []);
  final _scanning = ValueNotifier<bool>(false);
  final _starting = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    final scan = widget.scan ?? !BreezeEnsemblePage._testing;
    if (scan && !BreezeEnsemble.instance.active) unawaited(_scan());
  }

  @override
  void dispose() {
    _nearby.dispose();
    _scanning.dispose();
    _starting.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_scanning.value) return;
    _scanning.value = true;
    _nearby.value = const [];
    await findNearbySessions(
      duration: const Duration(seconds: 3),
      onFound: (found) {
        if (mounted) _nearby.value = found;
      },
    );
    if (mounted) _scanning.value = false;
  }

  Future<void> _host() async {
    if (_starting.value) return;
    _starting.value = true;
    final error = await BreezeEnsemble.instance.startHosting();
    if (!mounted) return;
    _starting.value = false;
    final strings = EnsembleStrings.of(context);
    if (error != null) {
      showToast(
        context,
        error == EnsembleStartError.noWifi
            ? strings.noWifi
            : strings.startFailed,
      );
      return;
    }
    final session = BreezeEnsemble.instance.hostSession;
    if (session != null) breezeEnsembleWatchRequests(session);
  }

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ValueListenableBuilder<EnsembleRole>(
        valueListenable: BreezeEnsemble.instance.role,
        builder: (context, role, _) => CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(
                title: strings.title,
                showBack: true,
                trailing: Builder(
                  builder: (anchor) => OngakuCircleButton(
                    icon: Icons.tune_rounded,
                    tooltip: strings.options,
                    onTap: () => unawaited(showBreezeEnsembleOptions(anchor)),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
              sliver: SliverList.list(
                children: [
                  ...switch (role) {
                    EnsembleRole.none => [
                      const _LastEnding(),
                      _StartCard(starting: _starting, onStart: _host),
                      _NearbyGroup(
                        nearby: _nearby,
                        scanning: _scanning,
                        onRefresh: _scan,
                      ),
                    ],
                    EnsembleRole.host => [
                      _HostPanel(session: BreezeEnsemble.instance.hostSession!),
                    ],
                    EnsembleRole.guest => [
                      _GuestPanel(
                        session: BreezeEnsemble.instance.guestSession!,
                      ),
                    ],
                  },
                  _CollabGroup(role: role),
                  _Note(strings.notRecorded),
                  const SizedBox(height: 24),
                ],
              ),
            ),
            const SliverMiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- pieces

Color _tint(BuildContext context) => Theme.of(context).colorScheme.primary;

TextStyle _dim(BuildContext context, {double size = 14}) => TextStyle(
  fontSize: size,
  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
);

class _Note extends StatelessWidget {
  const _Note(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Text(text, style: _dim(context, size: 13)),
  );
}

/// A rounded pane of the page, in the settings rows' colour.
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(18), child: child),
    ),
  );
}

/// How the last session ended (host gone, Wi-Fi lost…), until the next.
class _LastEnding extends StatelessWidget {
  const _LastEnding();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GuestEnding?>(
    valueListenable: BreezeEnsemble.instance.lastEnding,
    builder: (context, why, _) => why == null || why == GuestEnding.left
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    EnsembleStrings.of(context).ending(why),
                    key: const ValueKey('ensemble-ending'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
  );
}

class _StartCard extends StatelessWidget {
  const _StartCard({required this.starting, required this.onStart});

  final ValueListenable<bool> starting;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.groups_rounded, size: 40, color: colorScheme.primary),
          const SizedBox(height: 10),
          Text(
            strings.listenTogether,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(strings.intro, style: _dim(context, size: 15)),
          const SizedBox(height: 16),
          ValueListenableBuilder<bool>(
            valueListenable: starting,
            builder: (context, busy, _) => SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('ensemble-host'),
                onPressed: busy ? null : onStart,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.qr_code_2_rounded),
                label: Text(strings.host),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NearbyGroup extends StatelessWidget {
  const _NearbyGroup({
    required this.nearby,
    required this.scanning,
    required this.onRefresh,
  });

  final ValueListenable<List<NearbySession>> nearby;
  final ValueListenable<bool> scanning;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([nearby, scanning]),
      builder: (context, _) {
        final sessions = nearby.value;
        return OngakuSettingsGroup(
          title: strings.nearby,
          tint: _tint(context),
          children: [
            for (final session in sessions)
              OngakuSettingsRow(
                title: session.name,
                icon: Icons.speaker_group_rounded,
                description: strings.guestCount(session.guests),
                onTap: () => unawaited(_join(context, session)),
                trailing: Text(
                  strings.join,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            OngakuSettingsRow(
              title: scanning.value
                  ? strings.searching
                  : sessions.isEmpty
                  ? strings.noneNearby
                  : strings.refresh,
              icon: Icons.wifi_find_rounded,
              onTap: scanning.value ? null : onRefresh,
              trailing: scanning.value
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        );
      },
    );
  }

  Future<void> _join(BuildContext context, NearbySession session) {
    breezeEnsembleWatchEndings();
    return BreezeEnsemble.instance.join(session.target);
  }
}

// --------------------------------------------------------------- host

class _HostPanel extends StatelessWidget {
  const _HostPanel({required this.session});

  final EnsembleHostSession session;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _QrCard(session: session),
        ValueListenableBuilder<List<EnsembleGuestInfo>>(
          valueListenable: session.host.pending,
          builder: (context, pending, _) => pending.isEmpty
              ? const SizedBox.shrink()
              : OngakuSettingsGroup(
                  title: strings.requests,
                  tint: _tint(context),
                  children: [
                    for (final guest in pending)
                      OngakuSettingsRow(
                        title: guest.name,
                        icon: Icons.person_add_alt_1_rounded,
                        description: strings.askBody,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: strings.refuse,
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () =>
                                  session.host.answer(guest.id, accept: false),
                            ),
                            IconButton(
                              tooltip: strings.accept,
                              icon: const Icon(Icons.check_rounded),
                              onPressed: () =>
                                  session.host.answer(guest.id, accept: true),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        ValueListenableBuilder<List<EnsembleGuestInfo>>(
          valueListenable: session.host.guests,
          builder: (context, guests, _) => OngakuSettingsGroup(
            title: strings.guests,
            tint: _tint(context),
            children: [
              if (guests.isEmpty)
                OngakuSettingsRow(
                  title: strings.noGuests,
                  icon: Icons.hourglass_empty_rounded,
                ),
              for (final guest in guests)
                OngakuSettingsRow(
                  title: guest.name,
                  icon: Icons.smartphone_rounded,
                  trailing: TextButton(
                    onPressed: () => unawaited(session.host.remove(guest.id)),
                    child: Text(strings.remove),
                  ),
                ),
            ],
          ),
        ),
        _PartyGroup(session: session),
        // Breeze 3.1: the page friends open is plain HTTP on the Wi-Fi.
        _Note(strings.trustedWifi, key: const ValueKey('ensemble-trusted')),
        Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: OutlinedButton.icon(
            key: const ValueKey('ensemble-end'),
            onPressed: () => unawaited(BreezeEnsemble.instance.stopHosting()),
            icon: const Icon(Icons.stop_circle_outlined),
            label: Text(strings.end),
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ),
      ],
    );
  }
}

class _QrCard extends StatelessWidget {
  const _QrCard({required this.session});

  final EnsembleHostSession session;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    return _Card(
      child: ValueListenableBuilder<Uri?>(
        valueListenable: session.link,
        builder: (context, link, _) {
          final text = link?.toString() ?? '';
          return LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.maxWidth.clamp(120.0, 260.0);
              return Column(
                children: [
                  Text(
                    strings.hosting,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (text.isNotEmpty) EnsembleQrCode(data: text, size: size),
                  const SizedBox(height: 12),
                  Text(
                    strings.scan,
                    textAlign: TextAlign.center,
                    style: _dim(context, size: 15),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    // Without the key (after `#`): shorter to read, and a
                    // screenshot of the address alone lets nobody in.
                    link?.removeFragment().toString() ?? '',
                    textAlign: TextAlign.center,
                    style: _dim(context, size: 12),
                  ),
                  const SizedBox(height: 12),
                  OndeaChipGrid(
                    maxColumns: 2,
                    minChipWidth: 120,
                    children: [
                      OndeaActionChip(
                        icon: Icons.copy_rounded,
                        label: strings.copyLink,
                        onTap: () {
                          unawaited(
                            Clipboard.setData(ClipboardData(text: text)),
                          );
                          showToast(context, strings.copied);
                        },
                      ),
                      OndeaActionChip(
                        icon: Icons.autorenew_rounded,
                        label: strings.newCode,
                        onTap: () {
                          session.renewCode();
                          showToast(context, strings.newCodeInfo);
                        },
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _PartyGroup extends StatelessWidget {
  const _PartyGroup({required this.session});

  final EnsembleHostSession session;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([session.partyOn, session.party]),
      builder: (context, _) {
        final on = session.partyOn.value;
        final items = session.party.items
            .where((i) => i.state != PartyItemState.played)
            .toList();
        return OngakuSettingsGroup(
          title: strings.party,
          tint: _tint(context),
          children: [
            OngakuSettingsRow(
              title: strings.party,
              icon: Icons.celebration_rounded,
              description: strings.partyInfo,
              onTap: () => session.setParty(!on),
              trailing: Switch(
                key: const ValueKey('ensemble-party'),
                value: on,
                onChanged: session.setParty,
              ),
            ),
            if (on) ...[
              OngakuSettingsRow(
                title: strings.pauseAdds,
                icon: Icons.pause_circle_outline_rounded,
                onTap: () => session.party.setPaused(!session.party.addsPaused),
                trailing: Switch(
                  value: session.party.addsPaused,
                  onChanged: session.party.setPaused,
                ),
              ),
              if (items.isEmpty)
                OngakuSettingsRow(
                  title: strings.partyEmpty,
                  icon: Icons.queue_music_rounded,
                ),
              for (final item in items)
                OngakuSettingsRow(
                  title: item.song.title,
                  icon: item.state == PartyItemState.playing
                      ? Icons.graphic_eq_rounded
                      : Icons.music_note_rounded,
                  description: item.state == PartyItemState.playing
                      ? strings.playing
                      : item.by.isEmpty
                      ? item.song.artist
                      : strings.addedBy(item.by),
                  trailing: item.state == PartyItemState.waiting
                      ? IconButton(
                          tooltip: strings.remove,
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                          onPressed: () => session.party.remove(item.id),
                        )
                      : null,
                ),
            ],
          ],
        );
      },
    );
  }
}

/// Asks the host about each phone that wants to join, wherever the host
/// is in the app (the request also waits on the Ensemble page).
void breezeEnsembleWatchRequests(EnsembleHostSession session) {
  final asked = <int>{};
  void listener() {
    if (BreezeEnsemble.instance.hostSession != session) {
      session.host.pending.removeListener(listener);
      return;
    }
    for (final guest in session.host.pending.value) {
      if (!asked.add(guest.id)) continue;
      unawaited(_ask(session, guest));
    }
  }

  session.host.pending.addListener(listener);

  // Breeze 3.1: a phone with Breeze 3.0 tried to join and was refused.
  void notice() {
    if (BreezeEnsemble.instance.hostSession != session) {
      session.otherVersion.removeListener(notice);
      return;
    }
    try {
      final context = NavigationManager().context;
      if (!context.mounted) return;
      showToast(
        context,
        EnsembleStrings.of(context).ending(GuestEnding.version),
      );
    } catch (_) {}
  }

  session.otherVersion.addListener(notice);
}

Future<void> _ask(EnsembleHostSession session, EnsembleGuestInfo guest) async {
  BuildContext context;
  try {
    context = NavigationManager().context;
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  final strings = EnsembleStrings.of(context);
  final accept = await showOndeaDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: Icon(
        Icons.groups_rounded,
        color: Theme.of(dialog).colorScheme.primary,
      ),
      title: Text(strings.askTitle(guest.name), textAlign: TextAlign.center),
      content: Text(strings.askBody, textAlign: TextAlign.center),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(strings.refuse),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(strings.accept),
        ),
      ],
    ),
  );
  if (accept != null) session.host.answer(guest.id, accept: accept);
}

// -------------------------------------------------------------- guest

class _GuestPanel extends StatelessWidget {
  const _GuestPanel({required this.session});

  final EnsembleGuestSession session;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: ValueListenableBuilder<GuestState>(
            valueListenable: session.state,
            builder: (context, state, _) {
              final host =
                  session.client.hostName ?? session.client.target.name ?? '';
              final live = state.phase == GuestPhase.live;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        live
                            ? Icons.sync_rounded
                            : state.phase == GuestPhase.ended
                            ? Icons.link_off_rounded
                            : Icons.wifi_tethering_rounded,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          host.isEmpty
                              ? strings.listenTogether
                              : strings.withHost(host),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _phase(strings, state),
                    key: const ValueKey('ensemble-phase'),
                    style: _dim(context, size: 15),
                  ),
                  if (live) _GapLine(session: session),
                  const SizedBox(height: 12),
                  _NowPlaying(session: session),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: OutlinedButton.icon(
            key: const ValueKey('ensemble-leave'),
            onPressed: () => unawaited(BreezeEnsemble.instance.leave()),
            icon: const Icon(Icons.logout_rounded),
            label: Text(strings.leave),
            style: OutlinedButton.styleFrom(
              foregroundColor: colorScheme.error,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ),
      ],
    );
  }

  static String _phase(EnsembleStrings strings, GuestState state) =>
      switch (state.phase) {
        GuestPhase.idle || GuestPhase.connecting => strings.connecting,
        GuestPhase.waiting => strings.waiting,
        GuestPhase.syncing => strings.syncing,
        GuestPhase.live => strings.live,
        GuestPhase.reconnecting => strings.reconnecting,
        GuestPhase.ended => strings.ending(state.ending ?? GuestEnding.left),
      };
}

class _GapLine extends StatelessWidget {
  const _GapLine({required this.session});

  final EnsembleGuestSession session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double?>(
    valueListenable: session.sync.lastDriftMs,
    builder: (context, gap, _) => gap == null
        ? const SizedBox.shrink()
        : Text(
            EnsembleStrings.of(context).gap(gap.abs().round()),
            style: _dim(
              context,
              size: 12,
            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
  );
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.session});

  final EnsembleGuestSession session;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        session.client.hostState,
        session.sync.unplayable,
        session.sync.heldLocally,
      ]),
      builder: (context, _) {
        final song = session.client.hostState.value?.song;
        final unplayable = session.sync.unplayable.value != null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              song == null ? strings.nothingPlays : song.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            if (song != null && song.artist.isNotEmpty)
              Text(song.artist, style: _dim(context, size: 15)),
            if (unplayable) ...[
              const SizedBox(height: 10),
              Text(
                strings.unplayable,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(strings.unplayableInfo, style: _dim(context)),
            ],
            if (session.sync.heldLocally.value) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Text(strings.heldHere, style: _dim(context))),
                  FilledButton.tonal(
                    onPressed: session.sync.resume,
                    child: Text(strings.resume),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------- collab

class _CollabGroup extends StatelessWidget {
  const _CollabGroup({required this.role});

  final EnsembleRole role;

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    final guest = BreezeEnsemble.instance.guestSession;
    if (role == EnsembleRole.guest && guest != null) {
      return ValueListenableBuilder<List<CollabSummary>>(
        valueListenable: guest.client.collab,
        builder: (context, lists, _) => lists.isEmpty
            ? const SizedBox.shrink()
            : OngakuSettingsGroup(
                title: strings.collab,
                tint: _tint(context),
                children: [
                  for (final list in lists)
                    OngakuSettingsRow(
                      title: list.title,
                      icon: Icons.playlist_add_rounded,
                      description: strings.songCount(list.count),
                      trailing: TextButton(
                        onPressed: () => _addCurrent(context, guest, list),
                        child: Text(strings.collabAddCurrent),
                      ),
                    ),
                ],
              ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([CollabStore.ids, userCustomPlaylists]),
      builder: (context, _) {
        final shared = CollabStore.playlists();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OngakuSettingsGroup(
              title: strings.collab,
              tint: _tint(context),
              children: [
                for (final playlist in shared)
                  Builder(
                    builder: (anchor) => OngakuSettingsRow(
                      title: playlist['title']?.toString() ?? '',
                      icon: Icons.queue_music_rounded,
                      description: strings.songCount(
                        (playlist['list'] as List?)?.length ?? 0,
                      ),
                      onTap: () => unawaited(_menu(anchor, playlist)),
                      trailing: const Icon(Icons.more_horiz_rounded),
                    ),
                  ),
                Builder(
                  builder: (anchor) => OngakuSettingsRow(
                    title: strings.collabMake,
                    icon: Icons.add_rounded,
                    onTap: () => unawaited(_pick(anchor)),
                  ),
                ),
              ],
            ),
            _Note('${strings.collabLive} ${strings.collabOffline}'),
          ],
        );
      },
    );
  }

  void _addCurrent(
    BuildContext context,
    EnsembleGuestSession guest,
    CollabSummary list,
  ) {
    final strings = EnsembleStrings.of(context);
    final song = guest.client.hostState.value?.song;
    if (song == null || !song.playable) {
      showToast(context, strings.unplayable);
      return;
    }
    if (guest.client.addToCollab(list.id, song)) {
      showToast(context, strings.collabAdded(list.title));
    }
  }

  Future<void> _pick(BuildContext anchor) {
    final strings = EnsembleStrings.of(anchor);
    final own = CollabStore.ownPlaylists()
        .where((p) => !CollabStore.isCollab(p['ytid']))
        .toList();
    return showOndeaGlassSheet<void>(
      anchor,
      anchor: anchor,
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OndeaSheetTitle(strings.collabPick),
          if (own.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(strings.collabNoPlaylists),
            )
          else
            OndeaMenuList(
              children: [
                for (final playlist in own)
                  OndeaMenuRow(
                    icon: Icons.queue_music_rounded,
                    label: playlist['title']?.toString() ?? '',
                    subtitle: strings.songCount(
                      (playlist['list'] as List?)?.length ?? 0,
                    ),
                    onTap: () {
                      Navigator.of(sheet).pop();
                      CollabStore.setCollab(playlist['ytid'] as String, true);
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _menu(BuildContext anchor, Map playlist) {
    final strings = EnsembleStrings.of(anchor);
    return showOndeaGlassPopover<void>(
      anchor,
      builder: (menu) => OndeaMenuList(
        children: [
          OndeaMenuRow(
            icon: Icons.ios_share_rounded,
            label: strings.collabSend,
            onTap: () {
              Navigator.of(menu).pop();
              unawaited(
                SharePlus.instance.share(
                  ShareParams(text: CollabStore.shareLink(playlist)),
                ),
              );
            },
          ),
          OndeaMenuRow(
            icon: Icons.link_off_rounded,
            label: strings.collabStop,
            destructive: true,
            onTap: () {
              Navigator.of(menu).pop();
              CollabStore.setCollab(playlist['ytid'] as String, false);
            },
          ),
        ],
      ),
    );
  }
}
