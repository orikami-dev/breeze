/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: the « Optimiser » group of the Stockage page and its sheets.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/optimiser_strings.dart';
import 'package:musify/ongaku/storage/optimiser/download_selection.dart';
import 'package:musify/ongaku/storage/optimiser/lighten_downloads.dart';
import 'package:musify/ongaku/storage/optimiser/optimiser_service.dart';
import 'package:musify/ongaku/storage/storage_breakdown.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';
import 'package:musify/widgets/confirmation_dialog.dart';

/// The « Optimiser » group: « Libérer de la place », « Alléger les
/// téléchargements », « Limite des téléchargements », « Nettoyage
/// automatique ».
class OndeaOptimiserGroup extends StatefulWidget {
  const OndeaOptimiserGroup({super.key, this.tint = const Color(0xFF30B0C7)});

  final Color tint;

  @override
  State<OndeaOptimiserGroup> createState() => _OndeaOptimiserGroupState();
}

class _OndeaOptimiserGroupState extends State<OndeaOptimiserGroup> {
  final _optimiser = StorageOptimiser.instance;
  final _lighten = LightenDownloads.instance;
  ({List<DownloadEntry> songs, int saving})? _lightenPlan;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lighten.progress.addListener(_onProgress);
    unawaited(_measure());
  }

  @override
  void dispose() {
    _lighten.progress.removeListener(_onProgress);
    super.dispose();
  }

  var _wasActive = false;

  void _onProgress() {
    final active = _lighten.progress.value.active;
    if (_wasActive && !active) unawaited(_measure());
    _wasActive = active;
  }

  Future<void> _measure() async {
    try {
      final plan = await _optimiser.lightenPlan();
      if (mounted) setState(() => _lightenPlan = plan);
    } catch (_) {}
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // « Libérer de la place »

  Future<void> _freeUp() => _run(() async {
    final strings = OptimiserStrings.of(context);
    final plan = await _optimiser.freeSpacePlan();
    final breakdown = await OndeaStorage.instance.refresh();
    if (!mounted) return;
    final groups = freeSpaceGroups(
      strings,
      plan: plan,
      listenCacheBytes: breakdown[StorageCategory.listenCache],
      artworkBytes: breakdown[StorageCategory.artwork],
    );
    if (groups.isEmpty) {
      showToast(context, strings.nothingToFree);
      return;
    }
    showCustomBottomSheet(
      context,
      FreeSpaceSheet(
        groups: groups,
        onFree: (chosen) {
          closeCurrentBottomSheet();
          unawaited(_free(chosen));
        },
      ),
    );
  });

  Future<void> _free(List<FreeSpaceGroup> chosen) async {
    final strings = OptimiserStrings.of(context);
    final storage = OndeaStorage.instance;
    final before = storage.breakdown.value?.used;
    for (final group in chosen) {
      switch (group.kind) {
        case FreeSpaceKind.listenCache:
          await storage.clear(StorageCategory.listenCache);
        case FreeSpaceKind.artworkCache:
          await storage.clear(StorageCategory.artwork);
        case _:
          await _optimiser.remove(group.songs);
      }
    }
    final after = (await storage.refresh()).used;
    if (!mounted) return;
    final freed = before == null
        ? chosen.fold(0, (sum, g) => sum + g.bytes)
        : (before - after).clamp(0, 1 << 52);
    showToast(context, strings.freed(freed));
    unawaited(_measure());
  }

  // « Alléger les téléchargements »

  Future<void> _startLighten() => _run(() async {
    final strings = OptimiserStrings.of(context);
    final plan = await _optimiser.lightenPlan();
    if (!mounted) return;
    setState(() => _lightenPlan = plan);
    if (plan.songs.isEmpty) {
      showToast(context, strings.lightenNone);
      return;
    }
    final ok = await _confirm(
      strings.lightenQuestion(plan.songs.length, plan.saving),
      strings.lightenStart,
    );
    if (ok) await _lighten.start([for (final s in plan.songs) s.id]);
  });

  Future<bool> _confirm(String message, String submit) async {
    final ok = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => ConfirmationDialog(
        confirmationMessage: message,
        submitMessage: submit,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onSubmit: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    return ok == true && mounted;
  }

  // « Limite des téléchargements » and « Nettoyage automatique »

  /// Shows what [plan] would remove at once; true when the user agrees.
  Future<bool> _agreeToRemove(List<DownloadEntry> plan) async {
    if (plan.isEmpty) return true;
    final agreed = Completer<bool>();
    void answer(bool value) {
      if (!agreed.isCompleted) agreed.complete(value);
    }

    showCustomBottomSheet(
      context,
      // A sheet swiped away answers no.
      _OnDispose(
        onDispose: () => answer(false),
        child: RemovalPreview(
          songs: plan,
          onConfirm: () {
            answer(true);
            closeCurrentBottomSheet();
          },
          onCancel: () {
            answer(false);
            closeCurrentBottomSheet();
          },
        ),
      ),
    );
    return agreed.future;
  }

  Future<void> _setCap(int bytes) => _run(() async {
    if (bytes > 0) {
      final plan = await _optimiser.capPreview(bytes);
      if (!mounted || !await _agreeToRemove(plan)) return;
      ondeaDownloadCap.value = bytes;
      final freed = await _optimiser.enforceCap();
      if (mounted && freed > 0) {
        showToast(context, OptimiserStrings.of(context).freed(freed));
      }
    } else {
      ondeaDownloadCap.value = 0;
    }
  });

  Future<void> _setCleanup(int months) => _run(() async {
    if (months > 0) {
      final plan = await _optimiser.cleanupPreview(months);
      if (!mounted || !await _agreeToRemove(plan)) return;
      ondeaAutoCleanupMonths.value = months;
      final freed = await _optimiser.autoCleanup(force: true);
      if (mounted && freed > 0) {
        showToast(context, OptimiserStrings.of(context).freed(freed));
      }
    } else {
      ondeaAutoCleanupMonths.value = 0;
    }
  });

  String _capLabel(OptimiserStrings strings, int bytes) =>
      bytes <= 0 ? strings.off : strings.size(bytes);

  String _cleanupLabel(OptimiserStrings strings, int months) =>
      months <= 0 ? strings.cleanupOff : strings.months(months);

  void _pickCap(OptimiserStrings strings) {
    final current = ondeaDownloadCap.value;
    final custom = !downloadCapChoices.contains(current);
    _picker([
      for (final bytes in downloadCapChoices)
        (
          label: _capLabel(strings, bytes),
          selected: bytes == current,
          icon: bytes == 0 ? Icons.block_rounded : Icons.sd_storage_rounded,
          onTap: () => unawaited(_setCap(bytes)),
        ),
      (
        label: custom
            ? '${strings.custom} · ${strings.size(current)}'
            : strings.custom,
        selected: custom,
        icon: Icons.edit_rounded,
        onTap: () => unawaited(_askCustomCap(strings)),
      ),
    ]);
  }

  Future<void> _askCustomCap(OptimiserStrings strings) async {
    final bytes = await showOndeaDialog<int>(
      context: context,
      builder: (_) => _CustomCapDialog(strings: strings),
    );
    if (bytes != null && mounted) await _setCap(bytes);
  }

  void _pickCleanup(OptimiserStrings strings) {
    final current = ondeaAutoCleanupMonths.value;
    _picker([
      for (final months in autoCleanupChoices)
        (
          label: _cleanupLabel(strings, months),
          selected: months == current,
          icon: months == 0 ? Icons.block_rounded : Icons.event_rounded,
          onTap: () => unawaited(_setCleanup(months)),
        ),
    ]);
  }

  void _picker(
    List<({String label, bool selected, IconData icon, VoidCallback onTap})>
    options,
  ) {
    showCustomBottomSheet(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in options)
            BottomSheetBar(
              option.label,
              () {
                ongakuClosePicker(context);
                option.onTap();
              },
              option.selected,
              icon: option.icon,
            ),
        ],
      ),
    );
  }

  Widget _value(String text) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(fontSize: 15, color: color.withValues(alpha: 0.5)),
          ),
        ),
        Icon(
          Icons.chevron_right_rounded,
          size: 22,
          color: color.withValues(alpha: 0.3),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = OptimiserStrings.of(context);
    return OngakuSettingsGroup(
      title: strings.group,
      tint: widget.tint,
      children: [
        OngakuSettingsRow(
          title: strings.freeUp,
          icon: Icons.cleaning_services_rounded,
          description: strings.freeUpDescription,
          trailing: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _busy ? null : _freeUp,
        ),
        // Only this row follows the pass, not the whole page.
        ValueListenableBuilder<LightenProgress>(
          valueListenable: _lighten.progress,
          builder: (context, progress, _) => _lightenRow(strings, progress),
        ),
        OngakuSettingsRow(
          title: strings.cap,
          icon: Icons.storage_rounded,
          description: strings.capDescription,
          trailing: _value(_capLabel(strings, ondeaDownloadCap.value)),
          onTap: _busy ? null : () => _pickCap(strings),
        ),
        OngakuSettingsRow(
          title: strings.cleanup,
          icon: Icons.auto_delete_rounded,
          description: strings.cleanupDescription,
          trailing: _value(
            _cleanupLabel(strings, ondeaAutoCleanupMonths.value),
          ),
          onTap: _busy ? null : () => _pickCleanup(strings),
        ),
      ],
    );
  }

  Widget _lightenRow(OptimiserStrings strings, LightenProgress progress) {
    if (progress.active) {
      return OngakuSettingsRow(
        title: strings.lighten,
        icon: Icons.compress_rounded,
        description: progress.waiting
            ? '${strings.lightenWaiting} · '
                  '${strings.lightenProgress(progress.done, progress.total, progress.savedBytes)}'
            : strings.lightenProgress(
                progress.done,
                progress.total,
                progress.savedBytes,
              ),
        trailing: TextButton(
          onPressed: () => unawaited(_lighten.cancel()),
          child: Text(strings.stop),
        ),
      );
    }
    final plan = _lightenPlan;
    final String? description;
    if (progress.savedBytes > 0) {
      description = strings.lightenDone(progress.savedBytes);
    } else if (plan == null) {
      description = null;
    } else if (plan.songs.isEmpty) {
      description = strings.lightenNone;
    } else {
      description = strings.lightenDescription(plan.saving);
    }
    return OngakuSettingsRow(
      title: strings.lighten,
      icon: Icons.compress_rounded,
      description: description,
      onTap: _busy ? null : _startLighten,
    );
  }
}

/// The download-quality choices with their size per hour: « Économe »
/// first, Musify's own qualities after ('low' only when it is the one set).
List<String> downloadQualityChoices(String? current) => [
  economyQuality,
  if (current == 'low') 'low',
  'medium',
  'high',
];

/// « ≈ 29 Mo/h » for [quality].
String qualityPerHour(OptimiserStrings strings, String quality) =>
    strings.perHour(bytesPerMinute(quality) * 60);

// ---------------------------------------------------------------------------
// « Libérer de la place »

enum FreeSpaceKind { duplicates, neverPlayed, stale, listenCache, artworkCache }

/// One group of the sheet.
class FreeSpaceGroup {
  const FreeSpaceGroup({
    required this.kind,
    required this.title,
    required this.bytes,
    this.songs = const [],
  });

  final FreeSpaceKind kind;
  final String title;
  final int bytes;
  final List<DownloadEntry> songs;
}

/// The groups worth showing (something to free in each).
List<FreeSpaceGroup> freeSpaceGroups(
  OptimiserStrings strings, {
  required FreeSpacePlan plan,
  required int listenCacheBytes,
  required int artworkBytes,
}) => [
  for (final (kind, title, songs) in [
    (FreeSpaceKind.duplicates, strings.duplicates, plan.duplicates),
    (FreeSpaceKind.neverPlayed, strings.neverPlayed, plan.neverPlayed),
    (FreeSpaceKind.stale, strings.notPlayed3Months, plan.stale),
  ])
    if (songs.isNotEmpty)
      FreeSpaceGroup(
        kind: kind,
        title: title,
        bytes: totalBytes(songs),
        songs: songs,
      ),
  if (listenCacheBytes > 0)
    FreeSpaceGroup(
      kind: FreeSpaceKind.listenCache,
      title: strings.listenCache,
      bytes: listenCacheBytes,
    ),
  if (artworkBytes > 0)
    FreeSpaceGroup(
      kind: FreeSpaceKind.artworkCache,
      title: strings.artworkCache,
      bytes: artworkBytes,
    ),
];

/// The preview of « Libérer de la place »: one row per group with its size
/// and a checkbox, its songs under it, the total on the button. Nothing is
/// deleted before the button is pressed.
class FreeSpaceSheet extends StatefulWidget {
  const FreeSpaceSheet({super.key, required this.groups, required this.onFree});

  final List<FreeSpaceGroup> groups;
  final void Function(List<FreeSpaceGroup> chosen) onFree;

  @override
  State<FreeSpaceSheet> createState() => _FreeSpaceSheetState();
}

class _FreeSpaceSheetState extends State<FreeSpaceSheet> {
  // Duplicates and caches are safe picks; songs heard once are the user's.
  late final _chosen = <FreeSpaceKind>{
    for (final g in widget.groups)
      if (g.kind != FreeSpaceKind.stale) g.kind,
  };
  final _open = <FreeSpaceKind>{};

  @override
  Widget build(BuildContext context) {
    final strings = OptimiserStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final chosen = [
      for (final g in widget.groups)
        if (_chosen.contains(g.kind)) g,
    ];
    final total = chosen.fold(0, (sum, g) => sum + g.bytes);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Text(
              strings.freeUp,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          for (final group in widget.groups) ...[
            CheckboxListTile(
              value: _chosen.contains(group.kind),
              onChanged: (on) => setState(
                () => on == true
                    ? _chosen.add(group.kind)
                    : _chosen.remove(group.kind),
              ),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: const EdgeInsets.only(left: 4, right: 4),
              title: Text(group.title),
              subtitle: Text(
                group.songs.isEmpty
                    ? strings.size(group.bytes)
                    : '${strings.songs(group.songs.length)} · '
                          '${strings.size(group.bytes)}',
              ),
              secondary: group.songs.isEmpty
                  ? null
                  : IconButton(
                      tooltip: group.title,
                      icon: Icon(
                        _open.contains(group.kind)
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                      onPressed: () => setState(
                        () => _open.contains(group.kind)
                            ? _open.remove(group.kind)
                            : _open.add(group.kind),
                      ),
                    ),
            ),
            if (_open.contains(group.kind))
              _SongLines(songs: group.songs, color: colorScheme.onSurface),
          ],
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton(
              onPressed: chosen.isEmpty ? null : () => widget.onFree(chosen),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: Text(strings.freeButton(total)),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a new limit or cleanup removes at once, before it is turned on.
class RemovalPreview extends StatelessWidget {
  const RemovalPreview({
    super.key,
    required this.songs,
    required this.onConfirm,
    required this.onCancel,
  });

  final List<DownloadEntry> songs;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final strings = OptimiserStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.removeTitle(songs.length, totalBytes(songs)),
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            strings.removeNote,
            style: TextStyle(
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
          _SongLines(songs: songs, color: colorScheme.onSurface),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: onCancel,
                  child: Text(strings.cancel),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: onConfirm,
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                  child: Text(strings.removeAndTurnOn),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Song titles with their sizes, at most [max] then « et N de plus ».
class _SongLines extends StatelessWidget {
  const _SongLines({required this.songs, required this.color});

  static const max = 40;

  final List<DownloadEntry> songs;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final strings = OptimiserStrings.of(context);
    final faint = color.withValues(alpha: 0.55);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final song in songs.take(max))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      song.artist.isEmpty
                          ? ondeaDisplayTitle(song.title)
                          : '${ondeaDisplayTitle(song.title, song.artist)} · '
                                '${ondeaDisplayArtist(song.artist, song.title)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: color),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    strings.size(song.bytes),
                    style: TextStyle(fontSize: 13, color: faint),
                  ),
                ],
              ),
            ),
          if (songs.length > max)
            Text(
              strings.andMore(songs.length - max),
              style: TextStyle(fontSize: 13, color: faint),
            ),
        ],
      ),
    );
  }
}

class _CustomCapDialog extends StatefulWidget {
  const _CustomCapDialog({required this.strings});

  final OptimiserStrings strings;

  @override
  State<_CustomCapDialog> createState() => _CustomCapDialogState();
}

class _CustomCapDialogState extends State<_CustomCapDialog> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final bytes = parseCapGigabytes(_text.text);
    if (bytes == null) {
      setState(() => _error = widget.strings.invalidCap);
      return;
    }
    Navigator.of(context).pop(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return AlertDialog(
      title: Text(strings.customCapTitle),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          hintText: strings.customCapHint,
          errorText: _error,
          suffixText: strings.language == 'fr' ? 'Go' : 'GB',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(strings.ok)),
      ],
    );
  }
}

/// Calls [onDispose] when its sheet goes away.
class _OnDispose extends StatefulWidget {
  const _OnDispose({required this.onDispose, required this.child});

  final VoidCallback onDispose;
  final Widget child;

  @override
  State<_OnDispose> createState() => _OnDisposeState();
}

class _OnDisposeState extends State<_OnDispose> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
