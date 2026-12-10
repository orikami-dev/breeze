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
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/widgets/ongaku_mini_player.dart'
    show OngakuMiniPlayer;

/// Breeze 2.3 « harmonie »: the toasts (Musify's `showToast` and
/// `showToastWithButton`) are small panes of the app's glass, like the
/// banners of the player, instead of Material's flat snack bar.

/// A word in capitals (« ANNULER ») written like the app's other buttons
/// (« Annuler »).
String ondeaButtonCase(String label) {
  if (label.length < 2 || label != label.toUpperCase()) return label;
  if (label == label.toLowerCase()) return label;
  return label[0] + label.substring(1).toLowerCase();
}

/// Room to leave under a toast. In portrait the dock and the mini player
/// are the shell's bottom bar and the toast floats above them by itself;
/// in landscape the mini player lies over the page.
double ondeaToastBottomMargin(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  var playing = false;
  try {
    playing = audioHandler.mediaItem.valueOrNull != null;
  } catch (_) {}
  return size.width > size.height && playing ? OngakuMiniPlayer.height + 24 : 8;
}

/// The glass snack bar of a toast: an icon, the text and, with
/// [actionLabel], a word to tap (« Annuler »).
SnackBar ondeaGlassSnackBar(
  BuildContext context, {
  required String text,
  required IconData icon,
  required Duration duration,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  return SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Colors.transparent,
    elevation: 0,
    padding: EdgeInsets.zero,
    clipBehavior: Clip.none,
    margin: EdgeInsets.fromLTRB(14, 8, 14, ondeaToastBottomMargin(context)),
    duration: duration,
    persist: false,
    content: OndeaToastBody(
      text: text,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction == null
          ? null
          : () {
              messenger?.hideCurrentSnackBar();
              onAction();
            },
    ),
  );
}

/// What a toast shows, on a pane of glass.
class OndeaToastBody extends StatelessWidget {
  const OndeaToastBody({
    super.key,
    required this.text,
    required this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final action = actionLabel;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: OndeaGlassPanel(
          radius: 20,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              action == null ? 13 : 6,
              action == null ? 16 : 6,
              action == null ? 13 : 6,
            ),
            child: Row(
              children: [
                Icon(icon, size: 20, color: colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: colorScheme.onSurface,
                      fontSize: 14.5,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (action != null)
                  TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: colorScheme.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: const Size(0, 40),
                      textStyle: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(ondeaButtonCase(action)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
