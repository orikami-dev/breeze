/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

/// Breeze 2.5: pieces shared by « Réveil » and « Concentration »: the
/// time wheels, the choice pills, the large glass buttons. All on the
/// app's glass colours ([ondeaGlassFill]).

/// How much the system's text size enlarges things here: bounded, so a
/// wheel or a pill stays usable at 200 %.
double breezeTextGrowth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);

/// A choice among a few: a pill, filled with the accent when [selected].
class BreezePill extends StatelessWidget {
  const BreezePill({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.semanticLabel,
    this.round = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;
  final String? semanticLabel;

  /// A circle (the days of the week).
  final bool round;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final growth = breezeTextGrowth(context);
    final foreground = selected ? colorScheme.onPrimary : colorScheme.onSurface;
    final height = 40.0 * growth;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textScaler: TextScaler.linear(growth),
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 14,
        height: 1.1,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
        color: foreground.withValues(alpha: onTap == null ? 0.4 : 1),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: Material(
        color: selected ? colorScheme.primary : ondeaGlassFill(context),
        shape: round
            ? const CircleBorder()
            : RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(height / 2),
              ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: height,
              minWidth: round ? height : 48,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: round ? 0 : 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 17 * growth, color: foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(child: text),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small heading above a group of pills or a wheel.
class BreezeFieldLabel extends StatelessWidget {
  const BreezeFieldLabel(this.text, {super.key, this.value});

  final String text;

  /// The current value, on the right (« 70 % »).
  final String? value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
          if (value != null)
            Text(
              value!,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

/// A wheel of numbers from 0 to [count] - 1, turning round. The chosen
/// one sits in a band of glass.
class BreezeNumberWheel extends StatefulWidget {
  const BreezeNumberWheel({
    super.key,
    required this.count,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.step = 1,
    this.pad = 2,
    this.first = 0,
    this.looping = true,
  });

  final int count;
  final int value;
  final ValueChanged<int> onChanged;
  final String semanticLabel;

  /// Gap between two numbers (5: 0, 5, 10…).
  final int step;

  /// Digits (2: « 07 »).
  final int pad;

  /// The number of the first item.
  final int first;
  final bool looping;

  @override
  State<BreezeNumberWheel> createState() => _BreezeNumberWheelState();
}

class _BreezeNumberWheelState extends State<BreezeNumberWheel> {
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(
        initialItem: (widget.value - widget.first) ~/ widget.step,
      );

  int get _items => widget.count;

  int _valueAt(int index) =>
      widget.first + (index % _items + _items) % _items * widget.step;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _move(int by) {
    final target = _controller.selectedItem + by;
    if (!widget.looping && (target < 0 || target >= _items)) return;
    if (OngakuMotion.reduced(context)) {
      _controller.jumpToItem(target);
    } else {
      _controller.animateToItem(
        target,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final growth = breezeTextGrowth(context);
    final extent = 44.0 * growth;
    Widget item(int index) => Center(
      child: Text(
        _valueAt(index).toString().padLeft(widget.pad, '0'),
        textScaler: TextScaler.linear(growth),
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 30,
          height: 1,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    final index = (widget.value - widget.first) ~/ widget.step;
    return Semantics(
      label: widget.semanticLabel,
      value: widget.value.toString().padLeft(widget.pad, '0'),
      // What the screen reader says after a swipe up or down.
      increasedValue: _valueAt(index + 1).toString().padLeft(widget.pad, '0'),
      decreasedValue: _valueAt(index - 1).toString().padLeft(widget.pad, '0'),
      onIncrease: () => _move(1),
      onDecrease: () => _move(-1),
      excludeSemantics: true,
      child: SizedBox(
        height: extent * 3,
        width: 84 * growth,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: extent,
              decoration: ShapeDecoration(
                color: ondeaGlassFill(context),
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            ShaderMask(
              // The numbers above and below fade into the glass.
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0, 0.34, 0.66, 1],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: ListWheelScrollView.useDelegate(
                controller: _controller,
                itemExtent: extent,
                physics: const FixedExtentScrollPhysics(),
                diameterRatio: 1.6,
                onSelectedItemChanged: (index) {
                  HapticFeedback.selectionClick();
                  widget.onChanged(_valueAt(index));
                },
                childDelegate: widget.looping
                    ? ListWheelChildLoopingListDelegate(
                        children: [for (var i = 0; i < _items; i++) item(i)],
                      )
                    : ListWheelChildListDelegate(
                        children: [for (var i = 0; i < _items; i++) item(i)],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hours and minutes: two wheels and a colon.
class BreezeTimeWheel extends StatelessWidget {
  const BreezeTimeWheel({
    super.key,
    required this.hour,
    required this.minute,
    required this.onChanged,
    required this.hoursLabel,
    required this.minutesLabel,
  });

  final int hour;
  final int minute;
  final void Function(int hour, int minute) onChanged;
  final String hoursLabel;
  final String minutesLabel;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BreezeNumberWheel(
            count: 24,
            value: hour,
            semanticLabel: hoursLabel,
            onChanged: (h) => onChanged(h, minute),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: ExcludeSemantics(
              child: Text(
                ':',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
          BreezeNumberWheel(
            count: 60,
            value: minute,
            semanticLabel: minutesLabel,
            onChanged: (m) => onChanged(hour, m),
          ),
        ],
      ),
    );
  }
}

/// A large button of the ringing screen and the focus page: a pane of
/// glass, or the accent when [primary].
class BreezeBigButton extends StatelessWidget {
  const BreezeBigButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.height = 60,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool primary;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final growth = breezeTextGrowth(context);
    final foreground = primary ? colorScheme.onPrimary : colorScheme.onSurface;
    final tall = height * (1 + (growth - 1) * 0.6);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: primary
            ? colorScheme.primary
            : ondeaGlassFill(context, strength: 1.3),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(tall / 2),
          side: primary
              ? BorderSide.none
              : BorderSide(color: ondeaGlassHairline(context)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  onTap!();
                },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: tall),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 22 * growth, color: foreground),
                    const SizedBox(width: 10),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.linear(growth),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 18,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: foreground,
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
