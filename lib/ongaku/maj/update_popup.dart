/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/maj_strings.dart';
import 'package:musify/ongaku/maj/update_check.dart';
import 'package:musify/ongaku/maj/update_flow.dart';
import 'package:musify/ongaku/maj/update_state.dart';
import 'package:musify/ongaku/maj/whats_new.dart' show BreezeNoteList;

/// Breeze 2.3 « Mises à jour »: the pop-up (a glass dialog, opened with
/// `showOndeaDialog`). It shows the release, its size and its notes, then
/// the download's progress in place, and ends with « Installer ».

/// How the pop-up was left.
enum BreezePopupChoice {
  /// Closed without a choice (back, tap outside): back at the next check.
  dismissed,

  /// « Plus tard » with a time ([BreezePopupResult.later]).
  later,

  /// « Ignorer cette version ».
  ignore,

  /// « Attendre le Wi-Fi ».
  waitWifi,

  /// Left while the update downloads or is ready.
  busy,
}

class BreezePopupResult {
  const BreezePopupResult(this.choice, [this.later]);
  final BreezePopupChoice choice;
  final BreezeLater? later;
}

enum _View { main, later, metered }

class BreezeUpdatePopup extends StatefulWidget {
  const BreezeUpdatePopup({
    super.key,
    required this.info,
    required this.currentVersion,
    required this.flow,
    required this.notes,
    required this.isMetered,
    required this.now,
    required this.onInstall,
    this.onOpenNotes,
  });

  final BreezeUpdateInfo info;
  final String currentVersion;
  final BreezeUpdateFlow flow;

  /// Bullets to show; empty gives the « Voir les nouveautés » link.
  final List<String> notes;
  final bool Function() isMetered;
  final DateTime Function() now;

  /// Hands the file to Android's installer.
  final Future<void> Function(BuildContext context) onInstall;

  /// Opens the release page (null: no link).
  final VoidCallback? onOpenNotes;

  @override
  State<BreezeUpdatePopup> createState() => _BreezeUpdatePopupState();
}

class _BreezeUpdatePopupState extends State<BreezeUpdatePopup> {
  var _view = _View.main;

  void _close(BreezePopupResult result) => Navigator.of(context).pop(result);

  void _update() {
    if (widget.isMetered()) {
      setState(() => _view = _View.metered);
      return;
    }
    widget.flow.start();
  }

  @override
  Widget build(BuildContext context) {
    final strings = MajStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<BreezeFlowStatus>(
      valueListenable: widget.flow,
      builder: (context, status, _) {
        final ready = status.phase == BreezeFlowPhase.ready;
        return AlertDialog(
          key: const ValueKey('breeze-update-popup'),
          icon: Icon(
            ready
                ? FluentIcons.checkmark_circle_24_regular
                : FluentIcons.arrow_download_24_regular,
            color: colorScheme.primary,
            size: 32,
          ),
          title: Text(
            ready ? strings.ready : strings.available(widget.info.version),
            textAlign: TextAlign.center,
          ),
          // Breeze 3.1: the title and the content scroll when the cover
          // screen or large text leaves them less room than they need.
          scrollable: true,
          content: SizedBox(
            width: 360,
            child: _content(context, strings, status),
          ),
          actionsAlignment: MainAxisAlignment.end,
          actionsOverflowButtonSpacing: 4,
          actions: _actions(context, strings, status),
        );
      },
    );
  }

  Widget _content(
    BuildContext context,
    MajStrings strings,
    BreezeFlowStatus status,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final dim = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurface.withValues(alpha: 0.65),
    );
    final info = widget.info;
    final size = widget.flow.apk?.size;
    final facts = [
      '${widget.currentVersion} → ${info.version}',
      // Breeze 3.1: the size of the file this phone downloads.
      if (size != null) strings.size(size),
      if (info.date != null) strings.date(info.date!),
    ];
    final maxNotes = math
        .min(240, MediaQuery.sizeOf(context).height * 0.3)
        .toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          facts.join('  ·  '),
          key: const ValueKey('breeze-update-facts'),
          textAlign: TextAlign.center,
          style: dim,
        ),
        if (info.major) ...[
          const SizedBox(height: 6),
          Text(
            '⭐ ${strings.major}',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelLarge?.copyWith(
              color: colorScheme.primary,
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (status.phase == BreezeFlowPhase.ready)
          Text(strings.readyBody(info.version))
        else if (_view == _View.metered)
          Text(strings.meteredBody(size))
        else if (_view == _View.later && !status.busy)
          _laterChoices(strings)
        else ...[
          Text(
            strings.whatsNew,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          if (widget.notes.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxNotes),
              child: SingleChildScrollView(
                key: const ValueKey('breeze-update-notes'),
                child: BreezeNoteList(notes: widget.notes),
              ),
            )
          else if (widget.onOpenNotes != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: widget.onOpenNotes,
                child: Text(strings.seeNotes),
              ),
            ),
        ],
        if (status.phase == BreezeFlowPhase.downloading ||
            status.phase == BreezeFlowPhase.verifying) ...[
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              key: const ValueKey('breeze-update-progress'),
              value: status.phase == BreezeFlowPhase.verifying
                  ? null
                  : status.fraction,
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            status.phase == BreezeFlowPhase.verifying
                ? strings.verifying
                : status.received > 0
                ? strings.progress(status.received, status.total)
                : strings.downloading,
            style: dim,
          ),
        ],
        if (status.phase == BreezeFlowPhase.failed) ...[
          const SizedBox(height: 12),
          Text(strings.failed, style: TextStyle(color: colorScheme.error)),
        ],
        if (status.phase == BreezeFlowPhase.refused) ...[
          const SizedBox(height: 12),
          Text(strings.refused, style: TextStyle(color: colorScheme.error)),
        ],
      ],
    );
  }

  Widget _laterChoices(MajStrings strings) {
    final now = widget.now();
    Widget choice(String key, String label, VoidCallback onTap) => TextButton(
      key: ValueKey('breeze-later-$key'),
      style: TextButton.styleFrom(alignment: Alignment.centerLeft),
      onPressed: onTap,
      child: Text(label),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (breezeTonightAvailable(now))
          choice(
            'tonight',
            strings.tonight,
            () => _close(
              const BreezePopupResult(
                BreezePopupChoice.later,
                BreezeLater.tonight,
              ),
            ),
          ),
        choice(
          'tomorrow',
          strings.tomorrow,
          () => _close(
            const BreezePopupResult(
              BreezePopupChoice.later,
              BreezeLater.tomorrow,
            ),
          ),
        ),
        choice(
          'week',
          strings.nextWeek,
          () => _close(
            const BreezePopupResult(
              BreezePopupChoice.later,
              BreezeLater.nextWeek,
            ),
          ),
        ),
        choice(
          'ignore',
          strings.ignore,
          () => _close(const BreezePopupResult(BreezePopupChoice.ignore)),
        ),
      ],
    );
  }

  List<Widget> _actions(
    BuildContext context,
    MajStrings strings,
    BreezeFlowStatus status,
  ) {
    switch (status.phase) {
      case BreezeFlowPhase.ready:
        return [
          TextButton(
            key: const ValueKey('breeze-update-later'),
            onPressed: () => _close(
              const BreezePopupResult(
                BreezePopupChoice.later,
                BreezeLater.tomorrow,
              ),
            ),
            child: Text(strings.later),
          ),
          FilledButton(
            key: const ValueKey('breeze-update-install'),
            onPressed: () => widget.onInstall(context),
            child: Text(strings.install),
          ),
        ];
      case BreezeFlowPhase.downloading:
        return [
          TextButton(
            key: const ValueKey('breeze-update-cancel'),
            onPressed: widget.flow.cancel,
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () =>
                _close(const BreezePopupResult(BreezePopupChoice.busy)),
            child: Text(strings.later),
          ),
        ];
      case BreezeFlowPhase.verifying:
        return const [];
      case BreezeFlowPhase.failed:
        return [
          TextButton(
            onPressed: () =>
                _close(const BreezePopupResult(BreezePopupChoice.dismissed)),
            child: Text(strings.later),
          ),
          FilledButton(
            key: const ValueKey('breeze-update-retry'),
            onPressed: widget.flow.start,
            child: Text(strings.retry),
          ),
        ];
      case BreezeFlowPhase.refused:
        return [
          TextButton(
            onPressed: () =>
                _close(const BreezePopupResult(BreezePopupChoice.dismissed)),
            child: Text(strings.ok),
          ),
        ];
      case BreezeFlowPhase.idle:
        if (_view == _View.metered) {
          return [
            TextButton(
              key: const ValueKey('breeze-update-wait-wifi'),
              onPressed: () =>
                  _close(const BreezePopupResult(BreezePopupChoice.waitWifi)),
              child: Text(strings.waitWifi),
            ),
            FilledButton(
              key: const ValueKey('breeze-update-anyway'),
              onPressed: () {
                setState(() => _view = _View.main);
                widget.flow.start();
              },
              child: Text(strings.downloadAnyway),
            ),
          ];
        }
        return [
          TextButton(
            key: const ValueKey('breeze-update-later'),
            onPressed: () => setState(
              () => _view = _view == _View.later ? _View.main : _View.later,
            ),
            child: Text(strings.later),
          ),
          FilledButton(
            key: const ValueKey('breeze-update-go'),
            onPressed: _update,
            child: Text(strings.update),
          ),
        ];
    }
  }
}
