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
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_progress.dart';
import 'package:musify/ongaku/transfert/transfer_queue.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// « Importer une playlist », the one import page since Breeze 3.2: a link
/// just copied starts by itself, « Coller » does the rest; below, the music
/// apps of the phone (to share or copy a playlist from) and the text or CSV
/// files, which had a page of their own.
///
/// Android lets no app read another app's data: the import goes through
/// links and Android's share sheet, with the listener choosing each
/// playlist.
class OndeaTransferPage extends StatefulWidget {
  const OndeaTransferPage({
    super.key,
    this.transfer,
    this.importCopied = true,
    this.pickFile = pickPlaylistFile,
  });

  /// The transfer to show (tests); [OndeaTransfer.instance] by default.
  final OndeaTransfer? transfer;

  /// Whether a playlist link just copied starts as the page opens; not when
  /// the page is opened to look at the imports (« Tout voir »).
  final bool importCopied;

  /// Picks and reads a file; null when nothing was picked.
  final Future<ImportedPlaylist?> Function() pickFile;

  @override
  State<OndeaTransferPage> createState() => _OndeaTransferPageState();
}

/// A text export of Music or iTunes, or a CSV, picked on the phone. Throws
/// [PlaylistImportException] when it holds no songs.
Future<ImportedPlaylist?> pickPlaylistFile() async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['txt', 'csv', 'tsv'],
  );
  final path = picked.firstOrNull?.path;
  if (path == null) return null;
  final file = File(path);
  // Breeze 3.0.3: measured before it is read.
  if (await file.length() > playlistFileMaxBytes) {
    throw const PlaylistImportException(ImportError.badFile);
  }
  return parsePlaylistFile(
    await file.readAsBytes(),
    fileName: picked.first.name,
  );
}

class _OndeaTransferPageState extends State<OndeaTransferPage> {
  late final OndeaTransfer _transfer =
      widget.transfer ?? OndeaTransfer.instance;
  final _link = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  String? _linkError;
  int _typed = 0;
  bool _picking = false;
  Timer? _resumeCheck;

  /// A field that grows by this much at once was pasted into, not typed in.
  static const _pastedLength = 12;

  @override
  void initState() {
    super.initState();
    _transfer.start();
    // After the frame: the card above the app listens to these values.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _transfer.assistantOpen.value++;
      if (widget.importCopied) unawaited(_transfer.importCopied());
    });
    // Coming back from the music app: a copied link starts, and an app
    // installed meanwhile appears.
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    unawaited(_transfer.refreshApps());
  }

  @override
  void dispose() {
    _resumeCheck?.cancel();
    _lifecycle.dispose();
    _link.dispose();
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
      () => unawaited(_transfer.importCopied()),
    );
  }

  /// Imports every playlist link of [text]; false when it has none.
  bool _importText(String? text) {
    final links = recognizePlaylistLinks(text);
    if (links.isEmpty) return false;
    FocusScope.of(context).unfocus();
    links.forEach(_transfer.submit);
    _link.clear();
    _typed = 0;
    setState(() => _linkError = null);
    return true;
  }

  void _onChanged(String text) {
    final pasted = text.length - _typed >= _pastedLength;
    _typed = text.length;
    if (pasted && _importText(text)) return;
    if (_linkError != null) setState(() => _linkError = null);
  }

  void _importField() {
    if (_importText(_link.text)) return;
    setState(() => _linkError = TransfertStrings.of(context).linkNotRecognized);
  }

  Future<void> _paste() async {
    final text = await _transfer.copiedText();
    if (!mounted || _importText(text)) return;
    setState(() => _linkError = TransfertStrings.of(context).nothingCopied);
  }

  Future<void> _pickFile() async {
    if (_picking) return;
    _picking = true;
    try {
      final playlist = await widget.pickFile();
      if (playlist != null) _transfer.submitFile(playlist);
    } on Object catch (e, stackTrace) {
      logger.log('Breeze import: file', error: e, stackTrace: stackTrace);
      if (mounted) {
        showToast(
          context,
          TransfertStrings.of(context).errFile,
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      _picking = false;
    }
  }

  Future<void> _open(MusicApp app) async {
    final opened = await _transfer.openApp(app);
    if (!opened && mounted) {
      showToast(
        context,
        TransfertStrings.of(context).openFailed(app.name),
        icon: Icons.error_outline_rounded,
      );
    }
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
                _LinkField(
                  controller: _link,
                  error: _linkError,
                  onPaste: () => unawaited(_paste()),
                  onSubmit: _importField,
                  onChanged: _onChanged,
                ),
                _Note(s.services),
                ListenableBuilder(
                  listenable: _transfer.queue,
                  builder: (context, _) => _Imports(queue: _transfer.queue),
                ),
                _SectionTitle(s.onThisPhone),
                ValueListenableBuilder<List<MusicApp>?>(
                  valueListenable: _transfer.installedApps,
                  builder: (context, apps, _) => _Sources(
                    apps: apps ?? const [],
                    onOpen: (app) => unawaited(_open(app)),
                    onFile: () => unawaited(_pickFile()),
                  ),
                ),
                const SizedBox(height: 32),
                const MiniPlayerBottomSpace(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A small grey line under a block.
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          height: 1.3,
          color: Theme.of(context).colorScheme.onSurface
              .withValues(alpha: 0.55),
        ),
      ),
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

/// The music apps of the phone, opened to share or copy a playlist, then the
/// files: one row each.
class _Sources extends StatelessWidget {
  const _Sources({
    required this.apps,
    required this.onOpen,
    required this.onFile,
  });

  final List<MusicApp> apps;
  final ValueChanged<MusicApp> onOpen;
  final VoidCallback onFile;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final rows = [
      for (final app in apps)
        _SourceRow(
          service: app.service,
          title: app.name,
          trailing: Icons.open_in_new_rounded,
          onTap: () => onOpen(app),
        ),
      _SourceRow(
        service: MusicService.file,
        title: s.fromFile,
        trailing: Icons.chevron_right_rounded,
        onTap: onFile,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: OngakuMotion.medium,
          curve: OngakuMotion.curve,
          alignment: Alignment.topCenter,
          child: Material(
            color: colorScheme.surfaceContainerLow,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 62,
                      color: colorScheme.onSurface.withValues(alpha: 0.1),
                    ),
                  rows[i],
                ],
              ],
            ),
          ),
        ),
        if (apps.isNotEmpty) _Note(s.howTo),
        _Note(s.privacy),
      ],
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.service,
    required this.title,
    required this.trailing,
    required this.onTap,
  });

  final MusicService service;
  final String title;
  final IconData trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            ServiceLogo(service, size: 34),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              trailing,
              size: 20,
              color: colorScheme.onSurface.withValues(alpha: 0.4),
            ),
          ],
        ),
      ),
    );
  }
}

/// The link field and its one button: « Coller » while it is empty,
/// « Importer » once something is typed. Pasting into it starts at once.
class _LinkField extends StatelessWidget {
  const _LinkField({
    required this.controller,
    required this.error,
    required this.onPaste,
    required this.onSubmit,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String? error;
  final VoidCallback onPaste;
  final VoidCallback onSubmit;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final field = TextField(
      controller: controller,
      keyboardType: TextInputType.url,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.go,
      // Several lines: one line would glue the links of a list together.
      minLines: 1,
      maxLines: 3,
      maxLength: 8192,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      onSubmitted: (_) => onSubmit(),
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: s.linkField,
        hintText: 'https://…',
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
    final button = ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final empty = value.text.trim().isEmpty;
        return FilledButton.icon(
          onPressed: empty ? onPaste : onSubmit,
          icon: Icon(
            empty ? Icons.content_paste_rounded : Icons.arrow_downward_rounded,
            size: 18,
          ),
          label: Text(empty ? s.paste : s.importAction),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        );
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth < MediaQuery.textScalerOf(context).scale(320)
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
