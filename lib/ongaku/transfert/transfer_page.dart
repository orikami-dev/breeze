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
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_progress.dart';
import 'package:musify/ongaku/transfert/transfer_queue.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// "Transférer ta musique": the music apps found on the phone, each with a
/// button that opens it and how to share a playlist back; the imports in
/// progress; a playlist link copied to the clipboard; a field for the
/// links of the other services.
///
/// Android lets no app read another app's data: the transfer goes through
/// Android's share sheet, with the listener choosing each playlist.
class OndeaTransferPage extends StatefulWidget {
  const OndeaTransferPage({super.key, this.transfer});

  /// The transfer to show (tests); [OndeaTransfer.instance] by default.
  final OndeaTransfer? transfer;

  @override
  State<OndeaTransferPage> createState() => _OndeaTransferPageState();
}

class _OndeaTransferPageState extends State<OndeaTransferPage> {
  late final OndeaTransfer _transfer =
      widget.transfer ?? OndeaTransfer.instance;
  final _link = TextEditingController();
  final _linkFocus = FocusNode();
  late final AppLifecycleListener _lifecycle;
  PlaylistLink? _clipboard;
  String? _linkError;
  MusicService? _hintFor;
  Timer? _resumeCheck;

  @override
  void initState() {
    super.initState();
    _transfer.start();
    // After the frame: the card above the app listens to this value.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _transfer.assistantOpen.value++,
    );
    // Coming back from the music app: a copied link is offered, and an
    // app installed meanwhile appears.
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    unawaited(_transfer.refreshApps());
    unawaited(_checkClipboard());
  }

  @override
  void dispose() {
    _resumeCheck?.cancel();
    _lifecycle.dispose();
    _link.dispose();
    _linkFocus.dispose();
    final open = _transfer.assistantOpen;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => open.value = math.max(0, open.value - 1),
    );
    super.dispose();
  }

  void _onResume() {
    unawaited(_transfer.refreshApps());
    // Android 10+ gives the clipboard to the app in front only once its
    // window has the focus: a short wait.
    _resumeCheck?.cancel();
    _resumeCheck = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_checkClipboard()),
    );
  }

  Future<void> _checkClipboard() async {
    final link = await _transfer.clipboardOffer();
    if (link != null && mounted) setState(() => _clipboard = link);
  }

  void _importClipboard() {
    final link = _clipboard;
    if (link == null) return;
    _transfer.submit(link, origin: TransferOrigin.clipboard);
    setState(() => _clipboard = null);
  }

  void _importLink() {
    final link = recognizePlaylistLink(_link.text);
    if (link == null) {
      setState(
        () => _linkError = TransfertStrings.of(context).linkNotRecognized,
      );
      return;
    }
    FocusScope.of(context).unfocus();
    _transfer.submit(link);
    _link.clear();
    setState(() => _linkError = null);
  }

  Future<void> _open(MusicApp app) async {
    final opened = await _transfer.openApp(app);
    if (!opened && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(TransfertStrings.of(context).openFailed(app.name)),
        ),
      );
    }
  }

  void _pickService(MusicService service) {
    setState(() => _hintFor = service);
    _linkFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final margin = ongakuPageMargin(context);
    // A readable column on tablets and open foldables.
    final side = math.max(margin, (width - 760) / 2);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: s.title, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 14, side, 0),
            sliver: SliverList.list(
              children: [
                _Intro(strings: s),
                AnimatedSize(
                  duration: OngakuMotion.medium,
                  curve: OngakuMotion.curve,
                  child: _clipboard == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: _ClipboardCard(
                            link: _clipboard!,
                            onImport: _importClipboard,
                            onDismiss: () => setState(() => _clipboard = null),
                          ),
                        ),
                ),
                ListenableBuilder(
                  listenable: _transfer.queue,
                  builder: (context, _) => _Imports(queue: _transfer.queue),
                ),
                _SectionTitle(s.onThisPhone),
                ValueListenableBuilder<List<MusicApp>?>(
                  valueListenable: _transfer.installedApps,
                  builder: (context, apps, _) => _AppList(
                    apps: apps,
                    onOpen: (app) => unawaited(_open(app)),
                  ),
                ),
                _SectionTitle(s.otherServices),
                ValueListenableBuilder<List<MusicApp>?>(
                  valueListenable: _transfer.installedApps,
                  builder: (context, apps, _) => _OtherServices(
                    installed: {...?apps?.map((a) => a.service)},
                    selected: _hintFor,
                    onPick: _pickService,
                  ),
                ),
                const SizedBox(height: 12),
                _LinkField(
                  controller: _link,
                  focusNode: _linkFocus,
                  error: _linkError,
                  hint: _hintFor == null ? null : _exampleLink(_hintFor!),
                  onSubmit: _importLink,
                  onChanged: () {
                    if (_linkError != null) setState(() => _linkError = null);
                  },
                ),
                // Exports of the Music app (text) or of other tools (CSV):
                // the import page reads files.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.upload_file_rounded, size: 20),
                      label: Text(s.fromFile),
                      onPressed: () => unawaited(
                        GoRouter.of(context)
                            .push('/settings/import-apple-music-playlist'),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                const MiniPlayerBottomSpace(),
              ],
            ),
          ),
          const OndeaBottomInset(),
        ],
      ),
    );
  }
}

/// What a link of [service] looks like, as the field's hint.
String _exampleLink(MusicService service) => switch (service) {
  MusicService.spotify => 'https://open.spotify.com/playlist/…',
  MusicService.deezer => 'https://www.deezer.com/playlist/…',
  MusicService.appleMusic => 'https://music.apple.com/…/playlist/…',
  MusicService.youtubeMusic => 'https://music.youtube.com/playlist?list=…',
  MusicService.youtube => 'https://youtube.com/playlist?list=…',
  MusicService.soundCloud => 'https://soundcloud.com/…/sets/…',
  MusicService.tidal => 'https://tidal.com/browse/playlist/…',
  MusicService.amazonMusic => 'https://music.amazon.com/playlists/…',
  MusicService.qobuz => 'https://open.qobuz.com/playlist/…',
};

class _Intro extends StatelessWidget {
  const _Intro({required this.strings});

  final TransfertStrings strings;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.intro,
          style: TextStyle(
            fontSize: 16,
            height: 1.35,
            color: colorScheme.onSurface.withValues(alpha: 0.85),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                Icons.lock_outline_rounded,
                size: 16,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.privacy,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 28, 4, 10),
      child: Semantics(
        header: true,
        child: Text(
          title.toUpperCase(),
          style: TextStyle(
            color: colorScheme.onSurface.withValues(alpha: 0.5),
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }
}

/// A rounded block in the settings style.
class _Block extends StatelessWidget {
  const _Block({required this.child, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class _ClipboardCard extends StatelessWidget {
  const _ClipboardCard({
    required this.link,
    required this.onImport,
    required this.onDismiss,
  });

  final PlaylistLink link;
  final VoidCallback onImport;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return _Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ServiceLogo(link.service, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.clipboardTitle,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.clipboardBody(link.service.label),
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(onPressed: onDismiss, child: Text(s.noThanks)),
              FilledButton(onPressed: onImport, child: Text(s.importAction)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Imports extends StatelessWidget {
  const _Imports({required this.queue});

  final TransferQueue queue;

  @override
  Widget build(BuildContext context) {
    final jobs = queue.jobs;
    if (jobs.isEmpty) return const SizedBox.shrink();
    final s = TransfertStrings.of(context);
    final hasFinished = jobs.any(
      (j) => !j.active && j.stage != TransferStage.known,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _SectionTitle(s.imports)),
            if (hasFinished)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: TextButton(
                  onPressed: queue.clearFinished,
                  child: Text(s.clearFinished),
                ),
              ),
          ],
        ),
        _Block(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < jobs.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 0.5,
                    thickness: 0.5,
                    indent: 52,
                    color: Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: 0.1),
                  ),
                TransferJobTile(
                  key: ValueKey(jobs[i].id),
                  job: jobs[i],
                  queue: queue,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AppList extends StatelessWidget {
  const _AppList({required this.apps, required this.onOpen});

  final List<MusicApp>? apps;
  final ValueChanged<MusicApp> onOpen;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final apps = this.apps;
    if (apps == null || apps.isEmpty) {
      return _Block(
        child: Row(
          children: [
            if (apps == null)
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                Icons.music_off_rounded,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                apps == null ? s.looking : s.noApps,
                style: TextStyle(
                  color: colorScheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 12.0;
        final columns = (constraints.maxWidth / 340).floor().clamp(1, 3);
        final cardWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final app in apps)
                  SizedBox(
                    width: cardWidth,
                    child: _AppCard(app: app, onOpen: () => onOpen(app)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                s.howToMore,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AppCard extends StatelessWidget {
  const _AppCard({required this.app, required this.onOpen});

  final MusicApp app;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return _Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ServiceLogo(app.service, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.name,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.howTo,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.25,
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: Text(s.transferFrom(app.name), textAlign: TextAlign.center),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The services that are not on the phone: their links are pasted below.
class _OtherServices extends StatelessWidget {
  const _OtherServices({
    required this.installed,
    required this.selected,
    required this.onPick,
  });

  final Set<MusicService> installed;
  final MusicService? selected;
  final ValueChanged<MusicService> onPick;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final others = [
      for (final service in MusicService.values)
        // YouTube's links are pasted like YouTube Music's.
        if (!installed.contains(service) && service != MusicService.youtube)
          service,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            s.otherServicesHelp,
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final service in others)
              Semantics(
                button: true,
                selected: selected == service,
                child: Material(
                  color: selected == service
                      ? colorScheme.primary.withValues(alpha: 0.14)
                      : colorScheme.surfaceContainerLow,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onPick(service),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ServiceLogo(service, size: 26),
                          const SizedBox(width: 8),
                          Text(
                            service.label,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LinkField extends StatelessWidget {
  const _LinkField({
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.hint,
    required this.onSubmit,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String? error;
  final String? hint;
  final VoidCallback onSubmit;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: TextInputType.url,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.go,
      maxLength: 2048,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      onSubmitted: (_) => onSubmit(),
      onChanged: (_) => onChanged(),
      decoration: InputDecoration(
        labelText: s.linkField,
        hintText: hint ?? 'https://…',
        errorText: error,
        errorMaxLines: 3,
        counterText: '',
        prefixIcon: const Icon(Icons.link_rounded),
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
    final button = FilledButton(
      onPressed: onSubmit,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      child: Text(s.importLink),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 360
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [field, const SizedBox(height: 10), button],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: field),
                const SizedBox(width: 10),
                button,
              ],
            ),
    );
  }
}
