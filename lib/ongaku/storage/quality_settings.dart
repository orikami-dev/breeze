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
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/l10n/optimiser_strings.dart';
import 'package:musify/ongaku/l10n/reglages_strings.dart';
import 'package:musify/ongaku/l10n/stockage_strings.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';

// Breeze 2.3: the listening quality has one home, Settings > Son >
// Qualité (it used to be in Son as Musify's « Qualité audio » and again on
// the Stockage page as « Qualité en Wi-Fi », the same setting). The
// download quality stays on the Stockage page.

/// The name of a quality, « Comme en Wi-Fi » for null.
String ondeaQualityName(BuildContext context, String? quality) =>
    switch (quality) {
      economyQuality => OptimiserStrings.of(context).economy,
      'low' => context.l10n?.audioQualityLow ?? 'Low',
      'medium' => context.l10n?.audioQualityMedium ?? 'Medium',
      'high' => context.l10n?.audioQualityHigh ?? 'High',
      _ => StockageStrings.of(context).sameAsWifi,
    };

IconData ondeaQualityIcon(String? quality) => switch (quality) {
  economyQuality => Icons.eco_rounded,
  'low' => Icons.volume_mute_rounded,
  'medium' => Icons.volume_down_rounded,
  'high' => Icons.volume_up_rounded,
  _ => Icons.wifi_rounded,
};

/// The value of a row, dimmed, before its chevron.
class OndeaSettingValue extends StatelessWidget {
  const OndeaSettingValue(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Row(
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
              color: onSurface.withValues(alpha: 0.5),
            ),
          ),
        ),
        Icon(
          Icons.chevron_right_rounded,
          size: 22,
          color: onSurface.withValues(alpha: 0.3),
        ),
      ],
    );
  }
}

/// A sheet with one line per value, the current one ticked.
void ondeaPickSetting<T>(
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

/// Settings > Son > Qualité: Wi-Fi quality, mobile data quality, « Économiser
/// les données ».
List<OndeaSettingsItem> ondeaQualitySettingsItems(BuildContext context) {
  final strings = StockageStrings.of(context);
  final group = ReglagesStrings.of(context).groupQuality;
  return [
    OndeaSettingsItem(
      id: 'qualityWifi',
      group: group,
      terms: [
        strings.qualityWifi,
        context.l10n?.audioQuality,
        'qualité',
        'quality',
        'débit',
        'wi-fi',
      ],
      builder: (context) => const _WifiQualityRow(),
    ),
    OndeaSettingsItem(
      id: 'qualityMobile',
      group: group,
      terms: [strings.qualityMobile, 'qualité', 'quality', '4G', '5G'],
      builder: (context) => const _MobileQualityRow(),
    ),
    OndeaSettingsItem(
      id: 'dataSaver',
      group: group,
      terms: [
        strings.dataSaver,
        strings.dataSaverDescription,
        'données',
        'data',
        'forfait',
      ],
      builder: (context) => const _DataSaverRow(),
    ),
  ];
}

class _WifiQualityRow extends StatelessWidget {
  const _WifiQualityRow();

  @override
  Widget build(BuildContext context) {
    final strings = StockageStrings.of(context);
    return ValueListenableBuilder<String>(
      valueListenable: audioQualitySetting,
      builder: (context, quality, _) => OngakuSettingsRow(
        title: strings.qualityWifi,
        icon: Icons.wifi_rounded,
        trailing: OndeaSettingValue(ondeaQualityName(context, quality)),
        onTap: () => ondeaPickSetting<String?>(
          context,
          values: audioQualities,
          selected: quality,
          label: (q) => ondeaQualityName(context, q),
          icon: ondeaQualityIcon,
          onSelected: (q) {
            if (q == null) return;
            // Musify's own setting: the Wi-Fi quality.
            unawaited(addOrUpdateData<String>('settings', 'audioQuality', q));
            audioQualitySetting.value = q;
          },
        ),
      ),
    );
  }
}

class _MobileQualityRow extends StatelessWidget {
  const _MobileQualityRow();

  @override
  Widget build(BuildContext context) {
    final strings = StockageStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([ondeaMobileQuality, audioQualitySetting]),
      builder: (context, _) => OngakuSettingsRow(
        title: strings.qualityMobile,
        icon: Icons.signal_cellular_alt_2_bar_rounded,
        trailing: OndeaSettingValue(
          ondeaQualityName(context, ondeaMobileQuality.value),
        ),
        onTap: () => ondeaPickSetting<String?>(
          context,
          values: const [null, ...audioQualities],
          selected: ondeaMobileQuality.value,
          label: (q) => ondeaQualityName(context, q),
          icon: ondeaQualityIcon,
          onSelected: (q) => ondeaMobileQuality.value = q,
        ),
      ),
    );
  }
}

class _DataSaverRow extends StatelessWidget {
  const _DataSaverRow();

  @override
  Widget build(BuildContext context) {
    final strings = StockageStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([ondeaDataSaver, ondeaNetwork]),
      builder: (context, _) {
        final network = ondeaNetwork.value == null
            ? ''
            : '\n${ondeaOnMeteredNetwork ? strings.onMobileData : strings.onWifi}';
        return OngakuSettingsRow(
          title: strings.dataSaver,
          icon: Icons.signal_cellular_alt_rounded,
          description: '${strings.dataSaverDescription}$network',
          trailing: Switch(
            value: ondeaDataSaver.value,
            onChanged: (v) => ondeaDataSaver.value = v,
          ),
        );
      },
    );
  }
}
