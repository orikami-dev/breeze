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
import 'dart:io';
import 'dart:typed_data';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/tags_strings.dart';
import 'package:musify/ongaku/tags/tag_batch.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';
import 'package:musify/ongaku/tags/tag_filename_page.dart';
import 'package:musify/ongaku/tags/tag_patch.dart';
import 'package:musify/ongaku/tags/tag_services.dart';
import 'package:musify/ongaku/tags/tag_writer.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.5: opens « Modifier les infos » for [songs] (phone files).
Future<void> openTagEditor(
  BuildContext context,
  List<Map> songs, {
  TagEditorServices services = const TagEditorServices(),
}) {
  final files = [
    for (final song in songs)
      if ((song['audioPath']?.toString() ?? '').startsWith('/')) song,
  ];
  if (files.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => TagEditorPage(songs: files, services: services),
    ),
  );
}

/// Whether [song] can open the editor (a file of the phone).
bool tagEditorAccepts(Map song) =>
    song['isLocal'] == true &&
    (song['audioPath']?.toString() ?? '').startsWith('/');

/// « Modifier les infos » of one song or of a selection.
class TagEditorPage extends StatefulWidget {
  const TagEditorPage({
    super.key,
    required this.songs,
    this.services = const TagEditorServices(),
  });

  final List<Map> songs;
  final TagEditorServices services;

  @override
  State<TagEditorPage> createState() => _TagEditorPageState();
}

class _TagEditorPageState extends State<TagEditorPage> {
  late final List<String> _paths = [
    for (final song in widget.songs) song['audioPath'].toString(),
  ];
  bool get _batch => _paths.length > 1;

  List<TagField> get _fields => _batch ? tagBatchFields : TagField.values;

  final _controllers = <TagField, TextEditingController>{};
  final _initial = <TagField, String?>{};
  final _touched = <TagField>{};
  Map<String, TagSkipReason> _skipped = const {};
  bool _loading = true;
  bool _saving = false;
  Uint8List? _cover;
  bool _findingCover = false;
  bool _numbering = false;
  FilenamePattern? _pattern;

  @override
  void initState() {
    super.initState();
    for (final field in _fields) {
      _controllers[field] = TextEditingController();
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    List<TagSnapshot?> snapshots;
    Map<String, TagSkipReason> skipped;
    try {
      snapshots = await widget.services.read(_paths);
      skipped = await widget.services.precheck(_paths);
    } catch (_) {
      snapshots = List.filled(_paths.length, null);
      skipped = const {};
    }
    if (!mounted) return;
    // The values shown are those of the files that will be written.
    var known = [
      for (var i = 0; i < _paths.length; i++)
        if (!skipped.containsKey(_paths[i]))
          snapshots[i] ?? _fromSong(widget.songs[i]),
    ];
    if (known.isEmpty) known = [_fromSong(widget.songs.first)];
    setState(() {
      _skipped = skipped;
      _loading = false;
      for (final field in _fields) {
        final value = _batch
            ? tagSharedValue(known, field)
            : known.first[field] ?? '';
        _initial[field] = value;
        _controllers[field]!.text = value ?? '';
      }
    });
  }

  /// What the library knows when a file's tags do not read.
  static TagSnapshot _fromSong(Map song) => TagSnapshot(
    title: song['title']?.toString(),
    artist: song['artist']?.toString(),
    album: song['album']?.toString(),
  );

  int get _writable => _paths.where((p) => !_skipped.containsKey(p)).length;

  /// The changes of each file.
  List<TagJob> _jobs() {
    final touched = <TagField, String>{
      for (final field in _fields)
        if (_touched.contains(field) &&
            _controllers[field]!.text.trim() != (_initial[field] ?? ''))
          field: _controllers[field]!.text,
    };
    // The files that will be written are numbered, in the list's order.
    final numbers = _numbering ? tagTrackNumbers(_writable) : null;
    final jobs = <TagJob>[];
    var n = 0;
    for (var i = 0; i < _paths.length; i++) {
      final path = _paths[i];
      if (_skipped.containsKey(path)) continue;
      final number = numbers?[n++];
      final fromName = _pattern == null
          ? null
          : tagsFromFilename(path, _pattern!);
      var edit = TagEdit(
        title: touched[TagField.title] ?? fromName?.title,
        artist: touched[TagField.artist] ?? fromName?.artist,
        album: touched[TagField.album],
        albumArtist: touched[TagField.albumArtist],
        year: touched[TagField.year],
        track: number ?? touched[TagField.track] ?? fromName?.track,
        genre: touched[TagField.genre],
        cover: _cover,
      );
      edit = edit.normalized();
      if (edit.isEmpty) continue;
      jobs.add(
        TagJob(path: path, edit: edit, id: widget.songs[i]['ytid']?.toString()),
      );
    }
    return jobs;
  }

  Future<void> _save() async {
    final strings = TagsStrings.of(context);
    final jobs = _jobs();
    if (jobs.isEmpty) {
      showToast(context, strings.nothingChanged);
      return;
    }
    setState(() => _saving = true);
    final progress = ValueNotifier<(int, int)>((0, jobs.length));
    final cancel = TagCancel();
    final showProgress = jobs.length > 3;
    if (showProgress) {
      unawaited(
        showOndeaDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) =>
              _ProgressDialog(progress: progress, cancel: cancel),
        ),
      );
    }
    TagBatchResult? result;
    try {
      result = await widget.services.write(
        jobs,
        cancel: cancel,
        onProgress: (done, total) => progress.value = (done, total),
      );
      if (result.written.isNotEmpty) {
        await widget.services.afterWrite(result.written);
      }
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    if (showProgress) Navigator.of(context, rootNavigator: true).pop();
    setState(() => _saving = false);
    final written = result?.written.length ?? 0;
    final skipped = result?.skipped.length ?? jobs.length;
    showToast(
      context,
      written == 0
          ? strings.nothingSaved
          : skipped == 0
          ? strings.saved
          : strings.savedSome(written, skipped),
    );
    if (written > 0) Navigator.of(context).maybePop();
  }

  Future<void> _pickCover() async {
    final bytes = await widget.services.pickCover();
    if (!mounted) return;
    if (bytes == null) return;
    setState(() => _cover = bytes);
  }

  Future<void> _findCover() async {
    final strings = TagsStrings.of(context);
    final artist =
        _controllers[TagField.albumArtist]?.text.trim().nonEmpty ??
        _controllers[TagField.artist]?.text.trim().nonEmpty ??
        widget.songs.first['artist']?.toString() ??
        '';
    final title =
        _controllers[TagField.title]?.text.trim().nonEmpty ??
        widget.songs.first['title']?.toString() ??
        '';
    setState(() => _findingCover = true);
    final bytes = await widget.services.findCover(artist, title);
    if (!mounted) return;
    setState(() {
      _findingCover = false;
      if (bytes != null) _cover = bytes;
    });
    if (bytes == null) showToast(context, strings.coverNotFound);
  }

  Future<void> _openFilenameTool() async {
    final picked = await Navigator.of(context).push<FilenamePattern?>(
      MaterialPageRoute(
        builder: (_) => TagFilenamePage(
          paths: [
            for (final p in _paths)
              if (!_skipped.containsKey(p)) p,
          ],
          initial: _pattern,
        ),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() => _pattern = picked);
  }

  @override
  Widget build(BuildContext context) {
    final strings = TagsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final unsupported = !_loading && _writable == 0;
    final skippedCount = _skipped.length;
    final single = !_batch;
    final song = widget.songs.first;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: strings.editInfo, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 6, margin, 24),
            sliver: SliverList.list(
              children: [
                Text(
                  single
                      ? song['audioPath'].toString().split('/').last
                      : strings.songsCount(_paths.length),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(height: 18),
                if (_loading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        strings.loading,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                else ...[
                  if (unsupported)
                    _Note(
                      icon: FluentIcons.info_24_regular,
                      text: single
                          ? '${strings.cannotEdit} '
                                '${strings.reason(_skipped.values.first)}.'
                          : strings.skippedNote(skippedCount),
                    )
                  else ...[
                    if (skippedCount > 0)
                      _Note(
                        icon: FluentIcons.info_24_regular,
                        text: strings.skippedNote(skippedCount),
                      ),
                    if (widget.services.needsConsent(_paths))
                      _Note(
                        icon: FluentIcons.shield_checkmark_24_regular,
                        text: strings.askNote,
                      ),
                    _CoverBlock(
                      cover: _cover,
                      artworkPath: song['artworkPath']?.toString(),
                      batch: _batch,
                      finding: _findingCover,
                      onPick: _saving ? null : _pickCover,
                      onFind: _saving || _findingCover ? null : _findCover,
                    ),
                    const SizedBox(height: 22),
                    _FieldsGroup(
                      fields: _fields,
                      controllers: _controllers,
                      several: {
                        for (final f in _fields)
                          if (_initial[f] == null) f,
                      },
                      enabled: !_saving,
                      onChanged: (field) => setState(() => _touched.add(field)),
                    ),
                    if (_batch)
                      OngakuSettingsGroup(
                        title: strings.tools,
                        tint: const Color(0xFF5856D6),
                        children: [
                          OngakuSettingsRow(
                            title: strings.numberTracks,
                            icon: FluentIcons.text_number_list_ltr_24_regular,
                            description: strings.numberTracksBody,
                            onTap: _saving
                                ? null
                                : () =>
                                      setState(() => _numbering = !_numbering),
                            trailing: Switch(
                              value: _numbering,
                              onChanged: _saving
                                  ? null
                                  : (v) => setState(() => _numbering = v),
                            ),
                          ),
                          OngakuSettingsRow(
                            title: strings.titleFromName,
                            icon: FluentIcons.rename_24_regular,
                            description: _pattern == null
                                ? strings.titleFromNameBody
                                : '${strings.pattern(_pattern!)} · '
                                      '${strings.titleFromNameApplied(_matchCount())}',
                            onTap: _saving ? null : _openFilenameTool,
                          ),
                        ],
                      ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _loading || unsupported
          ? null
          : SafeArea(
              minimum: EdgeInsets.fromLTRB(margin, 8, margin, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                  child: Text(strings.save),
                ),
              ),
            ),
    );
  }

  int _matchCount() {
    final pattern = _pattern;
    if (pattern == null) return 0;
    return _paths
        .where(
          (p) =>
              !_skipped.containsKey(p) && tagsFromFilename(p, pattern) != null,
        )
        .length;
  }
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.3,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverBlock extends StatelessWidget {
  const _CoverBlock({
    required this.cover,
    required this.artworkPath,
    required this.batch,
    required this.finding,
    required this.onPick,
    required this.onFind,
  });

  final Uint8List? cover;
  final String? artworkPath;
  final bool batch;
  final bool finding;
  final VoidCallback? onPick;
  final VoidCallback? onFind;

  @override
  Widget build(BuildContext context) {
    final strings = TagsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final path = artworkPath ?? '';
    final image = cover != null
        ? ResizeImage(MemoryImage(cover!), width: 312)
        : (!batch && path.startsWith('/') && File(path).existsSync())
        ? ResizeImage(FileImage(File(path)), width: 312)
        : null;
    final art = ClipRSuperellipse(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox.square(
        dimension: 104,
        child: image == null
            ? ColoredBox(
                color: colorScheme.surfaceContainerHigh,
                child: Icon(
                  FluentIcons.music_note_2_24_regular,
                  size: 40,
                  color: colorScheme.onSurfaceVariant,
                ),
              )
            : Image(
                image: image,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: colorScheme.surfaceContainerHigh),
              ),
      ),
    );
    final buttons = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.tonalIcon(
          onPressed: onPick,
          icon: const Icon(FluentIcons.image_24_regular, size: 18),
          label: Text(strings.chooseImage, textAlign: TextAlign.center),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: onFind,
          icon: finding
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(FluentIcons.image_search_24_regular, size: 18),
          label: Text(strings.findCover, textAlign: TextAlign.center),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // The cover screen with large text: the buttons under the cover.
        if (constraints.maxWidth < 330) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [art, const SizedBox(height: 12), buttons],
          );
        }
        return Row(
          children: [
            art,
            const SizedBox(width: 16),
            Expanded(child: buttons),
          ],
        );
      },
    );
  }
}

class _FieldsGroup extends StatelessWidget {
  const _FieldsGroup({
    required this.fields,
    required this.controllers,
    required this.several,
    required this.enabled,
    required this.onChanged,
  });

  final List<TagField> fields;
  final Map<TagField, TextEditingController> controllers;
  final Set<TagField> several;
  final bool enabled;
  final ValueChanged<TagField> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = TagsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(
          color: colorScheme.surfaceContainerLow,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 360 ||
                  MediaQuery.textScalerOf(context).scale(16) > 20;
              return Column(
                children: [
                  for (var i = 0; i < fields.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 0.5,
                        thickness: 0.5,
                        indent: 16,
                        color: colorScheme.onSurface.withValues(alpha: 0.1),
                      ),
                    _FieldRow(
                      key: ValueKey(fields[i]),
                      label: strings.field(fields[i]),
                      controller: controllers[fields[i]]!,
                      hint: several.contains(fields[i]) ? strings.several : '',
                      numeric:
                          fields[i] == TagField.year ||
                          fields[i] == TagField.track,
                      stacked: stacked,
                      enabled: enabled,
                      onChanged: () => onChanged(fields[i]),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({
    super.key,
    required this.label,
    required this.controller,
    required this.hint,
    required this.numeric,
    required this.stacked,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final bool numeric;
  final bool stacked;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final labelText = Text(
      label,
      style: TextStyle(
        fontSize: stacked ? 12.5 : 15,
        fontWeight: stacked ? FontWeight.w600 : FontWeight.w400,
        color: colorScheme.onSurface.withValues(alpha: stacked ? 0.6 : 0.75),
      ),
    );
    final field = TextField(
      controller: controller,
      enabled: enabled,
      onChanged: (_) => onChanged(),
      maxLength: TagEdit.maxLength,
      keyboardType: numeric ? TextInputType.datetime : TextInputType.text,
      textCapitalization: TextCapitalization.sentences,
      style: TextStyle(fontSize: 16, color: colorScheme.onSurface),
      decoration: InputDecoration(
        isDense: true,
        counterText: '',
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 6),
        hintText: hint,
        hintStyle: TextStyle(
          fontStyle: FontStyle.italic,
          color: colorScheme.onSurface.withValues(alpha: 0.4),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [const SizedBox(height: 4), labelText, field],
            )
          : Row(
              children: [
                SizedBox(width: 132, child: labelText),
                Expanded(child: field),
              ],
            ),
    );
  }
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.progress, required this.cancel});

  final ValueNotifier<(int, int)> progress;
  final TagCancel cancel;

  @override
  Widget build(BuildContext context) {
    final strings = TagsStrings.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(strings.writing),
        content: ValueListenableBuilder<(int, int)>(
          valueListenable: progress,
          builder: (context, value, _) {
            final (done, total) = value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: total == 0 ? null : done / total,
                ),
                const SizedBox(height: 10),
                Text(strings.writingProgress(done, total)),
              ],
            );
          },
        ),
        actions: [
          TextButton(onPressed: cancel.cancel, child: Text(strings.stop)),
        ],
      ),
    );
  }
}
