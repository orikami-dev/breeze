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

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/decouverte/travel_planner.dart';
import 'package:musify/ongaku/decouverte/travel_service.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/storage/storage_settings.dart'
    show ondeaDownloadCap;
import 'package:musify/ongaku/tv/tv_motion.dart' show BreezePageRoute;
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Path of Library > Mode voyage.
const breezeTravelPath = '/library/travel';

/// Opens « Mode voyage » over the current page (from Stockage).
void breezeOpenTravel(BuildContext context) =>
    Navigator.of(context)
        .push(BreezePageRoute<void>(builder: (_) => const BreezeTravelPage()));

const _tint = Color(0xFF30B0C7);

/// « Mode voyage »: the space to use (with the hours of music it holds at
/// the download quality), what will be downloaded group by group with
/// boxes to tick, the total against the space, then « Télécharger »
/// (Wi-Fi only unless allowed), the progress and « Arrêter »; after the
/// trip, « Retirer les titres du voyage ».
class BreezeTravelPage extends StatefulWidget {
  const BreezeTravelPage({super.key, this.loadGroups, this.loadUsedBytes});

  /// The groups ([BreezeTravel.groups] by default; a fake in tests).
  final Future<List<TravelGroup>> Function()? loadGroups;

  /// What downloads take now ([BreezeTravel.downloadsBytes] by default).
  final Future<int> Function()? loadUsedBytes;

  @override
  State<BreezeTravelPage> createState() => _BreezeTravelPageState();
}

class _BreezeTravelPageState extends State<BreezeTravelPage> {
  List<TravelGroup>? _groups;
  int _used = 0;
  final _enabled = <String>{
    TravelSource.liked.name,
    TravelSource.dailyMix.name,
    TravelSource.homeMixes.name,
    TravelSource.mostPlayed.name,
  };
  List<String> _removable = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final groups = await (widget.loadGroups ?? BreezeTravel.groups)();
    final used = await (widget.loadUsedBytes ?? BreezeTravel.downloadsBytes)();
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _used = used;
      _removable = BreezeTravel.removalPlan();
    });
  }

  ({int budget, bool capLower}) get _budget => travelEffectiveBudget(
    chosen: breezeTravelBudget.value,
    cap: ondeaDownloadCap.value,
    used: _used,
  );

  TravelPlan _plan() => planTravel(
    groups: _groups ?? const [],
    enabled: _enabled,
    isDownloaded: BreezeTravel.isDownloaded,
    budget: _budget.budget,
    quality: BreezeTravel.quality,
  );

  void _toggle(String key) => setState(() {
    if (!_enabled.remove(key)) _enabled.add(key);
  });

  Future<void> _remove() async {
    final strings = DecouverteStrings.of(context);
    final ids = BreezeTravel.removalPlan();
    if (ids.isEmpty) return;
    final ok = await showOndeaDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(strings.travelRemoveQuestion(ids.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.remove),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final removed = await BreezeTravel.removeTravelSongs();
    if (!mounted) return;
    showToast(context, strings.travelRemoved(removed));
    unawaited(_load());
  }

  String _groupTitle(DecouverteStrings strings, TravelGroup group) =>
      switch (group.source) {
        TravelSource.liked => strings.groupLiked,
        TravelSource.dailyMix => strings.groupDailyMix,
        TravelSource.homeMixes => strings.groupHomeMixes,
        TravelSource.mostPlayed => strings.groupMostPlayed,
        TravelSource.playlist => group.title,
      };

  IconData _groupIcon(TravelSource source) => switch (source) {
    TravelSource.liked => Icons.star_rounded,
    TravelSource.dailyMix => Icons.auto_awesome_rounded,
    TravelSource.homeMixes => Icons.queue_music_rounded,
    TravelSource.mostPlayed => Icons.trending_up_rounded,
    TravelSource.playlist => Icons.playlist_play_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final strings = DecouverteStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final groups = _groups;
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          breezeTravelBudget,
          breezeTravelMobileData,
          BreezeTravel.progress,
        ]),
        builder: (context, _) {
          final budget = _budget;
          final plan = _plan();
          final quality = BreezeTravel.quality;
          final progress = BreezeTravel.progress.value;
          final muted = colorScheme.onSurface.withValues(alpha: 0.6);
          return CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(title: strings.travel, showBack: true),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
                  child: Text(
                    strings.travelDescription,
                    style: TextStyle(color: muted, fontSize: 15),
                  ),
                ),
              ),
              // Space to use.
              SliverToBoxAdapter(
                child: OngakuSettingsGroup(
                  title: strings.travelSpace,
                  tint: _tint,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final choice in travelBudgetChoices)
                                ChoiceChip(
                                  key: ValueKey('breeze-travel-$choice'),
                                  label: Text(strings.size(choice)),
                                  selected: breezeTravelBudget.value == choice,
                                  onSelected: progress.running
                                      ? null
                                      : (_) =>
                                            breezeTravelBudget.value = choice,
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${strings.travelHours(travelHours(breezeTravelBudget.value, quality))}'
                            ' · ${strings.travelQuality(quality)}',
                            style: TextStyle(color: muted, fontSize: 14),
                          ),
                          if (budget.capLower) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 18,
                                  color: colorScheme.error,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    budget.budget <= 0
                                        ? strings.travelNoRoom
                                        : strings.travelCapLower(
                                            ondeaDownloadCap.value,
                                          ),
                                    style: TextStyle(
                                      color: colorScheme.error,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // What will be downloaded.
              SliverToBoxAdapter(
                child: OngakuSettingsGroup(
                  title: strings.travelPreview,
                  tint: _tint,
                  children: [
                    if (groups == null)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      for (final group in groups)
                        if (group.songs.isNotEmpty)
                          _groupRow(context, strings, group, plan, progress),
                    if (groups != null)
                      _TotalRow(
                        used: plan.bytes,
                        budget: budget.budget,
                        label: strings.travelTotal(plan.bytes, budget.budget),
                        detail: [
                          strings.songs(plan.songs.length),
                          if (plan.already > 0)
                            strings.travelAlready(plan.already),
                          if (plan.leftOut > 0)
                            strings.travelLeftOut(plan.leftOut),
                        ].join(' · '),
                      ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: OngakuSettingsGroup(
                  title: strings.download,
                  tint: _tint,
                  children: [
                    OngakuSettingsRow(
                      title: strings.travelAllowMobile,
                      description: strings.travelAllowMobileDescription,
                      icon: Icons.signal_cellular_alt_rounded,
                      onTap: () => breezeTravelMobileData.value =
                          !breezeTravelMobileData.value,
                      trailing: Switch(
                        value: breezeTravelMobileData.value,
                        onChanged: (v) => breezeTravelMobileData.value = v,
                      ),
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(margin, 20, margin, 0),
                  child: _actions(context, strings, plan, progress),
                ),
              ),
              if (_removable.isNotEmpty && !progress.running)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
                    child: Center(
                      child: TextButton.icon(
                        key: const ValueKey('breeze-travel-remove'),
                        onPressed: _remove,
                        icon: const Icon(Icons.luggage_outlined),
                        label: Text(strings.travelRemove),
                      ),
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
              const OndeaBottomInset(),
            ],
          );
        },
      ),
    );
  }

  Widget _groupRow(
    BuildContext context,
    DecouverteStrings strings,
    TravelGroup group,
    TravelPlan plan,
    TravelProgress progress,
  ) {
    final on = _enabled.contains(group.key);
    final info = plan.groups[group.key];
    final detail = !on || info == null
        ? strings.songs(group.songs.length)
        : [
            '${strings.songs(info.songs)} · ${strings.size(info.bytes)}',
            if (info.already > 0) strings.travelAlready(info.already),
          ].join(' · ');
    return OngakuSettingsRow(
      key: ValueKey('breeze-travel-group-${group.key}'),
      title: _groupTitle(strings, group),
      description: detail,
      icon: _groupIcon(group.source),
      onTap: progress.running ? null : () => _toggle(group.key),
      trailing: Checkbox(
        value: on,
        onChanged: progress.running ? null : (_) => _toggle(group.key),
      ),
    );
  }

  Widget _actions(
    BuildContext context,
    DecouverteStrings strings,
    TravelPlan plan,
    TravelProgress progress,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    if (progress.running) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            progress.waitingWifi
                ? strings.travelWaitingWifi
                : strings.travelProgress(
                    progress.done + progress.failed,
                    progress.total,
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: progress.total == 0
                ? null
                : (progress.done + progress.failed) / progress.total,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            key: const ValueKey('breeze-travel-cancel'),
            onPressed: BreezeTravel.cancel,
            child: Text(strings.travelCancel),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (progress.finished)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              progress.cancelled ? strings.travelCancelled : strings.travelDone,
              textAlign: TextAlign.center,
              style: TextStyle(color: muted),
            ),
          ),
        FilledButton.icon(
          key: const ValueKey('breeze-travel-download'),
          onPressed: plan.isEmpty || _groups == null
              ? null
              : () async {
                  await BreezeTravel.run(plan);
                  if (mounted) unawaited(_load());
                },
          icon: const Icon(Icons.download_rounded),
          label: Text(plan.isEmpty ? strings.travelNothing : strings.download),
        ),
      ],
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.used,
    required this.budget,
    required this.label,
    required this.detail,
  });

  final int used;
  final int budget;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            key: const ValueKey('breeze-travel-total'),
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: budget <= 0 ? 0 : (used / budget).clamp(0.0, 1.0),
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: TextStyle(
              color: colorScheme.onSurface.withValues(alpha: 0.6),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
