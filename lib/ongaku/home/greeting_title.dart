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
import 'package:musify/ongaku/home/greeting_service.dart';
import 'package:musify/ongaku/home/greetings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

/// Breeze 2.3: Home's large greeting. One line that shrinks a little when
/// it is long; a soft fade when the part of the day changes while Home is
/// open (a single timer, only this text rebuilds).
class BreezeGreetingText extends StatefulWidget {
  const BreezeGreetingText({
    super.key,
    required this.style,
    required this.fallback,
  });

  final TextStyle style;

  /// The translated greeting of the hour, for languages without a pool.
  final String Function(DateTime now) fallback;

  @override
  State<BreezeGreetingText> createState() => _BreezeGreetingTextState();
}

class _BreezeGreetingTextState extends State<BreezeGreetingText> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule(DateTime now) {
    _timer?.cancel();
    final wait = nextGreetingChange(now).difference(now);
    _timer = Timer(wait + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = BreezeGreetings.clock();
    _schedule(now);
    final language = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    final title =
        BreezeGreetings.text(language, now: now) ?? widget.fallback(now);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: AnimatedSwitcher(
        duration: OngakuMotion.slow,
        switchInCurve: OngakuMotion.curve,
        switchOutCurve: OngakuMotion.curveIn,
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [...previous, ?current],
        ),
        child: Text(
          title,
          key: ValueKey(title),
          maxLines: 1,
          style: widget.style,
        ),
      ),
    );
  }
}
