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

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/reveil_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_editor.dart';
import 'package:musify/ongaku/reveil/reveil_logic.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/reveil/reveil_widgets.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of the « Réveil » page, under the settings.
const breezeReveilPath = '/settings/reveil';

const _tint = Color(0xFFFF9500);

/// Settings > Réveil. Goes with the other `/settings/...` pages.
List<GoRoute> breezeReveilRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'reveil',
    pageBuilder: (context, state) =>
        pushPage(child: const ReveilPage(), state: state),
  ),
];

/// The row of Paramètres > Lecture that opens « Réveil », with the next
/// ring time.
Widget breezeReveilSettingsEntry(BuildContext context) =>
    const _ReveilSettingsEntry();

List<String> breezeReveilSettingsTerms(BuildContext context) =>
    ReveilStrings.of(context).terms;

bool _use24(BuildContext context) =>
    MediaQuery.maybeAlwaysUse24HourFormatOf(context) ??
    ReveilStrings.of(context).language != 'en';

class _ReveilSettingsEntry extends StatelessWidget {
  const _ReveilSettingsEntry();

  @override
  Widget build(BuildContext context) {
    final strings = ReveilStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([BreezeReveil.alarms, BreezeReveil.status]),
      builder: (context, _) {
        final now = BreezeReveil.clock();
        final soonest = reveilSoonest(
          BreezeReveil.alarms.value,
          now,
          known: BreezeReveil.status.value.next,
        );
        return OngakuSettingsRow(
          title: strings.title,
          icon: Icons.alarm_rounded,
          description: soonest == null
              ? strings.entryDescription
              : strings.next(
                  strings.when(soonest.$2, now, use24: _use24(context)),
                ),
          onTap: () => context.push(breezeReveilPath),
        );
      },
    );
  }
}

/// Breeze 2.5 « Réveil »: the alarms, each with its next ring time, a
/// switch, and its editor; what Android does not allow yet, if anything.
class ReveilPage extends StatefulWidget {
  const ReveilPage({super.key});

  @override
  State<ReveilPage> createState() => _ReveilPageState();
}

class _ReveilPageState extends State<ReveilPage> {
  @override
  void initState() {
    super.initState();
    unawaited(BreezeReveil.refresh());
  }

  Future<bool> _notificationsReady() async {
    if (!BreezeReveil.channel.supported) return true;
    if (BreezeReveil.status.value.notifications) return true;
    final strings = ReveilStrings.of(context);
    // One sentence first, then Android's own question.
    final go = await showOndeaDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        icon: Icon(
          Icons.notifications_active_outlined,
          color: Theme.of(dialog).colorScheme.primary,
        ),
        title: Text(strings.askNotifications),
        content: Text(
          strings.askNotificationsBody,
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(strings.later),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(strings.continueLabel),
          ),
        ],
      ),
    );
    if (go != true) return false;
    final granted = await BreezeReveil.channel.requestNotifications();
    await BreezeReveil.refresh();
    return granted;
  }

  Future<void> _edit(ReveilAlarm? existing, BuildContext anchor) async {
    final strings = ReveilStrings.of(context);
    final alarms = BreezeReveil.alarms.value;
    if (existing == null && alarms.length >= ReveilAlarm.maxAlarms) {
      showToast(context, strings.tooMany);
      return;
    }
    final now = BreezeReveil.clock();
    final edit = await showReveilEditor(
      context,
      anchor: anchor,
      isNew: existing == null,
      alarm:
          existing ??
          ReveilAlarm(
            id: reveilNewId(alarms),
            hour: 7,
            minute: 0,
            days: ReveilDays.weekdays,
            source: BreezeReveil.library.favorites.isEmpty
                ? ReveilSource.downloads
                : ReveilSource.favorites,
          ),
    );
    if (edit == null || !mounted) return;
    switch (edit.action) {
      case ReveilEditAction.delete:
        await BreezeReveil.remove(edit.alarm.id);
        if (mounted) showToast(context, strings.deleted);
      case ReveilEditAction.save:
      case ReveilEditAction.test:
        await BreezeReveil.save(edit.alarm);
        if (!mounted) return;
        if (existing == null) await _notificationsReady();
        if (!mounted) return;
        if (edit.action == ReveilEditAction.test) {
          if (!BreezeReveil.channel.supported) {
            showToast(context, strings.androidOnly);
          } else {
            await BreezeReveil.preview(edit.alarm);
          }
          return;
        }
        final next = BreezeReveil.nextRing(
          BreezeReveil.alarms.value.firstWhere((a) => a.id == edit.alarm.id),
        );
        if (next != null && mounted) {
          showToast(
            context,
            strings.alarmIn(next.difference(now)),
            icon: Icons.alarm_on_rounded,
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ReveilStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          BreezeReveil.alarms,
          BreezeReveil.status,
        ]),
        builder: (context, _) {
          final alarms = BreezeReveil.alarms.value;
          final status = BreezeReveil.status.value;
          final supported = BreezeReveil.channel.supported;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: strings.title,
                  showBack: true,
                  trailing: Builder(
                    builder: (button) => OngakuCircleButton(
                      icon: Icons.add_rounded,
                      tooltip: strings.add,
                      onTap: () => _edit(null, button),
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
                sliver: SliverList.list(
                  children: [
                    if (supported) _Warnings(status: status, strings: strings),
                    if (alarms.isEmpty)
                      _Empty(strings: strings, onAdd: (c) => _edit(null, c))
                    else ...[
                      _NextLine(strings: strings),
                      for (final alarm in alarms)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Builder(
                            builder: (tile) => _AlarmTile(
                              alarm: alarm,
                              strings: strings,
                              onTap: () => _edit(alarm, tile),
                              onToggle: (on) =>
                                  BreezeReveil.toggle(alarm.id, on: on),
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 12),
                    if (!supported)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Text(
                          strings.androidOnly,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurface.withValues(
                              alpha: 0.55,
                            ),
                          ),
                        ),
                      ),
                    OngakuSettingsGroup(
                      title: '',
                      tint: _tint,
                      children: [
                        OngakuSettingsRow(
                          title: strings.tips,
                          icon: Icons.verified_user_outlined,
                          description: strings.offlineNote,
                          onTap: () => showReveilTips(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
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
}

/// « Sonne dans 7 h 30 »: a small leaf that follows the clock by itself.
class _NextLine extends StatefulWidget {
  const _NextLine({required this.strings});

  final ReveilStrings strings;

  @override
  State<_NextLine> createState() => _NextLineState();
}

class _NextLineState extends State<_NextLine> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = BreezeReveil.clock();
    final soonest = reveilSoonest(
      BreezeReveil.alarms.value,
      now,
      known: BreezeReveil.status.value.next,
    );
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Text(
        soonest == null
            ? widget.strings.none
            : widget.strings.ringsIn(soonest.$2.difference(now)),
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: soonest == null
              ? colorScheme.onSurface.withValues(alpha: 0.55)
              : colorScheme.primary,
        ),
      ),
    );
  }
}

class _AlarmTile extends StatelessWidget {
  const _AlarmTile({
    required this.alarm,
    required this.strings,
    required this.onTap,
    required this.onToggle,
  });

  final ReveilAlarm alarm;
  final ReveilStrings strings;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final now = BreezeReveil.clock();
    final next = BreezeReveil.nextRing(alarm);
    final use24 = _use24(context);
    final time = strings.clock(alarm.hour, alarm.minute, use24: use24);
    final dim = alarm.enabled ? 1.0 : 0.45;
    final line = [
      strings.days(alarm.days),
      BreezeReveil.sourceLabel(alarm.source, strings),
    ].join(' · ');
    return Semantics(
      container: true,
      child: Material(
        color: colorScheme.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          time,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 38,
                            height: 1.05,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.5,
                            color: colorScheme.onSurface.withValues(alpha: dim),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        line,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.25,
                          color: colorScheme.onSurface.withValues(
                            alpha: 0.65 * dim + 0.1,
                          ),
                        ),
                      ),
                      if (next != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            strings.when(next, now, use24: use24),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  label: '$time, ${strings.on}',
                  child: Switch(value: alarm.enabled, onChanged: onToggle),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.strings, required this.onAdd});

  final ReveilStrings strings;
  final void Function(BuildContext anchor) onAdd;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 28),
      child: Column(
        children: [
          Icon(
            Icons.alarm_rounded,
            size: 44,
            color: colorScheme.primary.withValues(alpha: 0.9),
          ),
          const SizedBox(height: 12),
          Text(
            strings.none,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings.emptyBody,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.3,
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 18),
          Builder(
            builder: (button) => BreezePill(
              label: strings.add,
              icon: Icons.add_rounded,
              selected: true,
              onTap: () => onAdd(button),
            ),
          ),
        ],
      ),
    );
  }
}

/// What Android does not allow yet, each with its way out.
class _Warnings extends StatelessWidget {
  const _Warnings({required this.status, required this.strings});

  final ReveilStatus status;
  final ReveilStrings strings;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget row(String title, String body, IconData icon, String which) =>
        OngakuSettingsRow(
          title: title,
          icon: icon,
          description: body,
          onTap: () async {
            if (which == 'notifications') {
              final granted = await BreezeReveil.channel.requestNotifications();
              if (!granted) await BreezeReveil.channel.openSettings(which);
            } else {
              await BreezeReveil.channel.openSettings(which);
            }
            await BreezeReveil.refresh();
          },
          trailing: Text(
            strings.allow,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: colorScheme.primary,
            ),
          ),
        );
    final rows = [
      if (!status.exact)
        row(
          strings.exactOff,
          strings.exactOffBody,
          Icons.timer_off_outlined,
          'exact',
        ),
      if (!status.notifications)
        row(
          strings.notificationsOff,
          strings.notificationsOffBody,
          Icons.notifications_off_outlined,
          'notifications',
        ),
      if (status.notifications && !status.fullScreen)
        row(
          strings.fullScreenOff,
          strings.fullScreenOffBody,
          Icons.fullscreen_exit_rounded,
          'fullScreen',
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return OngakuSettingsGroup(
      title: '',
      tint: const Color(0xFFFF3B30),
      children: rows,
    );
  }
}

/// « Conseils de fiabilité »: what the alarm does by itself, and the one
/// thing Samsung phones may need.
Future<void> showReveilTips(BuildContext context) {
  final strings = ReveilStrings.of(context);
  return showOndeaGlassSheet<void>(
    context,
    width: 380,
    builder: (sheet) {
      final colorScheme = Theme.of(sheet).colorScheme;
      Widget tip(IconData icon, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  color: colorScheme.onSurface.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],
        ),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OndeaSheetTitle(strings.tips),
          tip(Icons.alarm_on_rounded, strings.tipsBody),
          tip(Icons.volume_up_rounded, strings.tipsVolume),
          tip(Icons.cloud_off_rounded, strings.tipsOffline),
          tip(Icons.battery_saver_rounded, strings.tipsBattery),
          const SizedBox(height: 10),
          if (BreezeReveil.channel.supported)
            Center(
              child: BreezePill(
                label: strings.appSettings,
                icon: Icons.open_in_new_rounded,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(BreezeReveil.channel.openSettings('app'));
                },
              ),
            ),
        ],
      );
    },
  );
}
