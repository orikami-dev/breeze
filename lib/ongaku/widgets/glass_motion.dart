/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_dialog.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

/// The Ondéa Glass way of appearing: fading in and settling from a hair
/// smaller, as if seen through glass. Only cheap layers (opacity and
/// transform, no rebuild per frame, no blur of the whole page), so the
/// motion stays at full frame rate.
class OndeaGlassReveal extends StatelessWidget {
  const OndeaGlassReveal({
    super.key,
    required this.animation,
    required this.child,
    this.scaleFrom = 0.985,
    this.alignment = Alignment.center,
  });

  final Animation<double> animation;
  final Widget child;
  final double scaleFrom;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: animation.drive(
        Tween<double>(
          begin: 0,
          end: 1,
        ).chain(CurveTween(curve: const Interval(0, 0.6))),
      ),
      child: ScaleTransition(
        scale: animation.drive(Tween<double>(begin: scaleFrom, end: 1)),
        alignment: alignment,
        child: child,
      ),
    );
  }
}

/// [showDialog] the Ondéa Glass way (Breeze 2.1): the dialog fades in and
/// settles from a touch smaller, with the timing of the glass sheets,
/// instead of Material's plain quick fade. Breeze 2.3: and it is made of
/// the app's glass ([OndeaDialogGlass]), under a lighter dim. A short fade when animations are
/// removed. Same arguments as [showDialog] where the app uses them.
Future<T?> showOndeaDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final reduced = OngakuMotion.reduced(context);
  // Breeze 2.3: the dialog is a pane of the app's glass (harmonie/).
  Widget glass(BuildContext context) => Theme(
    data: ondeaGlassDialogTheme(Theme.of(context)),
    child: OndeaDialogGlass(child: Builder(builder: builder)),
  );
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: ondeaGlassBarrier(context),
    useRootNavigator: useRootNavigator,
    animationStyle: reduced ? ondeaReducedAnimation : ondeaDialogAnimation,
    builder: reduced
        ? glass
        : (context) => _DialogSettle(child: Builder(builder: glass)),
  );
}

class _DialogSettle extends StatefulWidget {
  const _DialogSettle({required this.child});

  final Widget child;

  @override
  State<_DialogSettle> createState() => _DialogSettleState();
}

class _DialogSettleState extends State<_DialogSettle> {
  Animation<double>? _route;
  CurvedAnimation? _curved;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    if (route == _route) return;
    // One curve for the life of the dialog (Breeze 2.2: a new one at each
    // build stayed attached to the route).
    _curved?.dispose();
    _route = route;
    _curved = route == null
        ? null
        : CurvedAnimation(
            parent: route,
            curve: OngakuMotion.glass,
            reverseCurve: OngakuMotion.curveIn,
          );
  }

  @override
  void dispose() {
    _curved?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = _curved;
    if (curved == null) return widget.child;
    return ScaleTransition(
      scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
      child: widget.child,
    );
  }
}
