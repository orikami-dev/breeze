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
import 'dart:ui' show Offset, Size;

import 'package:musify/ongaku/galaxie/galaxy_model.dart';

/// Where a star shows: its place on the screen, how much bigger or smaller
/// the distance makes it, and `near`: 1 in front, 0 at the back.
typedef GalaxyPoint = ({Offset at, double scale, double near});

/// Breeze 3.2: the eye that looks at the galaxy. A finger turns it, two
/// fingers bring it closer, and it flies to the star that is touched.
class GalaxyCamera {
  double yaw = 0.4;
  double pitch = 0.38;
  double zoom = 1;

  /// The point looked at (the centre, or the star chosen).
  double tx = 0, ty = 0, tz = 0;

  /// What is left of a swipe, in radians per second.
  double yawSpeed = 0, pitchSpeed = 0;

  static const minZoom = 0.7, maxZoom = 5.0;

  /// How close a chosen star is seen.
  static const starZoom = 2.5;

  /// From the eye to the point looked at; the galaxy's radius is 1.
  static const distance = 2.8;
  static const _maxPitch = 1.4;

  (double, double, double, double)? _goal;

  bool get flying => _goal != null;

  /// Turns with a finger that moved by [delta] on a screen of [size].
  void drag(Offset delta, Size size) {
    final perPixel = 2.6 / math.max(1, size.shortestSide) / math.sqrt(zoom);
    turn(delta.dx * perPixel, delta.dy * perPixel);
  }

  void turn(double byYaw, double byPitch) {
    yaw = (yaw + byYaw) % (2 * math.pi);
    pitch = (pitch + byPitch).clamp(-_maxPitch, _maxPitch);
  }

  void fling(Offset velocity, Size size) {
    final perPixel = 2.6 / math.max(1, size.shortestSide) / math.sqrt(zoom);
    yawSpeed = (velocity.dx * perPixel).clamp(-6, 6);
    pitchSpeed = (velocity.dy * perPixel).clamp(-4, 4);
  }

  void hold() {
    yawSpeed = pitchSpeed = 0;
  }

  void zoomTo(double value) {
    zoom = value.clamp(minZoom, maxZoom);
    _goal = null;
  }

  /// Flies to [star], or back to the whole galaxy; at once when [jump].
  void look(GalaxyStar? star, {bool jump = false}) {
    hold();
    final goal = star == null
        ? (0.0, 0.0, 0.0, 1.0)
        : (star.x, star.y, star.z, math.max(zoom, starZoom));
    if (jump) {
      _land(goal);
    } else {
      _goal = goal;
    }
  }

  void _land((double, double, double, double) goal) {
    tx = goal.$1;
    ty = goal.$2;
    tz = goal.$3;
    zoom = goal.$4;
    _goal = null;
  }

  /// Moves on by [dt] seconds; false when nothing moves any more.
  bool tick(double dt) {
    var moving = false;
    if (yawSpeed != 0 || pitchSpeed != 0) {
      turn(yawSpeed * dt, pitchSpeed * dt);
      final slow = math.exp(-dt * 2.6);
      yawSpeed *= slow;
      pitchSpeed *= slow;
      if (yawSpeed.abs() + pitchSpeed.abs() < 0.01) hold();
      moving = true;
    }
    if (_goal case (final x, final y, final z, final goalZoom)) {
      final part = 1 - math.exp(-dt * 5);
      tx += (x - tx) * part;
      ty += (y - ty) * part;
      tz += (z - tz) * part;
      zoom += (goalZoom - zoom) * part;
      if ((x - tx).abs() + (y - ty).abs() + (z - tz).abs() < 0.002 &&
          (goalZoom - zoom).abs() < 0.004) {
        _land((x, y, z, goalZoom));
      }
      moving = true;
    }
    return moving;
  }

  /// The place of the point ([x], [y], [z]) on a screen of [size] whose
  /// centre of interest is [center], or null behind the eye.
  GalaxyPoint? project(double x, double y, double z, Size size, Offset center) {
    final px = x - tx, py = y - ty, pz = z - tz;
    final cosY = math.cos(yaw), sinY = math.sin(yaw);
    final cosP = math.cos(pitch), sinP = math.sin(pitch);
    final rx = px * cosY + pz * sinY;
    final z1 = -px * sinY + pz * cosY;
    final ry = py * cosP - z1 * sinP;
    final rz = py * sinP + z1 * cosP;
    final depth = distance - rz;
    if (depth < 0.35) return null;
    final scale = distance / depth;
    final radius =
        math.min(size.width * 0.46, size.height * 0.4) * zoom * scale;
    return (
      at: center + Offset(rx * radius, ry * radius),
      scale: scale,
      near: ((rz + 1.2) / 2.4).clamp(0.0, 1.0),
    );
  }
}

/// The star under a finger at [at]: the closest one within reach, the one
/// in front first when several are; -1 when there is none.
int galaxyStarAt(
  Offset at,
  List<GalaxyPoint?> points,
  double Function(int star) radiusOf, {
  double reach = 26,
}) {
  var best = -1;
  var bestScore = double.infinity;
  for (var i = 0; i < points.length; i++) {
    final point = points[i];
    if (point == null) continue;
    final d = (point.at - at).distance;
    if (d > math.max(reach, radiusOf(i))) continue;
    final score = d - point.near * 14 - radiusOf(i) * 0.4;
    if (score < bestScore) {
      best = i;
      bestScore = score;
    }
  }
  return best;
}
