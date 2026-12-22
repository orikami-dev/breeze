/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/galaxie/galaxy_camera.dart';
import 'package:musify/ongaku/galaxie/galaxy_model.dart';

/// The colours of the galaxy: the page's own. The stars take the accent of
/// the theme, each constellation a tone close to it; a lone star is grey.
@immutable
class GalaxyLook {
  GalaxyLook(ColorScheme colors)
    : dark = colors.brightness == Brightness.dark,
      page = colors.surface,
      label = colors.onSurface,
      lone = colors.onSurfaceVariant,
      accent = colors.primary;

  final bool dark;
  final Color page;
  final Color label;
  final Color lone;
  final Color accent;

  /// How far from the accent each constellation goes: hue, lightness.
  static const _steps = [
    (0.0, 0.0),
    (-12.0, 0.08),
    (8.0, 0.05),
    (-20.0, -0.02),
    (3.0, 0.15),
    (-6.0, -0.08),
  ];

  late final List<Color> _tones = [
    for (final (hue, light) in _steps) _tone(hue, light),
  ];

  Color _tone(double hue, double light) {
    if (hue == 0) return accent;
    final hsl = HSLColor.fromColor(accent);
    return hsl
        .withHue((hsl.hue + hue) % 360)
        .withLightness(
          (hsl.lightness + (dark ? light : -light)).clamp(0.3, 0.82),
        )
        .toColor();
  }

  Color of(GalaxyStar star) => star.constellation < 0
      ? lone
      : _tones[star.constellation % _tones.length];

  @override
  bool operator ==(Object other) =>
      other is GalaxyLook &&
      other.dark == dark &&
      other.page == page &&
      other.label == label &&
      other.lone == lone &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(dark, page, label, lone, accent);
}

/// Everything that moves in the galaxy: the camera, the stars' places on
/// the screen, the names shown. [tick] moves it on, the painter draws it.
class GalaxyScene {
  GalaxyScene(this.galaxy, this._look, {this.textScale = 1})
    : points = List.filled(galaxy.stars.length, null),
      _labels = List.filled(galaxy.stars.length, null),
      labelShown = List.filled(galaxy.stars.length, 0) {
    final random = math.Random(11);
    for (var i = 0; i < _dustCount; i++) {
      // Even on a sphere, between 1.1 and 2.4 from the centre.
      final h = random.nextDouble() * 2 - 1;
      final a = random.nextDouble() * 2 * math.pi;
      final r = 1.1 + 1.3 * random.nextDouble();
      final ring = math.sqrt(1 - h * h);
      _dust
        ..add(ring * math.cos(a) * r)
        ..add(h * r)
        ..add(ring * math.sin(a) * r);
    }
  }

  static const _dustCount = 180;

  final Galaxy galaxy;
  final double textScale;
  final camera = GalaxyCamera();

  /// The theme can change while the page is open (the accent follows the
  /// cover of the song playing).
  GalaxyLook get look => _look;
  GalaxyLook _look;
  set look(GalaxyLook value) {
    if (value == _look) return;
    final names = value.label != _look.label || value.page != _look.page;
    _look = value;
    if (names) _forgetLabels();
  }

  final List<GalaxyPoint?> points;

  /// How visible each star's name is, 0 to 1.
  final List<double> labelShown;
  final List<TextPainter?> _labels;
  final _dust = <double>[];

  /// The star chosen and the one playing, or -1.
  int selected = -1;
  int playing = -1;
  Set<int> _near = const {};

  /// 0: not born yet; 1: every star is at its place.
  double birth = 0;

  /// Seconds the galaxy still turns by itself (it rests after a while, so
  /// a phone left on this page does not draw for nothing).
  double spin = spinFor;
  static const spinFor = 40.0;

  double time = 0;

  /// The free part of the screen, between the title and the card.
  Rect view = Rect.zero;
  Rect? _shownView;

  /// The size the galaxy is seen at (see [tick]).
  Size _size = Size.zero;

  Offset get center => (_shownView ?? view).center;

  void select(int star, {bool jump = false}) {
    selected = star;
    _near = star < 0 ? const {} : galaxy.neighbours(star).toSet();
    camera.look(star < 0 ? null : galaxy.stars[star], jump: jump);
    spin = spinFor;
  }

  /// Moves on by [dt] seconds in a room of [size]; [still]: the system's
  /// « remove animations » (or a TV). False when nothing moves any more.
  bool tick(double dt, Size size, {bool still = false}) {
    var moving = camera.tick(dt);
    _size = size;
    if (still) {
      birth = 1;
      spin = 0;
      _shownView = view;
    } else {
      time += dt;
      if (birth < 1) {
        birth = math.min(1, birth + dt / 1.4);
        moving = true;
      }
      if (spin > 0) {
        spin = math.max(0, spin - dt);
        camera.turn(0.07 * math.min(1, spin / 3) * dt, 0);
        moving = true;
      }
      final from = _shownView ?? view;
      if ((from.center - view.center).distance > 0.5) {
        _shownView = Rect.lerp(from, view, 1 - math.exp(-dt * 6));
        moving = true;
      } else {
        _shownView = view;
      }
    }
    _project(size);
    if (_nameStars(dt, size, still: still)) moving = true;
    return moving;
  }

  double get _born => Curves.easeOutCubic.transform(birth);

  void _project(Size size) {
    final born = _born;
    for (var i = 0; i < points.length; i++) {
      final star = galaxy.stars[i];
      points[i] = camera.project(
        star.x * born,
        star.y * born,
        star.z * born,
        size,
        center,
      );
    }
  }

  double radiusOf(int i) {
    final point = points[i];
    if (point == null) return 0;
    // Few stars: bigger ones.
    final alone = (1.5 - points.length / 100).clamp(1.0, 1.4);
    return (1.6 + 4.8 * galaxy.stars[i].size) *
        alone *
        point.scale *
        math.sqrt(camera.zoom);
  }

  TextPainter labelOf(int i) => _labels[i] ??= TextPainter(
    text: TextSpan(
      text: galaxy.stars[i].name,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 11.5 + 2.5 * galaxy.stars[i].size,
        fontWeight: FontWeight.w600,
        color: look.label,
        shadows: [
          Shadow(color: look.page, blurRadius: 6),
          Shadow(color: look.page, blurRadius: 2),
        ],
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.linear(textScale),
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: 150);

  Offset labelAt(int i) {
    final label = labelOf(i);
    final at = points[i]!.at;
    // Whole names at the edges of the screen, as long as the star is on it.
    final left = at.dx < view.left || at.dx > view.right
        ? at.dx - label.width / 2
        : math.max(
            view.left + 8,
            math.min(at.dx - label.width / 2, view.right - 8 - label.width),
          );
    return Offset(left, at.dy + radiusOf(i) + 5);
  }

  /// Chooses the names shown (the biggest and closest stars whose name
  /// covers no other), and fades them in and out.
  bool _nameStars(double dt, Size size, {required bool still}) {
    final wanted = <int>{};
    final screen = view.inflate(12);
    final order = <(double, int)>[
      for (var i = 0; i < points.length; i++)
        if (points[i] case final point?)
          if (screen.contains(point.at))
            (
              (i == selected ? 10 : 0) +
                  (i == playing ? 5 : 0) +
                  (_near.contains(i) ? 3 : 0) +
                  galaxy.stars[i].size +
                  point.near * 0.6 +
                  labelShown[i] * 0.15,
              i,
            ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final taken = <Rect>[];
    final most = (10 + 5 * camera.zoom).round();
    for (final (score, i) in order) {
      if (taken.length >= most || (score < 0.45 && camera.zoom < 1.6)) break;
      final label = labelOf(i);
      final rect = (labelAt(i) & label.size).inflate(3);
      if (taken.any(rect.overlaps)) continue;
      taken.add(rect);
      wanted.add(i);
    }
    var moving = false;
    final part = still ? 1.0 : math.min<double>(1, dt * 5);
    for (var i = 0; i < labelShown.length; i++) {
      final goal = wanted.contains(i) ? 1.0 : 0.0;
      if (labelShown[i] == goal) continue;
      labelShown[i] = goal > labelShown[i]
          ? math.min(1, labelShown[i] + part)
          : math.max(0, labelShown[i] - part);
      if (labelShown[i] != goal) moving = true;
    }
    return moving;
  }

  void _forgetLabels() {
    for (final label in _labels) {
      label?.dispose();
    }
    _labels.fillRange(0, _labels.length, null);
  }

  void dispose() => _forgetLabels();
}

/// A round picture drawn once and used for every star: a soft light, or a
/// plain disc.
ui.Image _drawRound({required bool soft}) {
  const size = 96.0;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawCircle(
    const Offset(size / 2, size / 2),
    size / 2,
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(size / 2, size / 2),
        size / 2,
        soft
            ? const [Color(0x8CFFFFFF), Color(0x26FFFFFF), Color(0x00FFFFFF)]
            : const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
        soft ? const [0, 0.45, 1] : const [0, 0.86, 1],
      ),
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(size.toInt(), size.toInt());
  picture.dispose();
  return image;
}

class GalaxyPainter extends CustomPainter {
  GalaxyPainter(this.scene, {required Listenable repaint})
    : super(repaint: repaint);

  final GalaxyScene scene;

  static ui.Image? _glowImage, _discImage;
  static ui.Image get _glow => _glowImage ??= _drawRound(soft: true);
  static ui.Image get _disc => _discImage ??= _drawRound(soft: false);

  @override
  void paint(Canvas canvas, Size size) {
    // No background: the galaxy floats on the page.
    canvas.clipRect(Offset.zero & size);
    _paintDust(canvas);
    _paintLinks(canvas);
    _paintStars(canvas);
    _paintNames(canvas);
  }

  void _paintDust(Canvas canvas) {
    final dust = scene._dust;
    final near = <double>[], far = <double>[];
    for (var i = 0; i < dust.length; i += 3) {
      final p = scene.camera.project(
        dust[i],
        dust[i + 1],
        dust[i + 2],
        scene._size,
        scene.center,
      );
      if (p == null) continue;
      (p.near > 0.55 ? near : far)
        ..add(p.at.dx)
        ..add(p.at.dy);
    }
    final look = scene.look;
    final paint = Paint()..strokeCap = StrokeCap.round;
    canvas
      ..drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(far),
        paint
          ..color = look.label.withValues(alpha: look.dark ? 0.14 : 0.1)
          ..strokeWidth = 1.2,
      )
      ..drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(near),
        paint
          ..color = look.label.withValues(alpha: look.dark ? 0.22 : 0.16)
          ..strokeWidth = 1.7,
      );
  }

  RSTransform _place(Offset at, double radius) => RSTransform.fromComponents(
    rotation: 0,
    scale: radius * 2 / _glow.width,
    anchorX: _glow.width / 2,
    anchorY: _glow.height / 2,
    translateX: at.dx,
    translateY: at.dy,
  );

  void _drawRounds(
    Canvas canvas,
    ui.Image image,
    List<RSTransform> transforms,
    List<Color> colors,
  ) {
    if (transforms.isEmpty) return;
    final whole = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawAtlas(
      image,
      transforms,
      List.filled(transforms.length, whole),
      colors,
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  /// 1 for what matters now, less for the rest once a star is chosen.
  double _focus(int star) =>
      scene.selected < 0 ||
          star == scene.selected ||
          star == scene.playing ||
          scene._near.contains(star)
      ? 1
      : 0.42;

  void _paintLinks(Canvas canvas) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (final link in scene.galaxy.links) {
      final a = scene.points[link.a], b = scene.points[link.b];
      if (a == null || b == null) continue;
      final own = link.a == scene.selected || link.b == scene.selected;
      final alpha = own
          ? 0.75
          : (0.1 + 0.26 * (a.near + b.near) / 2) *
                (scene.selected < 0 ? 1 : 0.45);
      paint
        ..color = scene.look
            .of(scene.galaxy.stars[link.a])
            .withValues(alpha: alpha * scene._born)
        ..strokeWidth = own ? 1.6 : 0.9;
      canvas.drawLine(a.at, b.at, paint);
    }
  }

  void _paintStars(Canvas canvas) {
    final halos = <RSTransform>[], haloColors = <Color>[];
    final discs = <RSTransform>[], discColors = <Color>[];
    final look = scene.look;
    for (var i = 0; i < scene.points.length; i++) {
      final p = scene.points[i];
      if (p == null) continue;
      final color = look.of(scene.galaxy.stars[i]);
      final twinkle =
          1 + 0.07 * math.sin(scene.time * (1.1 + i % 5 * 0.35) + i * 1.7);
      final light =
          (0.4 + 0.6 * p.near) * _focus(i) * scene._born.clamp(0.0, 1.0);
      final radius = scene.radiusOf(i);
      halos.add(_place(p.at, radius * 3.6 * twinkle));
      haloColors.add(color.withValues(alpha: light * (look.dark ? 0.7 : 0.5)));
      discs.add(_place(p.at, radius));
      discColors.add(color.withValues(alpha: light));
    }
    _drawRounds(canvas, _glow, halos, haloColors);
    _drawRounds(canvas, _disc, discs, discColors);

    final ring = Paint()..style = PaintingStyle.stroke;
    if (scene.playing >= 0) {
      final p = scene.points[scene.playing];
      if (p != null) {
        // Waves leave the star that plays.
        for (final shift in const [0.0, 0.5]) {
          final wave = (scene.time * 0.45 + shift) % 1;
          canvas.drawCircle(
            p.at,
            scene.radiusOf(scene.playing) + 5 + 20 * wave,
            ring
              ..strokeWidth = 1.4
              ..color = look.accent.withValues(alpha: 0.8 * (1 - wave)),
          );
        }
      }
    }
    if (scene.selected >= 0) {
      final p = scene.points[scene.selected];
      if (p != null) {
        canvas.drawCircle(
          p.at,
          scene.radiusOf(scene.selected) + 9,
          ring
            ..strokeWidth = 1.6
            ..color = look.label.withValues(alpha: 0.9),
        );
      }
    }
  }

  void _paintNames(Canvas canvas) {
    for (var i = 0; i < scene.points.length; i++) {
      final p = scene.points[i];
      if (p == null) continue;
      final shown =
          scene.labelShown[i] *
          (0.5 + 0.5 * p.near) *
          (_focus(i) < 1 ? 0.6 : 1) *
          scene._born;
      if (shown <= 0.02) continue;
      final label = scene.labelOf(i);
      final at = scene.labelAt(i);
      if (shown > 0.98) {
        label.paint(canvas, at);
        continue;
      }
      canvas.saveLayer(
        (at & label.size).inflate(8),
        Paint()..color = Colors.white.withValues(alpha: shown),
      );
      label.paint(canvas, at);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(GalaxyPainter oldDelegate) => oldDelegate.scene != scene;
}
