/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: the small parts of « Appareils audio » shared by its pages:
/// the Settings row, a device's icon, the proposal sheet and the chip of
/// the equalizer page.
library;

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/autoeq_client.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';
import 'package:musify/ongaku/casque/autoeq_library.dart';
import 'package:musify/ongaku/casque/casque_binding.dart';
import 'package:musify/ongaku/casque/casque_store.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/casque_strings.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

/// Settings > Son > Appareils audio.
const breezeAudioDevicesPath = '/settings/audio/devices';

/// The page of one device.
String breezeAudioDevicePath(String id) => Uri(
  path: '$breezeAudioDevicesPath/device',
  queryParameters: {'id': id},
).toString();

/// The model picker of one device.
String breezeAutoEqPickerPath(String id) => Uri(
  path: '$breezeAudioDevicesPath/model',
  queryParameters: {'id': id},
).toString();

IconData casqueKindIcon(CasqueKind kind) => switch (kind) {
  CasqueKind.headphones => Icons.headphones_rounded,
  CasqueKind.earbuds => Icons.earbuds_rounded,
  CasqueKind.speaker => Icons.speaker_rounded,
  CasqueKind.car => Icons.directions_car_rounded,
};

/// The one row of Settings > Son: « Appareils audio ». Says when a profile
/// is proposed for the connected headphones.
OndeaSettingsItem breezeAudioDevicesItem(BuildContext context) {
  final strings = CasqueStrings.of(context);
  return OndeaSettingsItem(
    id: 'audioDevices',
    group: strings.group,
    terms: [
      strings.title,
      strings.rowDescription,
      strings.pauseTitle,
      strings.resumeTitle,
      strings.groupConnect,
      strings.autoEq,
      ...strings.terms,
    ],
    builder: (context) => ListenableBuilder(
      listenable: Listenable.merge([
        BreezeCasque.proposals,
        OngakuSoundEngine.route,
        casqueDevices,
      ]),
      builder: (context, _) {
        final strings = CasqueStrings.of(context);
        final device = casqueDevices.value[OngakuSoundEngine.route.value.id];
        final proposed =
            device != null && BreezeCasque.proposals.value[device.id] != null;
        return OngakuSettingsRow(
          title: strings.title,
          icon: Icons.headphones_rounded,
          description: proposed
              ? strings.proposedFor(
                  strings.deviceName(device.type, device.name),
                )
              : strings.rowDescription,
          onTap: () => context.push(breezeAudioDevicesPath),
        );
      },
    ),
  );
}

/// Fetches the profile of [entry] and gives it to the device [id]. Shows
/// what happened; true when the profile is on.
Future<bool> breezeApplyModel(
  BuildContext context,
  String id,
  AutoEqEntry entry,
) async {
  final strings = CasqueStrings.of(context);
  try {
    final profile = await AutoEqLibrary.profileFor(entry);
    casqueUpdateDevice(id, (device) => device.copyWith(profile: profile));
    BreezeCasque.clearProposal(id);
    if (context.mounted) {
      showToast(context, strings.profileApplied);
    }
    return true;
  } on AutoEqException catch (e) {
    if (context.mounted) {
      showToast(
        context,
        e.notFound ? strings.profileMissing : strings.profileFailed,
        icon: Icons.error_outline_rounded,
      );
    }
    return false;
  }
}

/// « Non merci »: the model is not proposed for this device again.
void breezeDeclineProposal(String id) {
  casqueUpdateDevice(id, (device) => device.copyWith(proposalDeclined: true));
  BreezeCasque.clearProposal(id);
}

/// The proposal for the device [id]: apply it, choose another model, or
/// say no. Nothing is applied before « Appliquer ».
Future<void> showBreezeProposalSheet(
  BuildContext context, {
  required String id,
  required AutoEqEntry entry,
  BuildContext? anchor,
}) => showOndeaGlassSheet<void>(
  context,
  anchor: anchor,
  builder: (sheet) {
    final strings = CasqueStrings.of(sheet);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(strings.proposalTitle),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          child: Text(
            '${entry.name} · ${strings.form(entry.form)}',
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(sheet).colorScheme.onSurface
                  .withValues(alpha: 0.7),
            ),
          ),
        ),
        OndeaMenuList(
          children: [
            OndeaMenuRow(
              key: const ValueKey('casque-proposal-apply'),
              icon: Icons.check_rounded,
              label: strings.apply,
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(breezeApplyModel(context, id, entry));
              },
            ),
            OndeaMenuRow(
              key: const ValueKey('casque-proposal-other'),
              icon: Icons.search_rounded,
              label: strings.chooseOther,
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(context.push(breezeAutoEqPickerPath(id)));
              },
            ),
            OndeaMenuRow(
              key: const ValueKey('casque-proposal-decline'),
              icon: Icons.close_rounded,
              label: strings.noThanks,
              onTap: () {
                Navigator.of(sheet).pop();
                breezeDeclineProposal(id);
              },
            ),
          ],
        ),
      ],
    );
  },
);

/// On the equalizer page, for the output in use: « Profil : <modèle> »
/// (one tap turns the profile off, another back on), « Proposé :
/// <modèle> » when a model is proposed, or the way to choose one. Nothing
/// when the output is not a known device.
class BreezeProfileChip extends StatelessWidget {
  const BreezeProfileChip({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        OngakuSoundEngine.route,
        OngakuSoundEngine.supported,
        casqueDevices,
        BreezeCasque.proposals,
      ]),
      builder: (context, _) {
        final strings = CasqueStrings.of(context);
        final route = OngakuSoundEngine.route.value;
        final device = casqueDevices.value[route.id];
        if (device == null || !OngakuSoundEngine.supported.value) {
          return const SizedBox.shrink();
        }
        final profile = device.profile;
        final proposal = BreezeCasque.proposals.value[device.id];
        final String label;
        final String? hint;
        final bool selected;
        final VoidCallback onTap;
        if (profile != null) {
          label = strings.profileChip(profile.model);
          hint = profile.enabled
              ? strings.profileOnHint
              : strings.profileOffHint;
          selected = profile.enabled;
          onTap = () => casqueUpdateDevice(
            device.id,
            (d) => d.copyWith(
              profile: profile.copyWith(enabled: !profile.enabled),
            ),
          );
        } else if (proposal != null) {
          label = strings.proposedChip(proposal.name);
          hint = null;
          selected = false;
          onTap = () => unawaited(
            showBreezeProposalSheet(
              context,
              id: device.id,
              entry: proposal,
              anchor: context,
            ),
          );
        } else if (route.type == OutputType.bluetooth ||
            route.type == OutputType.wired) {
          label = strings.chooseProfile;
          hint = null;
          selected = false;
          onTap = () =>
              unawaited(context.push(breezeAutoEqPickerPath(device.id)));
        } else {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ProfilePill(
                icon: casqueKindIcon(device.shownKind),
                label: label,
                selected: selected,
                onTap: onTap,
              ),
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                  child: Text(
                    hint,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.3,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: 0.55),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The equalizer page's pill (same shape as its presets), with an icon;
/// the label is cut with an ellipsis rather than overflowing.
class _ProfilePill extends StatelessWidget {
  const _ProfilePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected ? colorScheme.onPrimary : colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: OngakuMotion.quick,
        decoration: ShapeDecoration(
          color: selected
              ? colorScheme.primary
              : colorScheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const ValueKey('casque-profile-chip'),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? Icons.check_rounded : icon,
                    size: 18,
                    color: color,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 15,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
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
