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

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

// Ondéa: the sheet is modal, on the root navigator, so the floating dock
// and mini player never cover it (it was a persistent sheet of the page's
// scaffold, under the shell's bars).
BuildContext? _currentSheetContext;

PersistentBottomSheetController? showCustomBottomSheet(
  BuildContext context,
  Widget content,
) {
  final size = MediaQuery.sizeOf(context);
  final colorScheme = Theme.of(context).colorScheme;
  closeCurrentBottomSheet();

  BuildContext? mine;
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    sheetAnimationStyle: ondeaSheetAnimation,
    isScrollControlled: true,
    // Ongaku: the sheet draws its own handle, not the theme's too.
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheet) {
      _currentSheetContext = mine = sheet;
      return Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(24),
            topRight: Radius.circular(24),
          ),
        ),
        padding: EdgeInsets.only(
          left: 12,
          right: 12,
          bottom: MediaQuery.paddingOf(sheet).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: GestureDetector(
                onTap: () => Navigator.pop(sheet),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: size.width * 0.92,
                maxHeight: size.height * 0.65,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: content,
              ),
            ),
          ],
        ),
      );
    },
  ).whenComplete(() {
    if (_currentSheetContext == mine) _currentSheetContext = null;
  });
  return null;
}

/// Ongaku: whether a sheet opened by [showCustomBottomSheet] is showing.
bool get isCustomBottomSheetOpen => _currentSheetContext != null;

void closeCurrentBottomSheet() {
  final sheet = _currentSheetContext;
  _currentSheetContext = null;
  try {
    if (sheet != null && sheet.mounted) Navigator.pop(sheet);
  } catch (_) {}
}
