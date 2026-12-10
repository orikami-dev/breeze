/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: the two rows of Paramètres > Lecture > Paroles: « Paroles
/// flottantes » (with its text size once on) and « Paroles sur l'écran
/// verrouillé ».
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bulle/bulle_channel.dart';
import 'package:musify/ongaku/bulle/bulle_permission.dart';
import 'package:musify/ongaku/bulle/bulle_settings.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/bulle_strings.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// The Android side; a fake in tests.
BulleChannel breezeBulleChannel = const AndroidBulleChannel();

/// Completes when the user comes back from Android's settings page.
@visibleForTesting
Future<void> Function() breezeWaitForAppReturn = _waitForResume;

Future<void> _waitForResume() {
  final done = Completer<void>();
  late final AppLifecycleListener listener;
  listener = AppLifecycleListener(
    onResume: () {
      listener.dispose();
      if (!done.isCompleted) done.complete();
    },
  );
  return done.future;
}

List<String> breezeFloatingLyricsTerms(BuildContext context) {
  final strings = BulleStrings.of(context);
  return [
    strings.floatingTitle,
    strings.floatingDescription,
    strings.textSize,
    ...strings.terms,
  ];
}

List<String> breezeLockScreenLyricsTerms(BuildContext context) {
  final strings = BulleStrings.of(context);
  return [strings.lockTitle, strings.lockDescription, ...strings.terms];
}

/// The one sentence before Android's page. True: « Continuer ».
Future<bool> showBreezeOverlayExplanation(BuildContext context) async {
  final strings = BulleStrings.of(context);
  final go = await showOndeaDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        icon: Icon(Icons.lyrics_outlined, color: colorScheme.primary),
        title: Text(strings.permissionTitle),
        content: Text(strings.permissionBody, textAlign: TextAlign.center),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.permissionOpen),
          ),
        ],
      );
    },
  );
  return go ?? false;
}

Future<void> _toggleFloating(BuildContext context, bool on) async {
  if (!on) {
    breezeFloatingLyrics.value = false;
    return;
  }
  final strings = BulleStrings.of(context);
  final granted = await breezeEnableFloatingLyrics(
    setting: breezeFloatingLyrics,
    channel: breezeBulleChannel,
    explain: () => context.mounted
        ? showBreezeOverlayExplanation(context)
        : Future.value(false),
    waitForReturn: breezeWaitForAppReturn,
  );
  if (!granted && context.mounted) showToast(context, strings.permissionDenied);
}

String _sizeLabel(BulleStrings strings, String size) => switch (size) {
  'small' => strings.sizeSmall,
  'large' => strings.sizeLarge,
  _ => strings.sizeMedium,
};

/// « Paroles flottantes », and « Taille du texte » under it once on.
Widget breezeFloatingLyricsEntry(BuildContext context) =>
    const _FloatingLyricsRows();

class _FloatingLyricsRows extends StatelessWidget {
  const _FloatingLyricsRows();

  @override
  Widget build(BuildContext context) {
    final strings = BulleStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: breezeFloatingLyrics,
      builder: (context, on, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OngakuSettingsRow(
            title: strings.floatingTitle,
            description: strings.floatingDescription,
            icon: Icons.picture_in_picture_alt_rounded,
            onTap: () => unawaited(_toggleFloating(context, !on)),
            trailing: Switch(
              value: on,
              onChanged: (value) => unawaited(_toggleFloating(context, value)),
            ),
          ),
          if (on)
            ValueListenableBuilder<String>(
              valueListenable: breezeFloatingLyricsSize,
              builder: (context, size, _) => Builder(
                builder: (rowContext) => OngakuSettingsRow(
                  title: strings.textSize,
                  icon: Icons.format_size_rounded,
                  trailing: Text(
                    _sizeLabel(strings, size),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: 0.6),
                    ),
                  ),
                  onTap: () => unawaited(
                    showOndeaGlassSheet<void>(
                      rowContext,
                      anchor: rowContext,
                      builder: (_) => const BreezeBubbleSizeSheet(),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Petite, Moyenne, Grande.
class BreezeBubbleSizeSheet extends StatelessWidget {
  const BreezeBubbleSizeSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = BulleStrings.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(strings.textSize),
        ValueListenableBuilder<String>(
          valueListenable: breezeFloatingLyricsSize,
          builder: (context, current, _) => OndeaMenuList(
            children: [
              for (final size in breezeBubbleSizes)
                OndeaMenuRow(
                  key: ValueKey('breeze-bubble-size-$size'),
                  icon: null,
                  label: _sizeLabel(strings, size),
                  selected: size == current,
                  onTap: () => breezeFloatingLyricsSize.value = size,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// « Paroles sur l'écran verrouillé ».
Widget breezeLockScreenLyricsEntry(BuildContext context) {
  final strings = BulleStrings.of(context);
  return ValueListenableBuilder<bool>(
    valueListenable: breezeLockScreenLyrics,
    builder: (context, on, _) => OngakuSettingsRow(
      title: strings.lockTitle,
      description: strings.lockDescription,
      icon: Icons.screen_lock_portrait_rounded,
      onTap: () => breezeLockScreenLyrics.value = !on,
      trailing: Switch(
        value: on,
        onChanged: (value) => breezeLockScreenLyrics.value = value,
      ),
    ),
  );
}
