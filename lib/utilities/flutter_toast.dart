/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_toast.dart'; // Breeze 2.3
import 'package:musify/ongaku/theme/ongaku_motion.dart';

void showToast(
  BuildContext context,
  String text, {
  Duration duration = const Duration(seconds: 3),
  IconData? icon,
}) {
  // Ongaku: a new message replaces the one on screen instead of queuing
  // behind it, and they come and go faster.
  ScaffoldMessenger.of(context).clearSnackBars();
  ScaffoldMessenger.of(context).showSnackBar(
    // Breeze 2.3: a pane of the app's glass (lib/ongaku/harmonie/).
    ondeaGlassSnackBar(
      context,
      text: text,
      icon: icon ?? FluentIcons.checkmark_circle_20_regular,
      duration: duration,
    ),
    snackBarAnimationStyle: ongakuToastAnimation,
  );
}

void showToastWithButton(
  BuildContext context,
  String text,
  String buttonName,
  VoidCallback onPressedToast, {
  Duration duration = const Duration(seconds: 3),
  IconData? icon,
}) {
  // Ongaku: a new message replaces the one on screen instead of queuing
  // behind it, and they come and go faster.
  ScaffoldMessenger.of(context).clearSnackBars();
  ScaffoldMessenger.of(context).showSnackBar(
    // Breeze 2.3: a pane of the app's glass (lib/ongaku/harmonie/).
    ondeaGlassSnackBar(
      context,
      text: text,
      icon: icon ?? FluentIcons.info_20_regular,
      duration: duration,
      actionLabel: buttonName,
      onAction: onPressedToast,
    ),
    snackBarAnimationStyle: ongakuToastAnimation,
  );
}
