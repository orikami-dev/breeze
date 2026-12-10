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
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/reglages_strings.dart';
import 'package:musify/ongaku/l10n/stockage_strings.dart';
import 'package:musify/ongaku/storage/quality_settings.dart';
import 'package:musify/ongaku/storage/storage_breakdown.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart';

// Breeze 2.3: the live values on the category cards of the Settings root
// (the theme in use, the space used, the listening quality...).

/// « Système », « Clair » or « Sombre ».
String ondeaThemeModeName(BuildContext context) {
  final l10n = context.l10n!;
  return switch (themeMode) {
    ThemeMode.light => l10n.themeModeLight,
    ThemeMode.dark => l10n.themeModeDark,
    ThemeMode.system => l10n.themeModeSystem,
  };
}

Widget _show(String text) =>
    Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);

/// The value shown on the card of the category [sectionId] (in the card's
/// text style), or null.
Widget? ondeaSettingsCardValue(BuildContext context, String sectionId) {
  const show = _show;
  final strings = ReglagesStrings.of(context);
  return switch (sectionId) {
    'playback' => ValueListenableBuilder<bool>(
      valueListenable: playNextSongAutomatically,
      builder: (context, on, _) =>
          show(on ? strings.autoplayOn : strings.autoplayOff),
    ),
    'sound' => ValueListenableBuilder<String>(
      valueListenable: audioQualitySetting,
      builder: (context, quality, _) =>
          show(strings.quality(ondeaQualityName(context, quality))),
    ),
    'storage' => const _StorageUsed(),
    'appearance' => ValueListenableBuilder<OngakuPalette>(
      valueListenable: ongakuPalette,
      builder: (context, palette, _) =>
          show('${palette.label} · ${ondeaThemeModeName(context)}'),
    ),
    'sources' => ValueListenableBuilder<bool>(
      valueListenable: offlineMode,
      builder: (context, offline, _) =>
          show(offline ? strings.offline : strings.online),
    ),
    'about' => show(strings.version(ongakuVersion)),
    _ => null,
  };
}

/// « 1,2 Go utilisés », once the space is measured.
class _StorageUsed extends StatefulWidget {
  const _StorageUsed();

  @override
  State<_StorageUsed> createState() => _StorageUsedState();
}

class _StorageUsedState extends State<_StorageUsed> {
  @override
  void initState() {
    super.initState();
    if (OndeaStorage.instance.breakdown.value == null) {
      unawaited(OndeaStorage.instance.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StorageBreakdown?>(
      valueListenable: OndeaStorage.instance.breakdown,
      builder: (context, breakdown, _) => breakdown == null
          ? const SizedBox.shrink()
          : _show(
              ReglagesStrings.of(context)
                  .used(StockageStrings.of(context).size(breakdown.used)),
            ),
    );
  }
}
