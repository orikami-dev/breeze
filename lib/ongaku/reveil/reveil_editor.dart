/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/reveil_strings.dart';
import 'package:musify/ongaku/reveil/reveil_logic.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/reveil/reveil_widgets.dart';

/// What the editor was closed with.
enum ReveilEditAction { save, delete, test }

typedef ReveilEdit = ({ReveilAlarm alarm, ReveilEditAction action});

/// Breeze 2.5 « Réveil »: the alarm editor, a glass sheet (a popover on
/// the open foldable): the time wheels, the days, the music, the rise,
/// the end volume and « Répéter ».
Future<ReveilEdit?> showReveilEditor(
  BuildContext context, {
  required ReveilAlarm alarm,
  required bool isNew,
  BuildContext? anchor,
}) => showOndeaGlassSheet<ReveilEdit>(
  context,
  anchor: anchor,
  width: 400,
  builder: (sheet) => ReveilEditor(alarm: alarm, isNew: isNew),
);

class ReveilEditor extends StatefulWidget {
  const ReveilEditor({super.key, required this.alarm, required this.isNew});

  final ReveilAlarm alarm;
  final bool isNew;

  @override
  State<ReveilEditor> createState() => _ReveilEditorState();
}

class _ReveilEditorState extends State<ReveilEditor> {
  late ReveilAlarm _alarm = widget.alarm;

  void _set(ReveilAlarm alarm) => setState(() => _alarm = alarm);

  void _close(ReveilEditAction action) =>
      Navigator.of(context)
          .pop((alarm: _alarm.copyWith(enabled: true), action: action));

  Future<void> _pickMusic() async {
    final source = await showReveilSourcePicker(context, _alarm.source);
    if (source != null && mounted) _set(_alarm.copyWith(source: source));
  }

  @override
  Widget build(BuildContext context) {
    final strings = ReveilStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final next = reveilNextRing(
      _alarm.copyWith(
        enabled: true,
        armedAt: BreezeReveil.clock().millisecondsSinceEpoch,
      ),
      BreezeReveil.clock(),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(widget.isNew ? strings.newAlarm : strings.editAlarm),
        const SizedBox(height: 4),
        Center(
          child: BreezeTimeWheel(
            hour: _alarm.hour,
            minute: _alarm.minute,
            hoursLabel: strings.hours,
            minutesLabel: strings.minutes,
            onChanged: (h, m) => _set(_alarm.copyWith(hour: h, minute: m)),
          ),
        ),
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              strings.ringsIn(next.difference(BreezeReveil.clock())),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.primary,
              ),
            ),
          ),
        BreezeFieldLabel(strings.repeatDays, value: strings.days(_alarm.days)),
        _DayRow(
          days: _alarm.days,
          strings: strings,
          onChanged: (days) => _set(_alarm.copyWith(days: days)),
        ),
        BreezeFieldLabel(strings.music),
        _ValueRow(
          icon: _sourceIcon(_alarm.source.kind),
          label: BreezeReveil.sourceLabel(_alarm.source, strings),
          onTap: _pickMusic,
        ),
        BreezeFieldLabel(
          strings.ramp,
          value: strings.length(_alarm.rampSeconds),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final seconds in ReveilAlarm.rampChoices)
              BreezePill(
                label: strings.length(seconds),
                selected: _alarm.rampSeconds == seconds,
                onTap: () => _set(_alarm.copyWith(rampSeconds: seconds)),
              ),
          ],
        ),
        BreezeFieldLabel(strings.volume, value: strings.percent(_alarm.volume)),
        Slider(
          value: _alarm.volume.toDouble(),
          min: 10,
          max: 100,
          divisions: 18,
          semanticFormatterCallback: (v) => strings.percent(v.round()),
          onChanged: (v) => _set(_alarm.copyWith(volume: v.round())),
        ),
        BreezeFieldLabel(strings.snooze),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final minutes in ReveilAlarm.snoozeChoices)
              BreezePill(
                label: minutes == 0
                    ? strings.snoozeOff
                    : strings.minutesShort(minutes),
                selected: _alarm.snoozeMinutes == minutes,
                onTap: () => _set(_alarm.copyWith(snoozeMinutes: minutes)),
              ),
          ],
        ),
        const SizedBox(height: 18),
        BreezeBigButton(
          label: strings.save,
          primary: true,
          height: 50,
          onTap: () => _close(ReveilEditAction.save),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            BreezePill(
              label: strings.test,
              icon: Icons.play_arrow_rounded,
              semanticLabel: '${strings.test}. ${strings.testBody}',
              onTap: () => _close(ReveilEditAction.test),
            ),
            if (!widget.isNew)
              BreezePill(
                label: strings.delete,
                icon: Icons.delete_outline_rounded,
                onTap: () => _close(ReveilEditAction.delete),
              ),
          ],
        ),
      ],
    );
  }
}

IconData _sourceIcon(ReveilSourceKind kind) => switch (kind) {
  ReveilSourceKind.favorites => Icons.star_rounded,
  ReveilSourceKind.downloads => Icons.download_done_rounded,
  ReveilSourceKind.dailyMix => Icons.auto_awesome_rounded,
  ReveilSourceKind.playlist => Icons.queue_music_rounded,
  ReveilSourceKind.radio => Icons.radio_rounded,
};

/// The seven days, Monday first: round pills.
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.days,
    required this.strings,
    required this.onChanged,
  });

  final int days;
  final ReveilStrings strings;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: 4,
    runSpacing: 8,
    children: [
      for (var i = 0; i < 7; i++)
        BreezePill(
          label: strings.dayLetter(i),
          semanticLabel: strings.dayName(i),
          round: true,
          selected: ReveilDays.has(days, i),
          onTap: () => onChanged(ReveilDays.toggled(days, i)),
        ),
    ],
  );
}

/// A row that shows a value and opens its picker.
class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: ondeaGlassFill(context),
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 20, color: colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colorScheme.onSurface.withValues(alpha: 0.45),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the alarm plays: favourites, downloads, the mix of the day, one
/// of the user's playlists or favourite stations.
Future<ReveilSource?> showReveilSourcePicker(
  BuildContext context,
  ReveilSource current,
) {
  final strings = ReveilStrings.of(context);
  final library = BreezeReveil.library;
  return showOndeaGlassSheet<ReveilSource>(
    context,
    width: 360,
    builder: (sheet) {
      final colorScheme = Theme.of(sheet).colorScheme;
      Widget heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
      );
      Widget empty(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14,
            color: colorScheme.onSurface.withValues(alpha: 0.5),
          ),
        ),
      );
      OndeaMenuRow row(ReveilSource source, String label) => OndeaMenuRow(
        icon: _sourceIcon(source.kind),
        label: label,
        selected: source.kind == current.kind && source.id == current.id,
        onTap: () => Navigator.of(sheet).pop(source),
      );
      final playlists = library.playlists;
      final stations = library.stations;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OndeaSheetTitle(strings.chooseMusic),
          OndeaMenuList(
            children: [
              row(ReveilSource.favorites, strings.favorites),
              row(ReveilSource.downloads, strings.downloads),
              row(ReveilSource.dailyMix, strings.dailyMix),
            ],
          ),
          heading(strings.playlist),
          if (playlists.isEmpty)
            empty(strings.noPlaylist)
          else
            OndeaMenuList(
              children: [
                for (final playlist in playlists.take(30))
                  row(
                    ReveilSource(
                      ReveilSourceKind.playlist,
                      id: playlist.id,
                      name: playlist.name,
                    ),
                    playlist.name,
                  ),
              ],
            ),
          heading(strings.radio),
          if (stations.isEmpty)
            empty(strings.noRadio)
          else
            OndeaMenuList(
              children: [
                for (final station in stations.take(30))
                  row(
                    ReveilSource(
                      ReveilSourceKind.radio,
                      id: station.id,
                      name: station.name,
                    ),
                    station.name,
                  ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
            child: Text(
              strings.offlineNote,
              style: TextStyle(
                fontSize: 12.5,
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
