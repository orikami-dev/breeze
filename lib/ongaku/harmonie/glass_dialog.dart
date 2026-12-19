/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/widgets/glass.dart';

/// Breeze 2.3 « harmonie »: dialogs are panes of the app's glass, like the
/// sheets and the menus, instead of Material's flat grey card.
///
/// Musify's and Breeze's dialogs are plain `AlertDialog`s built in many
/// places. Rather than rewriting each, [OndeaDialogGlass] (put around every
/// dialog by `showOndeaDialog`) makes the dialog's own card clear
/// ([ondeaGlassDialogTheme]) and paints the glass exactly behind it: the
/// blur, the tint, the veil, the rim and the shadow of [OndeaGlassPanel],
/// in the card's own shape, wherever the dialog lays it out.

/// The theme of a dialog on glass: a clear card with the glass's corners
/// (the glass is painted behind it), the app's title weight.
ThemeData ondeaGlassDialogTheme(ThemeData theme) {
  final colorScheme = theme.colorScheme;
  return theme.copyWith(
    dialogTheme: theme.dialogTheme.copyWith(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(ondeaGlassRadius),
      ),
      titleTextStyle: theme.textTheme.titleLarge?.copyWith(
        color: colorScheme.onSurface,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: colorScheme.onSurface.withValues(alpha: 0.78),
        fontSize: 15,
        height: 1.35,
      ),
    ),
  );
}

/// Paints the app's glass behind the first card found under it (the
/// dialog's Material).
class OndeaDialogGlass extends SingleChildRenderObjectWidget {
  const OndeaDialogGlass({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _RenderDialogGlass(
      tint: GlassSurface.tintOf(context),
      veil: OndeaGlassPanel.veilOf(context),
      dark: dark,
      backdropKey: BackdropGroup.of(context)?.backdropKey,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    (renderObject as _RenderDialogGlass)
      ..tint = GlassSurface.tintOf(context)
      ..veil = OndeaGlassPanel.veilOf(context)
      ..dark = dark
      ..backdropKey = BackdropGroup.of(context)?.backdropKey;
  }
}

class _RenderDialogGlass extends RenderProxyBox {
  _RenderDialogGlass({
    required this._tint,
    required this._veil,
    required this._dark,
    required this._backdropKey,
  });

  Color _tint;
  set tint(Color value) {
    if (value == _tint) return;
    _tint = value;
    markNeedsPaint();
  }

  Color _veil;
  set veil(Color value) {
    if (value == _veil) return;
    _veil = value;
    markNeedsPaint();
  }

  bool _dark;
  set dark(bool value) {
    if (value == _dark) return;
    _dark = value;
    markNeedsPaint();
  }

  BackdropKey? _backdropKey;
  set backdropKey(BackdropKey? value) {
    if (value == _backdropKey) return;
    _backdropKey = value;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipPathLayer>();
  final _backdrop = LayerHandle<BackdropFilterLayer>();

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void dispose() {
    _clip.layer = null;
    _backdrop.layer = null;
    super.dispose();
  }

  /// The dialog's card: the first Material surface under this object.
  RenderBox? _card() {
    RenderBox? found;
    void visit(RenderObject object) {
      if (found != null) return;
      if (object is RenderPhysicalShape || object is RenderPhysicalModel) {
        found = object as RenderBox;
        return;
      }
      object.visitChildren(visit);
    }

    child?.visitChildren(visit);
    if (found == null && child != null) visit(child!);
    return found;
  }

  /// The outline of [card], in this object's coordinates.
  Path? _outline(RenderBox card) {
    if (!card.hasSize || card.size.isEmpty) return null;
    final local = Offset.zero & card.size;
    Path path;
    if (card is RenderPhysicalShape) {
      path = card.clipper?.getClip(card.size) ?? (Path()..addRect(local));
    } else if (card is RenderPhysicalModel) {
      path = Path();
      if (card.shape == BoxShape.circle) {
        path.addOval(local);
      } else {
        path.addRRect((card.borderRadius ?? BorderRadius.zero).toRRect(local));
      }
    } else {
      return null;
    }
    return path.transform(card.getTransformTo(this).storage);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final card = _card();
    final outline = card == null ? null : _outline(card);
    if (outline == null) {
      _clip.layer = null;
      _backdrop.layer = null;
      super.paint(context, offset);
      return;
    }
    final bounds = outline.getBounds();
    final placed = outline.shift(offset);

    // The glass: its tint with the sheen on the upper part, then the veil
    // that keeps a whole dialog readable.
    void glass(Canvas canvas, Rect rect) => canvas
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(
                Colors.white.withValues(alpha: _dark ? 0.07 : 0.2),
                _tint,
              ),
              _tint,
              _tint,
            ],
            stops: const [0, 0.45, 1],
          ).createShader(rect),
      )
      ..drawRect(rect, Paint()..color = _veil);

    if (!BreezeTvMotion.blur) {
      // Breeze 3.1.1: on a TV, an opaque pane: no blur, no shadow.
      _clip.layer = null;
      _backdrop.layer = null;
      context.canvas
        ..save()
        ..clipPath(placed);
      glass(context.canvas, bounds.shift(offset));
      context.canvas.restore();
    } else {
      // The shadow, outside the card only (the glass is see-through).
      context.canvas
        ..save()
        ..clipPath(
          Path.combine(
            PathOperation.difference,
            Path()..addRect(bounds.shift(offset).inflate(80)),
            placed,
          ),
        )
        ..drawPath(
          placed.shift(const Offset(0, 10)),
          Paint()
            ..color = Colors.black.withValues(alpha: _dark ? 0.42 : 0.16)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
        )
        ..restore();

      _clip.layer = context.pushClipPath(
        needsCompositing,
        offset,
        bounds,
        outline,
        (context, offset) {
          final layer = (_backdrop.layer ??= BackdropFilterLayer())
            ..filter = GlassSurface.backdropFilter
            ..backdropKey = _backdropKey;
          context.pushLayer(
            layer,
            (context, offset) => glass(context.canvas, bounds.shift(offset)),
            offset,
          );
        },
        oldLayer: _clip.layer,
      );
    }

    // The rim: a dark hairline outside, a bright one inside, as on the
    // bars' glass.
    final rim = bounds.shift(offset);
    context.canvas
      ..drawPath(
        placed,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.black.withValues(alpha: _dark ? 0.35 : 0.08),
      )
      ..save()
      ..clipPath(placed)
      ..drawPath(
        placed,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: _dark ? 0.3 : 0.95),
              Colors.white.withValues(alpha: _dark ? 0.06 : 0.35),
              Colors.white.withValues(alpha: _dark ? 0.3 : 0.95),
            ],
            stops: const [0, 0.55, 1],
          ).createShader(rim),
      )
      ..restore();

    super.paint(context, offset);
  }
}
