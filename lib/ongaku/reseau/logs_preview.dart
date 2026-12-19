/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/reseau_strings.dart';

/// Breeze 3.1: the exact text of a logs report, line by line, before it
/// leaves the phone. The lines are built as they scroll in: a long report
/// costs no more than a short one.
class BreezeLogsPreview extends StatelessWidget {
  BreezeLogsPreview({super.key, required this.payload})
    : lines = payload.split('\n');

  /// The text sent, as it is.
  final String payload;

  /// [payload] cut at its line breaks: joined with '\n' they give it back.
  final List<String> lines;

  /// Size of [payload] once sent (UTF-8).
  int get bytes => utf8.encode(payload).length;

  @override
  Widget build(BuildContext context) {
    final strings = ReseauStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final faint = colorScheme.onSurface.withValues(alpha: 0.65);
    // One scroll view: on a short screen with large text, the header
    // scrolls away with the lines instead of squeezing them out.
    return CustomScrollView(
      key: const ValueKey('breeze-logs-preview-lines'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings.logsPreviewTitle,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  strings.logsPreviewHidden,
                  style: TextStyle(fontSize: 13.5, color: faint),
                ),
                const SizedBox(height: 2),
                Text(
                  strings.logsPreviewSize(lines.length, bytes),
                  key: const ValueKey('breeze-logs-preview-size'),
                  style: TextStyle(fontSize: 13.5, color: faint),
                ),
              ],
            ),
          ),
        ),
        DecoratedSliver(
          decoration: BoxDecoration(
            color: colorScheme.onSurface.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
          ),
          sliver: SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverList.builder(
              itemCount: lines.length,
              itemBuilder: (context, i) => Text(
                lines[i],
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  height: 1.35,
                  color: colorScheme.onSurface.withValues(alpha: 0.85),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows [payload] on glass with « Annuler » and « Envoyer »; true when
/// the user chose to send it.
Future<bool> showBreezeLogsPreview(BuildContext context, String payload) async {
  final send = await showOndeaModalSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final strings = ReseauStrings.of(sheet);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(child: BreezeLogsPreview(payload: payload)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    key: const ValueKey('breeze-logs-preview-cancel'),
                    onPressed: () => Navigator.of(sheet).pop(false),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(strings.logsPreviewCancel),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('breeze-logs-preview-send'),
                    onPressed: () => Navigator.of(sheet).pop(true),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(strings.logsPreviewSend),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return send ?? false;
}

/// The logs leave the phone only after the preview: [send] gets the very
/// text shown, nothing else.
Future<bool> breezeSendLogsAfterPreview(
  BuildContext context,
  String payload,
  Future<void> Function(String content) send,
) async {
  if (!await showBreezeLogsPreview(context, payload)) return false;
  await send(payload);
  return true;
}
