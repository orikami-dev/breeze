/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/bibliotheque/playlist_export.dart';
import 'package:musify/ongaku/l10n/lecture_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// How the file leaves the app: the share sheet, or a folder chosen with
/// the system picker. Replaced in tests.
typedef OndeaExportSink = Future<bool> Function(
  String fileName,
  Uint8List bytes,
  String mimeType,
);

/// Android's share sheet (same way as the library backup).
Future<bool> ondeaShareExport(
  String fileName,
  Uint8List bytes,
  String mimeType,
) async {
  final file = File('${(await getTemporaryDirectory()).path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  final result = await SharePlus.instance.share(
    ShareParams(
      subject: fileName,
      files: [XFile(file.path, mimeType: mimeType)],
      fileNameOverrides: [fileName],
    ),
  );
  return result.status != ShareResultStatus.unavailable;
}

/// A folder chosen by the user (system picker, as the library backup).
Future<bool> ondeaSaveExport(
  String fileName,
  Uint8List bytes,
  String mimeType,
) async {
  final saved = await FilePicker.saveFile(fileName: fileName, bytes: bytes);
  return saved != null;
}

void _toast(BuildContext context, String message) =>
    showToast(context, message);

/// « Exporter »: M3U or CSV, then share or save to a folder.
Future<void> showOndeaExportSheet(
  BuildContext context, {
  required String title,
  required List<Map> songs,
  OndeaExportSink share = ondeaShareExport,
  OndeaExportSink save = ondeaSaveExport,
  void Function(BuildContext context, String message) notify = _toast,
}) {
  final strings = LectureStrings.of(context);
  if (songs.isEmpty) {
    notify(context, strings.exportEmpty);
    return Future.value();
  }
  return showModalBottomSheet<void>(
    sheetAnimationStyle: ondeaSheetAnimation,
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (_) => _ExportSheet(
      title: title,
      songs: songs,
      share: share,
      save: save,
      notify: notify,
      messenger: context,
    ),
  );
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({
    required this.title,
    required this.songs,
    required this.share,
    required this.save,
    required this.notify,
    required this.messenger,
  });

  final String title;
  final List<Map> songs;
  final OndeaExportSink share;
  final OndeaExportSink save;
  final void Function(BuildContext context, String message) notify;

  /// The page under the sheet: the message shows there once it closes.
  final BuildContext messenger;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  var _format = OndeaExportFormat.m3u;
  bool _busy = false;

  Future<void> _send(OndeaExportSink sink) async {
    if (_busy) return;
    setState(() => _busy = true);
    final strings = LectureStrings.of(context);
    var ok = false;
    try {
      final bytes = Uint8List.fromList(
        ondeaPlaylistBytes(_format, widget.title, widget.songs),
      );
      ok = await sink(
        ondeaExportFileName(widget.title, _format),
        bytes,
        _format.mimeType,
      );
      if (!ok) logger.log('Breeze export: cancelled or unavailable');
    } catch (e) {
      logger.log('Breeze export: failed', error: e);
      if (widget.messenger.mounted) {
        widget.notify(widget.messenger, strings.exportFailed);
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    if (ok && widget.messenger.mounted) {
      widget.notify(widget.messenger, strings.exportSaved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = LectureStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    Widget format(OndeaExportFormat value, String label, String description) {
      final selected = _format == value;
      return ListTile(
        leading: Icon(
          selected
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
          color: colorScheme.primary,
        ),
        title: Text(label),
        subtitle: Text(description),
        selected: selected,
        onTap: _busy ? null : () => setState(() => _format = value),
      );
    }

    Widget action(IconData icon, String label, OndeaExportSink sink) =>
        ListTile(
          leading: Icon(icon, color: colorScheme.primary),
          title: Text(label),
          enabled: !_busy,
          onTap: () => _send(sink),
        );

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                strings.export,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
            ),
            const Divider(height: 1),
            format(
              OndeaExportFormat.m3u,
              strings.exportM3u,
              strings.exportM3uDescription,
            ),
            format(
              OndeaExportFormat.csv,
              strings.exportCsv,
              strings.exportCsvDescription,
            ),
            const Divider(height: 1),
            action(Icons.ios_share_rounded, strings.exportShare, widget.share),
            action(Icons.folder_open_rounded, strings.exportSave, widget.save),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// The round « Exporter » key of a playlist page header (liked songs, own
/// playlists). [songs] is read on tap.
Widget ondeaExportIconButton(
  BuildContext context, {
  required String title,
  required List<Map> Function() songs,
}) => IconButton.filledTonal(
  icon: const Icon(Icons.ios_share_rounded),
  iconSize: 24,
  tooltip: LectureStrings.of(context).export,
  onPressed: () => showOndeaExportSheet(
    context,
    title: title,
    songs: List<Map>.from(songs().whereType<Map>()),
  ),
);
