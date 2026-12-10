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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/invite/guest_session.dart';
import 'package:musify/ongaku/l10n/invite_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.5 « Mode invité »: the chip shown while it is on, the sheet
/// that starts and ends it, and the one settings row (Paramètres >
/// Lecture). The chip and the « Vous » page row are shortcuts to the same
/// switch ([OndeaGuestMode]).

/// « Invité », discreet but always there while guest mode is on (Home's
/// title and the player). Nothing while it is off. [onArtwork]: on the
/// player's artwork background (white glass).
class BreezeGuestChip extends StatelessWidget {
  const BreezeGuestChip({
    super.key,
    this.onArtwork = false,
    this.margin = EdgeInsets.zero,
  });

  final bool onArtwork;

  /// Room around the chip, only while it shows.
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: OndeaGuestMode.active,
      builder: (context, on, _) {
        if (!on) return const SizedBox.shrink();
        final strings = InviteStrings.of(context);
        final colorScheme = Theme.of(context).colorScheme;
        final fill = onArtwork
            ? Colors.white.withValues(alpha: 0.18)
            : colorScheme.primary.withValues(alpha: 0.14);
        final ink = onArtwork ? Colors.white : colorScheme.primary;
        return Padding(
          padding: margin,
          child: RepaintBoundary(
            child: Semantics(
              button: true,
              label: strings.title,
              excludeSemantics: true,
              child: Material(
                key: const ValueKey('breeze-guest-chip'),
                color: fill,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: ink.withValues(alpha: 0.28),
                    width: 0.8,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick().ignore();
                    unawaited(showBreezeGuestSheet(context));
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          FluentIcons.person_available_24_regular,
                          size: 15,
                          color: ink,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          strings.chip,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

String _time(BuildContext context, DateTime at) {
  final locale = Localizations.maybeLocaleOf(context)?.toString();
  try {
    return DateFormat.Hm(locale).format(at);
  } catch (_) {
    return DateFormat.Hm('en').format(at);
  }
}

/// The sheet: one sentence, then « Quitter le mode invité » while it is
/// on, or the length and « Activer le mode invité » while it is off.
Future<void> showBreezeGuestSheet(
  BuildContext context, {
  BuildContext? anchor,
}) => showOndeaGlassSheet<void>(
  context,
  anchor: anchor,
  builder: (sheet) => const _GuestSheet(),
);

class _GuestSheet extends StatelessWidget {
  const _GuestSheet();

  @override
  Widget build(BuildContext context) {
    final strings = InviteStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: colorScheme.primary,
      foregroundColor: colorScheme.onPrimary,
      minimumSize: const Size.fromHeight(48),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: OndeaGuestMode.active,
      builder: (context, on, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OndeaSheetTitle(strings.title),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              strings.sentence,
              style: TextStyle(
                fontSize: 15,
                height: 1.35,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 14),
            child: Text(
              strings.explicit,
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
          if (on) ...[
            ValueListenableBuilder<DateTime?>(
              valueListenable: BreezeGuestSession.until,
              builder: (context, until, _) => Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 14),
                child: Row(
                  children: [
                    Icon(
                      FluentIcons.clock_24_regular,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        until == null
                            ? strings.untilStop
                            : strings.untilTime(_time(context, until)),
                        style: TextStyle(
                          fontSize: 14,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            FilledButton(
              key: const ValueKey('breeze-guest-leave'),
              style: buttonStyle,
              onPressed: () async {
                Navigator.of(context).pop();
                await BreezeGuestSession.exit();
              },
              child: Text(strings.leave, textAlign: TextAlign.center),
            ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(
                strings.length,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ),
            ValueListenableBuilder<GuestLength>(
              valueListenable: BreezeGuestSession.length,
              builder: (context, chosen, _) => OndeaChipGrid(
                minChipWidth: 88,
                children: [
                  for (final l in GuestLength.values)
                    OndeaActionChip(
                      key: ValueKey('breeze-guest-${l.name}'),
                      icon: l == GuestLength.untilStop
                          ? FluentIcons.power_24_regular
                          : FluentIcons.timer_24_regular,
                      label: strings.lengthLabel(l),
                      selected: l == chosen,
                      onTap: () => BreezeGuestSession.setLength(l),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const ValueKey('breeze-guest-start'),
              style: buttonStyle,
              onPressed: () async {
                Navigator.of(context).pop();
                await BreezeGuestSession.enter();
              },
              child: Text(strings.start, textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}

/// Words the settings search finds the row by.
List<String> breezeGuestSettingsTerms(BuildContext context) {
  final strings = InviteStrings.of(context);
  return [strings.title, strings.description, ...strings.terms];
}

/// « Mode invité », the one settings row (Paramètres > Lecture): opens
/// the sheet; says when it ends while it is on.
Widget breezeGuestSettingsEntry(BuildContext context) =>
    const _GuestSettingsRow();

class _GuestSettingsRow extends StatelessWidget {
  const _GuestSettingsRow();

  @override
  Widget build(BuildContext context) {
    final strings = InviteStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        OndeaGuestMode.active,
        BreezeGuestSession.until,
      ]),
      builder: (context, _) {
        final on = OndeaGuestMode.active.value;
        final until = BreezeGuestSession.until.value;
        return Builder(
          builder: (anchor) => OngakuSettingsRow(
            key: const ValueKey('breeze-guest-row'),
            title: strings.title,
            icon: FluentIcons.person_available_24_regular,
            description: !on
                ? strings.description
                : until == null
                ? strings.untilStop
                : strings.untilTime(_time(context, until)),
            onTap: () => showBreezeGuestSheet(context, anchor: anchor),
            trailing: Switch(
              value: on,
              onChanged: (value) => value
                  ? showBreezeGuestSheet(context, anchor: anchor)
                  : BreezeGuestSession.exit(),
            ),
          ),
        );
      },
    );
  }
}

/// Tells that an action about the owner's tastes (« Ne plus proposer »,
/// « Moins comme ça », hide an artist) waits for the end of guest mode.
/// True when it was refused.
bool breezeGuestRefuses(BuildContext context) {
  if (!OndeaGuestMode.isGuest) return false;
  showToast(context, InviteStrings.of(context).refused);
  return true;
}
