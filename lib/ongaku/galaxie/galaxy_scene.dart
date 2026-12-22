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

/// The colours of the constellations, in turn; a lone star is white.
const galaxyColors = [
  Color(0xFF8FB8FF),
  Color(0xFFFFB07A),
  Color(0xFFC79BFF),
  Color(0xFF74E6CF),
  Color(0xFFFF8FB4),
  Color(0xFFFFDF8A),
  Color(0xFF9BE58A),
  Color(0xFF7FD0FF),
];
const _loneColor = Color(0xFFDCE6FF);

Color galaxyColorOf(GalaxyStar star) => star.constellation < 0
    ? _loneColor
    : galaxyColors[star.constellation % galaxyColors.length];

/// Everything that moves in the galaxy: the camera, the stars' places on
/// the screen, the names shown. [tick] moves it on, the painter draws it.
class GalaxyScene {
  GalaxyScene(this.galaxy, {this.textScale = 1})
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
    for (final group in galaxy.constellations.take(6)) {
      var x = 0.0, y = 0.0, z = 0.0;
      for (final i in group) {
        x += galaxy.stars[i].x / group.length;
        y += galaxy.stars[i].y / group.length;
        z += galaxy.stars[i].z / group.length;
      }
      _clouds.add((
        x: x,
        y: y,
        z: z,
        size: 0.5 + 0.06 * math.min(12, group.length),
        color: galaxyColorOf(galaxy.stars[group.first]),
      ));
    }
  }

  static const _dustCount = 420;

  final Galaxy galaxy;
  final double textScale;
  final camera = GalaxyCamera();

  final List<GalaxyPoint?> points;

  /// How visible each star's name is, 0 to 1.
  final List<double> labelShown;
  final List<TextPainter?> _labels;
  final _dust = <double>[];
  final _clouds =
      <({double x, double y, double z, double size, Color color})>[];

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

  Offset get center => (_shownView ?? view).center;

  void select(int star, {bool jump = false}) {
    selected = star;
    _near = star < 0 ? const {} : galaxy.neighbours(star).toSet();
    camera.look(star < 0 ? null : galaxy.stars[star], jump: jump);
    spin = spinFor;
  }

  /// Moves on by [dt] seconds on a screen of [size]; [still]: the system's
  /// « remove animations » (or a TV). False when nothing moves any more.
  bool tick(double dt, Size size, {bool still = false}) {
    var moving = camera.tick(dt);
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
        color: Colors.white,
        shadows: const [Shadow(blurRadius: 6), Shadow(blurRadius: 2)],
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

  void dispose() {
    for (final label in _labels) {
      label?.dispose();
    }
  }
}

/// A soft round light, drawn once and used for every star.
ui.Image _drawGlow() {
  const size = 96.0;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawCircle(
    const Offset(size / 2, size / 2),
    size / 2,
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(size / 2, size / 2),
        size / 2,
        const [
          Color(0xFFFFFFFF),
          Color(0x73FFFFFF),
          Color(0x1FFFFFFF),
          Color(0x00FFFFFF),
        ],
        const [0, 0.18, 0.5, 1],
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

  static ui.Image? _glowImage;
  static ui.Image get _glow => _glowImage ??= _drawGlow();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas
      ..clipRect(bounds)
      ..drawRect(
        bounds,
        Paint()
          ..shader = ui.Gradient.radial(
            scene.center,
            size.longestSide * 0.75,
            const [Color(0xFF171A3A), Color(0xFF0B0D21), Color(0xFF05060F)],
            const [0, 0.5, 1],
          ),
      );
    _paintClouds(canvas, size);
    _paintDust(canvas, size);
    _paintLinks(canvas);
    _paintStars(canvas);
    _paintNames(canvas);
  }

  void _paintDust(Canvas canvas, Size size) {
    final dust = scene._dust;
    final near = <double>[], far = <double>[];
    for (var i = 0; i < dust.length; i += 3) {
      final p = scene.camera.project(
        dust[i],
        dust[i + 1],
        dust[i + 2],
        size,
        scene.center,
      );
      if (p == null) continue;
      (p.near > 0.55 ? near : far)
        ..add(p.at.dx)
        ..add(p.at.dy);
    }
    final paint = Paint()..strokeCap = StrokeCap.round;
    canvas
      ..drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(far),
        paint
          ..color = Colors.white.withValues(alpha: 0.28)
          ..strokeWidth = 1.1,
      )
      ..drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(near),
        paint
          ..color = Colors.white.withValues(alpha: 0.42)
          ..strokeWidth = 1.6,
      );
  }

  void _paintClouds(Canvas canvas, Size size) {
    final transforms = <RSTransform>[];
    final colors = <Color>[];
    for (final cloud in scene._clouds) {
      final p = scene.camera.project(
        cloud.x,
        cloud.y,
        cloud.z,
        size,
        scene.center,
      );
      if (p == null) continue;
      final radius =
          size.shortestSide *
          cloud.size *
          p.scale *
          math.min(1.8, scene.camera.zoom);
      transforms.add(_place(p.at, radius));
      colors.add(cloud.color.withValues(alpha: 0.13 * scene._born));
    }
    _drawLights(canvas, transforms, colors);
  }

  RSTransform _place(Offset at, double radius) => RSTransform.fromComponents(
    rotation: 0,
    scale: radius * 2 / _glow.width,
    anchorX: _glow.width / 2,
    anchorY: _glow.height / 2,
    translateX: at.dx,
    translateY: at.dy,
  );

  void _drawLights(
    Canvas canvas,
    List<RSTransform> transforms,
    List<Color> colors,
  ) {
    if (transforms.isEmpty) return;
    final whole = Rect.fromLTWH(
      0,
      0,
      _glow.width.toDouble(),
      _glow.height.toDouble(),
    );
    canvas.drawAtlas(
      _glow,
      transforms,
      List.filled(transforms.length, whole),
      colors,
      BlendMode.modulate,
      null,
      Paint()
        ..blendMode = BlendMode.plus
        ..filterQuality = FilterQuality.medium,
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
        ..color = galaxyColorOf(scene.galaxy.stars[link.a])
            .withValues(alpha: alpha * scene._born)
        ..strokeWidth = own ? 1.6 : 0.9;
      canvas.drawLine(a.at, b.at, paint);
    }
  }

  void _paintStars(Canvas canvas) {
    final halos = <RSTransform>[], haloColors = <Color>[];
    final cores = <RSTransform>[], coreColors = <Color>[];
    for (var i = 0; i < scene.points.length; i++) {
      final p = scene.points[i];
      if (p == null) continue;
      final star = scene.galaxy.stars[i];
      final twinkle =
          1 + 0.12 * math.sin(scene.time * (1.1 + i % 5 * 0.35) + i * 1.7);
      final light =
          (0.35 + 0.65 * p.near) * _focus(i) * scene._born.clamp(0.0, 1.0);
      final radius = scene.radiusOf(i) * twinkle;
      halos.add(_place(p.at, radius * 5));
      haloColors.add(galaxyColorOf(star).withValues(alpha: light));
      cores.add(_place(p.at, radius * 1.7));
      coreColors.add(Colors.white.withValues(alpha: light));
    }
    _drawLights(canvas, halos, haloColors);
    _drawLights(canvas, cores, coreColors);

    final ring = Paint()..style = PaintingStyle.stroke;
    if (scene.playing >= 0) {
      final p = scene.points[scene.playing];
      if (p != null) {
        // Waves leave the star that plays.
        final color = galaxyColorOf(scene.galaxy.stars[scene.playing]);
        for (final shift in const [0.0, 0.5]) {
          final wave = (scene.time * 0.45 + shift) % 1;
          canvas.drawCircle(
            p.at,
            scene.radiusOf(scene.playing) + 5 + 20 * wave,
            ring
              ..strokeWidth = 1.4
              ..color = color.withValues(alpha: 0.8 * (1 - wave)),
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
            ..color = Colors.white.withValues(alpha: 0.9),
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
