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

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/decouverte/travel_page.dart'
    show breezeOpenTravel;
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/l10n/optimiser_strings.dart';
import 'package:musify/ongaku/l10n/stockage_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/storage/download_location.dart';
import 'package:musify/ongaku/storage/optimiser/optimiser_section.dart';
import 'package:musify/ongaku/storage/storage_breakdown.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of the Stockage page, under Settings.
const ondeaStoragePath = '/settings/storage';

/// Routes to add under the settings route (next to `ongakuSoundRoutes`).
List<GoRoute> ondeaStorageRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'storage',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaStoragePage(), state: state),
  ),
];

/// The Stockage row for the settings page: opens [OndeaStoragePage] and
/// shows the space used once measured.
Widget ondeaStorageSettingsEntry(
  BuildContext context, {
  BorderRadius borderRadius = BorderRadius.zero,
}) => _StorageEntry(borderRadius: borderRadius);

class _StorageEntry extends StatefulWidget {
  const _StorageEntry({required this.borderRadius});

  final BorderRadius borderRadius;

  @override
  State<_StorageEntry> createState() => _StorageEntryState();
}

class _StorageEntryState extends State<_StorageEntry> {
  @override
  void initState() {
    super.initState();
    if (OndeaStorage.instance.breakdown.value == null) {
      unawaited(OndeaStorage.instance.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = StockageStrings.of(context);
    return ValueListenableBuilder<StorageBreakdown?>(
      valueListenable: OndeaStorage.instance.breakdown,
      builder: (context, breakdown, _) => OngakuSettingsRow(
        title: strings.title,
        icon: Icons.sd_storage_rounded,
        borderRadius: widget.borderRadius,
        description: breakdown == null
            ? strings.entryDescription
            : '${strings.size(breakdown.used)} · ${strings.entryDescription}',
        onTap: () => context.push(ondeaStoragePath),
      ),
    );
  }
}

/// Colour of each category in the bar and the legend.
Color storageCategoryColor(StorageCategory category) => switch (category) {
  StorageCategory.listenCache => const Color(0xFF0A84FF),
  StorageCategory.downloads => const Color(0xFFFF375F),
  StorageCategory.artwork => const Color(0xFFFF9F0A),
  StorageCategory.lyrics => const Color(0xFFBF5AF2),
  StorageCategory.other => const Color(0xFF8E8E93),
};

IconData _categoryIcon(StorageCategory category) => switch (category) {
  StorageCategory.listenCache => Icons.headphones_rounded,
  StorageCategory.downloads => Icons.download_done_rounded,
  StorageCategory.artwork => Icons.image_rounded,
  StorageCategory.lyrics => Icons.lyrics_rounded,
  StorageCategory.other => Icons.more_horiz_rounded,
};

/// Settings > Stockage: what Ondéa keeps on the phone, category by
/// category, each with its "Vider" button; the cache size, the data saver
/// and qualities, where downloads go, smart downloads, clip covers.
class OndeaStoragePage extends StatefulWidget {
  const OndeaStoragePage({super.key});

  @override
  State<OndeaStoragePage> createState() => _OndeaStoragePageState();
}

class _OndeaStoragePageState extends State<OndeaStoragePage> {
  final _storage = OndeaStorage.instance;
  StorageCategory? _clearing;
  List<DownloadVolume> _volumes = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_storage.refresh());
    unawaited(
      downloadVolumes().then((volumes) {
        if (mounted) setState(() => _volumes = volumes);
      }),
    );
  }

  Future<void> _clear(StorageCategory category) async {
    final strings = StockageStrings.of(context);
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => ConfirmationDialog(
        confirmationMessage: strings.clearQuestion(
          category,
          songs: userOfflineSongs.value.length,
        ),
        submitMessage: strings.clear,
        isDangerous: category == StorageCategory.downloads,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onSubmit: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = category);
    final before = _storage.breakdown.value?[category] ?? 0;
    final ok = await _storage.clear(category);
    final after = (await _storage.refresh())[category];
    if (!mounted) return;
    setState(() => _clearing = null);
    // One message, replacing any on screen.
    final freed = math.max(0, before - after);
    showToast(
      context,
      !ok
          ? strings.clearFailed
          : freed > 0
          ? strings.freed(freed)
          : strings.nothingToClear,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = StockageStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          ...ondeaStorageSettings,
          audioQualitySetting,
          ondeaNetwork,
          _storage.breakdown,
          if (_storage.tracker != null) _storage.tracker!.pending,
        ]),
        builder: (context, _) => CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(title: strings.title, showBack: true),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _UsageCard(
                          breakdown: _storage.breakdown.value,
                          clearing: _clearing,
                          onClear: _clearing == null ? _clear : null,
                        ),
                        const SizedBox(height: 26),
                        _cacheGroup(context, strings),
                        _dataGroup(context, strings),
                        _downloadsGroup(context, strings),
                        // Breeze 2.2: « Optimiser ».
                        const OndeaOptimiserGroup(),
                        _artworkGroup(strings),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
            const SliverMiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }

  Widget _value(BuildContext context, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.end,
          style: TextStyle(
            fontSize: 15,
            color: Theme.of(context).colorScheme.onSurface
                .withValues(alpha: 0.5),
          ),
        ),
      ),
      Icon(
        Icons.chevron_right_rounded,
        size: 22,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3),
      ),
    ],
  );

  Widget _cacheGroup(BuildContext context, StockageStrings strings) =>
      OngakuSettingsGroup(
        title: strings.groupCache,
        tint: storageCategoryColor(StorageCategory.listenCache),
        children: [
          OngakuSettingsRow(
            title: strings.cacheMax,
            icon: Icons.data_usage_rounded,
            description: strings.cacheDescription,
            trailing: _value(context, strings.size(ondeaCacheMaxBytes.value)),
            onTap: () => _pick<int>(
              context,
              values: cacheSizeChoices,
              selected: ondeaCacheMaxBytes.value,
              label: strings.size,
              icon: (_) => Icons.data_usage_rounded,
              onSelected: (v) => ondeaCacheMaxBytes.value = v,
            ),
          ),
        ],
      );

  String _qualityName(BuildContext context, String? quality) =>
      switch (quality) {
        economyQuality => OptimiserStrings.of(context).economy,
        'low' => context.l10n!.audioQualityLow,
        'medium' => context.l10n!.audioQualityMedium,
        'high' => context.l10n!.audioQualityHigh,
        _ => StockageStrings.of(context).sameAsWifi,
      };

  IconData _qualityIcon(String? quality) => switch (quality) {
    economyQuality => Icons.eco_rounded,
    'low' => Icons.volume_mute_rounded,
    'medium' => Icons.volume_down_rounded,
    'high' => Icons.volume_up_rounded,
    _ => Icons.wifi_rounded,
  };

  Widget _dataGroup(BuildContext context, StockageStrings strings) {
    final metered = ondeaOnMeteredNetwork;
    final network = ondeaNetwork.value == null
        ? ''
        : '\n${metered ? strings.onMobileData : strings.onWifi}';
    return OngakuSettingsGroup(
      title: strings.groupData,
      tint: const Color(0xFF34C759),
      children: [
        OngakuSettingsRow(
          title: strings.dataSaver,
          icon: Icons.signal_cellular_alt_rounded,
          description: '${strings.dataSaverDescription}$network',
          trailing: Switch(
            value: ondeaDataSaver.value,
            onChanged: (v) => ondeaDataSaver.value = v,
          ),
        ),
        OngakuSettingsRow(
          title: strings.qualityWifi,
          icon: Icons.wifi_rounded,
          trailing: _value(
            context,
            _qualityName(context, audioQualitySetting.value),
          ),
          onTap: () => _pick<String?>(
            context,
            values: audioQualities,
            selected: audioQualitySetting.value,
            label: (q) => _qualityName(context, q),
            icon: _qualityIcon,
            onSelected: (q) {
              if (q == null) return;
              // Musify's own setting: the Wi-Fi quality.
              unawaited(addOrUpdateData<String>('settings', 'audioQuality', q));
              audioQualitySetting.value = q;
            },
          ),
        ),
        OngakuSettingsRow(
          title: strings.qualityMobile,
          icon: Icons.signal_cellular_alt_2_bar_rounded,
          trailing: _value(
            context,
            _qualityName(context, ondeaMobileQuality.value),
          ),
          onTap: () => _pick<String?>(
            context,
            values: const [null, ...audioQualities],
            selected: ondeaMobileQuality.value,
            label: (q) => _qualityName(context, q),
            icon: _qualityIcon,
            onSelected: (q) => ondeaMobileQuality.value = q,
          ),
        ),
      ],
    );
  }

  Widget _downloadsGroup(BuildContext context, StockageStrings strings) {
    final root = ondeaDownloadsRoot();
    final onCard = _volumes.any((v) => v.removable && v.root == root);
    final waiting = _storage.tracker?.pending.value ?? 0;
    return OngakuSettingsGroup(
      title: strings.groupDownloads,
      tint: storageCategoryColor(StorageCategory.downloads),
      children: [
        if (_volumes.length > 1 || onCard)
          OngakuSettingsRow(
            title: strings.location,
            icon: Icons.sd_card_rounded,
            trailing: _value(
              context,
              onCard ? strings.sdCard : strings.internalStorage,
            ),
            onTap: () => _pickLocation(context, root),
          ),
        OngakuSettingsRow(
          title: strings.qualityDownload,
          icon: Icons.download_rounded,
          trailing: _value(
            context,
            _qualityName(context, ondeaDownloadQuality.value),
          ),
          // Breeze 2.2: « Économe » too, each with its size per hour.
          onTap: () => _pick<String?>(
            context,
            values: [
              null,
              ...downloadQualityChoices(ondeaDownloadQuality.value),
            ],
            selected: ondeaDownloadQuality.value,
            label: (q) =>
                '${_qualityName(context, q)} · '
                '${qualityPerHour(OptimiserStrings.of(context), q ?? audioQualitySetting.value)}',
            icon: _qualityIcon,
            onSelected: (q) => ondeaDownloadQuality.value = q,
          ),
        ),
        OngakuSettingsRow(
          title: strings.smartDownloads,
          icon: Icons.auto_awesome_rounded,
          description: strings.smartDownloadsDescription,
          trailing: Switch(
            value: ondeaSmartDownloads.value,
            onChanged: (v) => ondeaSmartDownloads.value = v,
          ),
        ),
        // Breeze 2.3: Mode voyage.
        OngakuSettingsRow(
          key: const ValueKey('breeze-travel-entry'),
          title: DecouverteStrings.of(context).travel,
          description: DecouverteStrings.of(context).travelDescription,
          icon: Icons.luggage_rounded,
          onTap: () => breezeOpenTravel(context),
        ),
        if (waiting > 0)
          OngakuSettingsRow(
            title: strings.waiting(waiting),
            icon: Icons.hourglass_bottom_rounded,
          ),
      ],
    );
  }

  Widget _artworkGroup(StockageStrings strings) => OngakuSettingsGroup(
    title: strings.groupArtwork,
    tint: storageCategoryColor(StorageCategory.artwork),
    children: [
      OngakuSettingsRow(
        title: strings.clipCovers,
        icon: Icons.album_rounded,
        description: strings.clipCoversDescription,
        trailing: Switch(
          value: ondeaClipCovers.value,
          onChanged: (v) => ondeaClipCovers.value = v,
        ),
      ),
    ],
  );

  void _pick<T>(
    BuildContext context, {
    required List<T> values,
    required T selected,
    required String Function(T value) label,
    required IconData Function(T value) icon,
    required void Function(T value) onSelected,
  }) {
    showCustomBottomSheet(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final value in values)
            BottomSheetBar(
              label(value),
              () {
                onSelected(value);
                ongakuClosePicker(context);
              },
              value == selected,
              icon: icon(value),
            ),
        ],
      ),
    );
  }

  Future<void> _pickLocation(BuildContext context, String current) async {
    final strings = StockageStrings.of(context);
    final spaces = {
      for (final volume in _volumes)
        volume.root: await volumeSpace(
          volume.removable
              ? volume.root.replaceFirst(RegExp(r'/Breeze$'), '')
              : volume.root,
        ),
    };
    if (!context.mounted) return;
    String name(DownloadVolume volume) {
      final base = volume.removable ? strings.sdCard : strings.internalStorage;
      final space = spaces[volume.root];
      return space == null ? base : '$base · ${strings.size(space.free)}';
    }

    _pick<DownloadVolume>(
      context,
      values: _volumes,
      selected: _volumes.firstWhere(
        (v) => v.root == current,
        orElse: () => _volumes.first,
      ),
      label: name,
      icon: (v) =>
          v.removable ? Icons.sd_card_rounded : Icons.smartphone_rounded,
      onSelected: (volume) {
        if (volume.root != current) unawaited(_move(volume, name(volume)));
      },
    );
  }

  Future<void> _move(DownloadVolume volume, String place) async {
    final strings = StockageStrings.of(context);
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => ConfirmationDialog(
        confirmationMessage: strings.moveQuestion(place),
        submitMessage: strings.move,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onSubmit: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    if (confirmed != true || !mounted) return;

    final progress = ValueNotifier<double?>(null);
    unawaited(
      showOndeaDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text(strings.moving),
            content: ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, value, _) => ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: value, minHeight: 6),
              ),
            ),
          ),
        ),
      ),
    );
    final result = await moveDownloads(
      volume.root,
      onProgress: (done, total) =>
          progress.value = total == 0 ? null : done / total,
    );
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    progress.dispose();
    showToast(context, switch (result.problem) {
      MoveProblem.busy => strings.moveBusy,
      MoveProblem.notEnoughSpace => strings.moveNoSpace,
      MoveProblem.failed => strings.moveFailed,
      null =>
        result.failed > 0
            ? strings.moveSomeFailed(result.failed)
            : strings.moved(result.moved),
    });
    setState(() {});
  }
}

/// The card at the top: space used, the coloured bar, one legend row per
/// category with its size and "Vider" button, the phone's free space.
class _UsageCard extends StatelessWidget {
  const _UsageCard({
    required this.breakdown,
    required this.clearing,
    required this.onClear,
  });

  final StorageBreakdown? breakdown;
  final StorageCategory? clearing;
  final void Function(StorageCategory category)? onClear;

  @override
  Widget build(BuildContext context) {
    final strings = StockageStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final data = breakdown;
    final faint = colorScheme.onSurface.withValues(alpha: 0.55);

    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.usedByApp.toUpperCase(),
                style: TextStyle(
                  color: faint,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: OngakuMotion.medium,
                child: Text(
                  data == null ? strings.measuring : strings.size(data.used),
                  key: ValueKey(data?.used),
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              StorageBar(breakdown: data),
              if (data?.freeBytes != null && data?.totalBytes != null) ...[
                const SizedBox(height: 10),
                Text(
                  strings.freeOf(data!.freeBytes!, data.totalBytes!),
                  style: TextStyle(fontSize: 13, color: faint),
                ),
              ],
              const SizedBox(height: 8),
              for (final category in StorageCategory.values)
                _LegendRow(
                  category: category,
                  bytes: data?[category],
                  busy: clearing == category,
                  onClear: onClear == null || (data?[category] ?? 0) == 0
                      ? null
                      : () => onClear!(category),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The coloured bar: one segment per category, in proportion to its size,
/// moving smoothly when sizes change.
class StorageBar extends StatelessWidget {
  const StorageBar({super.key, required this.breakdown, this.height = 14});

  final StorageBreakdown? breakdown;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final data = breakdown;
    final strings = StockageStrings.of(context);
    final label = data == null
        ? strings.measuring
        : [
            for (final c in StorageCategory.values)
              '${strings.category(c)} ${strings.size(data[c])}',
          ].join(', ');
    return Semantics(
      label: label,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: ColoredBox(
            color: colorScheme.onSurface.withValues(alpha: 0.08),
            child: data == null || data.used == 0
                ? const SizedBox.expand()
                : LayoutBuilder(
                    builder: (context, constraints) => Row(
                      children: [
                        for (final category in StorageCategory.values)
                          if (data[category] > 0)
                            AnimatedContainer(
                              duration: OngakuMotion.slow,
                              curve: OngakuMotion.curve,
                              width: math.max(
                                3,
                                constraints.maxWidth * data.fraction(category),
                              ),
                              decoration: BoxDecoration(
                                color: storageCategoryColor(category),
                                border: Border(
                                  right: BorderSide(
                                    color: colorScheme.surfaceContainerLow,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.category,
    required this.bytes,
    required this.busy,
    required this.onClear,
  });

  final StorageCategory category;
  final int? bytes;
  final bool busy;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final strings = StockageStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final color = storageCategoryColor(category);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: ShapeDecoration(
              color: color,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            child: Icon(_categoryIcon(category), size: 15, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              strings.category(category),
              style: TextStyle(fontSize: 15.5, color: colorScheme.onSurface),
            ),
          ),
          Text(
            bytes == null ? '–' : strings.size(bytes!),
            style: TextStyle(
              fontSize: 14.5,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 76,
            child: AnimatedSwitcher(
              duration: OngakuMotion.quick,
              child: busy
                  ? const Center(
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : TextButton(
                      // Nothing to empty: no question asked for nothing.
                      onPressed: bytes == 0 ? null : onClear,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(48, 36),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        strings.clear,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
