/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Ensemble »: the QR code, the one settings home (a glass
/// sheet, opened from Paramètres > Lecture and from the Ensemble page),
/// and the player's button.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/ensemble/ensemble_controller.dart';
import 'package:musify/ongaku/ensemble/ensemble_page.dart';
import 'package:musify/ongaku/ensemble/ensemble_settings.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/ensemble_strings.dart';
import 'package:musify/ongaku/lecteur/player_controls.dart'
    show OndeaSquareButton;
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:qr/qr.dart';

// ------------------------------------------------------------------ QR

/// A QR code of [data], black on a white card (cameras read it best).
class EnsembleQrCode extends StatelessWidget {
  const EnsembleQrCode({super.key, required this.data, this.size = 240});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    QrImage? image;
    try {
      image = QrImage(QrCode(payload: QrPayload.fromString(data)));
    } catch (_) {
      image = null;
    }
    return Semantics(
      image: true,
      label: EnsembleStrings.of(context).scan,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.06),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
        ),
        child: image == null
            ? const SizedBox.shrink()
            : RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(size),
                  painter: _QrPainter(image),
                ),
              ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount;
    final cell = size.shortestSide / count;
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    final path = Path();
    for (var y = 0; y < count; y++) {
      for (var x = 0; x < count; x++) {
        if (image.isDark(y, x)) {
          // A hair larger, so no seams show between modules.
          path.addRect(
            Rect.fromLTWH(x * cell, y * cell, cell + 0.4, cell + 0.4),
          );
        }
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image;
}

// ------------------------------------------------------------- opening

/// Opens the Ensemble page over whatever shows (the player included).
Future<void> openBreezeEnsemble(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(CupertinoPageRoute<void>(builder: (_) => const BreezeEnsemblePage()));

/// The player's button, beside the audio output: lit during a session.
class BreezeEnsembleButton extends StatelessWidget {
  const BreezeEnsembleButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EnsembleRole>(
      valueListenable: BreezeEnsemble.instance.role,
      builder: (context, role, _) => OndeaSquareButton(
        icon: Icons.groups_rounded,
        on: role != EnsembleRole.none,
        tooltip: EnsembleStrings.of(context).listenTogether,
        onTap: () => unawaited(openBreezeEnsemble(context)),
      ),
    );
  }
}

// ------------------------------------------------------------ settings

List<String> breezeEnsembleSettingsTerms(BuildContext context) {
  final strings = EnsembleStrings.of(context);
  return [
    strings.listenTogether,
    strings.settingsDesc,
    strings.party,
    strings.collab,
    ...strings.terms,
  ];
}

/// « Écouter ensemble », the one settings row (Paramètres > Lecture).
Widget breezeEnsembleSettingsEntry(BuildContext context) {
  final strings = EnsembleStrings.of(context);
  return Builder(
    builder: (anchor) => OngakuSettingsRow(
      key: const ValueKey('breeze-ensemble-row'),
      title: strings.listenTogether,
      icon: Icons.groups_rounded,
      description: strings.settingsDesc,
      onTap: () => unawaited(showBreezeEnsembleOptions(anchor)),
    ),
  );
}

/// The options: name, guests' control, adds per person, sound delay.
Future<void> showBreezeEnsembleOptions(BuildContext context) =>
    showOndeaGlassSheet<void>(
      context,
      anchor: context,
      builder: (sheet) => const _OptionsSheet(),
    );

class _OptionsSheet extends StatelessWidget {
  const _OptionsSheet();

  @override
  Widget build(BuildContext context) {
    final strings = EnsembleStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final dim = colorScheme.onSurface.withValues(alpha: 0.6);
    return ListenableBuilder(
      listenable: Listenable.merge([
        EnsembleSettings.name,
        EnsembleSettings.guestControl,
        EnsembleSettings.partyLimit,
        EnsembleSettings.latencyMs,
      ]),
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OndeaSheetTitle(strings.listenTogether),
            OndeaMenuList(
              children: [
                OndeaMenuRow(
                  icon: Icons.badge_outlined,
                  label: strings.yourName,
                  subtitle: EnsembleSettings.displayName(),
                  onTap: () => unawaited(_editName(context)),
                ),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: Text(strings.guestControl),
                  subtitle: Text(strings.guestControlInfo),
                  value: EnsembleSettings.guestControl.value,
                  onChanged: EnsembleSettings.setGuestControl,
                ),
              ],
            ),
            const SizedBox(height: 16),
            _Label(strings.perGuest, color: dim),
            OndeaChipGrid(
              maxColumns: 4,
              minChipWidth: 72,
              children: [
                for (final limit in EnsembleSettings.limits)
                  OndeaActionChip(
                    icon: limit == 0
                        ? Icons.all_inclusive_rounded
                        : Icons.queue_music_rounded,
                    label: limit == 0 ? strings.unlimited : '$limit',
                    selected: EnsembleSettings.partyLimit.value == limit,
                    onTap: () => EnsembleSettings.setPartyLimit(limit),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _Label(strings.latency, color: dim),
            _LatencyStepper(strings: strings),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                strings.latencyInfo,
                style: TextStyle(fontSize: 13, color: dim),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editName(BuildContext context) async {
    final strings = EnsembleStrings.of(context);
    final controller = TextEditingController(text: EnsembleSettings.name.value);
    final value = await showOndeaDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(strings.yourName),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(helperText: strings.yourNameInfo),
          onSubmitted: (text) => Navigator.of(dialog).pop(text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text),
            child: Text(strings.save),
          ),
        ],
      ),
    );
    if (value != null) EnsembleSettings.setName(value);
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
    ),
  );
}

class _LatencyStepper extends StatelessWidget {
  const _LatencyStepper({required this.strings});

  final EnsembleStrings strings;

  @override
  Widget build(BuildContext context) {
    final value = EnsembleSettings.latencyMs.value;
    return Row(
      children: [
        Expanded(
          child: OndeaActionChip(
            icon: Icons.remove_rounded,
            label: '−20 ms',
            onTap: () => EnsembleSettings.setLatency(value - 20),
          ),
        ),
        Expanded(
          child: Center(
            child: Text(
              '${value > 0 ? '+' : ''}$value ms',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        Expanded(
          child: OndeaActionChip(
            icon: Icons.add_rounded,
            label: '+20 ms',
            onTap: () => EnsembleSettings.setLatency(value + 20),
          ),
        ),
      ],
    );
  }
}
