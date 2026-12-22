/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.2 « Galaxie »: the library as a galaxy. One star per artist,
/// bigger with their songs and listens; artists who sing together or share
/// a playlist pull each other, and the groups they make are constellations.
///
/// No widget and no network here: the same library gives the same galaxy.
library;

import 'dart:math' as math;

import 'package:musify/ongaku/reco/taste_signals.dart'
    show songArtistKeys, songArtists;
import 'package:musify/ongaku/sources/source_ids.dart' show ondeaSourceOf;

/// The most stars shown (the artists with the most weight).
const galaxyMaxStars = 160;

/// A playlist longer than this says nothing about who goes with whom.
const _maxPlaylist = 80;

/// The links kept for each star, when the others can do without more.
const _linksPerStar = 3;

class GalaxyStar {
  GalaxyStar({
    required this.key,
    required this.name,
    required this.songs,
    required this.weight,
  });

  final String key;
  final String name;

  /// Their songs in the library, each once.
  final List<Map> songs;
  final double weight;

  /// The size among the stars: 0 (smallest) to 1 (biggest).
  double size = 0;

  /// The place, within a ball of radius 1 a little flattened.
  double x = 0, y = 0, z = 0;

  /// The constellation, or -1 for a lone star.
  int constellation = -1;
}

class GalaxyLink {
  const GalaxyLink(this.a, this.b, this.strength);

  /// Indexes in [Galaxy.stars].
  final int a, b;
  final double strength;
}

class Galaxy {
  const Galaxy(this.stars, this.links, this.constellations);

  static const empty = Galaxy([], [], []);

  /// The biggest first.
  final List<GalaxyStar> stars;
  final List<GalaxyLink> links;

  /// The stars of each constellation, the biggest first.
  final List<List<int>> constellations;

  bool get isEmpty => stars.isEmpty;

  int indexOf(String key) => stars.indexWhere((s) => s.key == key);

  /// The stars linked to [star], the closest first.
  List<int> neighbours(int star) {
    final own = [
      for (final link in links)
        if (link.a == star || link.b == star) link,
    ]..sort((a, b) => b.strength.compareTo(a.strength));
    return [
      for (final link in own)
        if (link.a == star) link.b else link.a,
    ];
  }

  /// The songs of [star]'s constellation, or its own when it is alone.
  List<Map> constellationSongs(int star) {
    final group = stars[star].constellation;
    if (group < 0) return stars[star].songs;
    return [for (final i in constellations[group]) ...stars[i].songs];
  }
}

/// Reads a library bit by bit (a big one takes a moment: the page adds it
/// in small steps between two frames), then lays the galaxy out.
class GalaxyBuilder {
  final _ids = <String>{};
  final _songs = <String, List<Map>>{};
  final _names = <String, Map<String, int>>{};
  final _pairs = <(String, String), double>{};

  void _link(String a, String b, double strength) {
    if (a == b) return;
    final pair = a.compareTo(b) < 0 ? (a, b) : (b, a);
    _pairs[pair] = (_pairs[pair] ?? 0) + strength;
  }

  /// A song of the library; radios and podcasts are not music artists.
  void addSong(Map song) {
    final id = song['ytid']?.toString() ?? '';
    if (id.isEmpty ||
        song['isLive'] == true ||
        ondeaSourceOf(id) == 'podcast' ||
        !_ids.add(id)) {
      return;
    }
    final keys = songArtistKeys(song);
    if (keys.isEmpty) return;
    (_songs[keys.first] ??= []).add(song);
    final name = songArtists(song).first;
    final names = _names[keys.first] ??= {};
    names[name] = (names[name] ?? 0) + 1;
    // Singing together says more than being in the same playlist.
    for (final guest in keys.skip(1)) {
      _link(keys.first, guest, 1);
    }
  }

  /// A playlist: its artists go together, the more so when they are few.
  void addPlaylist(Iterable songs) {
    final keys = <String>{};
    var count = 0;
    for (final song in songs) {
      if (song is! Map) continue;
      if (++count > _maxPlaylist) return;
      final artists = songArtistKeys(song);
      if (artists.isNotEmpty) keys.add(artists.first);
    }
    final list = keys.toList();
    if (list.length < 2) return;
    final strength = 1 / (list.length - 1);
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        _link(list[i], list[j], strength);
      }
    }
  }

  /// The galaxy of what was added. [scores]: how much each artist (by key)
  /// is listened to, when known.
  Galaxy build({
    Map<String, double> scores = const {},
    int limit = galaxyMaxStars,
  }) {
    final stars =
        [
          for (final MapEntry(:key, value: songs) in _songs.entries)
            GalaxyStar(
              key: key,
              name: _nameOf(key),
              songs: songs,
              weight:
                  math.sqrt(songs.length) +
                  math.log(1 + math.max(0, scores[key] ?? 0)),
            ),
        ]..sort((a, b) {
          final byWeight = b.weight.compareTo(a.weight);
          return byWeight != 0 ? byWeight : a.key.compareTo(b.key);
        });
    if (stars.isEmpty) return Galaxy.empty;
    if (stars.length > limit) stars.removeRange(limit, stars.length);
    final smallest = stars.last.weight;
    final range = stars.first.weight - smallest;
    for (final star in stars) {
      star.size = range <= 0 ? 0.5 : (star.weight - smallest) / range;
    }
    final all = _all(stars);
    final constellations = _group(stars, all);
    final links = _figures(stars, all);
    _place(stars, links);
    return Galaxy(stars, links, constellations);
  }

  /// The way an artist's name is written most often.
  String _nameOf(String key) {
    final names = _names[key]!.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return names.first.key;
  }

  /// Every pair of stars that go together, the strongest first.
  List<GalaxyLink> _all(List<GalaxyStar> stars) {
    final index = {for (var i = 0; i < stars.length; i++) stars[i].key: i};
    return [
      for (final MapEntry(key: (a, b), value: strength) in _pairs.entries)
        if ((index[a], index[b]) case (final int i, final int j))
          GalaxyLink(math.min(i, j), math.max(i, j), strength),
    ]..sort((x, y) {
      final byStrength = y.strength.compareTo(x.strength);
      if (byStrength != 0) return byStrength;
      return x.a != y.a ? x.a.compareTo(y.a) : x.b.compareTo(y.b);
    });
  }

  /// The links kept: they join the stars of a constellation without a
  /// loop, as on a map of the sky, the strongest first. Artists who sing
  /// together stay linked from one constellation to another.
  static List<GalaxyLink> _figures(
    List<GalaxyStar> stars,
    List<GalaxyLink> all,
  ) {
    final count = List.filled(stars.length, 0);
    final root = List.generate(stars.length, (i) => i);
    int rootOf(int i) {
      var at = i;
      while (root[at] != at) {
        at = root[at] = root[root[at]];
      }
      return at;
    }

    final kept = <GalaxyLink>[];
    void keep(GalaxyLink link) {
      count[link.a]++;
      count[link.b]++;
      kept.add(link);
    }

    // A second pass without the limit joins what the first left apart.
    for (final most in [_linksPerStar, stars.length]) {
      for (final link in all) {
        if (stars[link.a].constellation != stars[link.b].constellation ||
            count[link.a] >= most ||
            count[link.b] >= most) {
          continue;
        }
        final a = rootOf(link.a), b = rootOf(link.b);
        if (a == b) continue;
        root[a] = b;
        keep(link);
      }
    }
    final away = List.filled(stars.length, 0);
    for (final link in all) {
      if (link.strength < 1) break;
      if (stars[link.a].constellation == stars[link.b].constellation ||
          away[link.a] > 0 ||
          away[link.b] > 0) {
        continue;
      }
      away[link.a]++;
      away[link.b]++;
      keep(link);
    }
    return kept;
  }

  /// The groups the stars make: each star, then each group, joins the one
  /// it has more to do with than chance would (Louvain's method). A star
  /// with no link stays alone.
  static List<List<int>> _group(List<GalaxyStar> stars, List<GalaxyLink> all) {
    var total = 0.0;
    for (final link in all) {
      total += link.strength;
    }
    var members = List.generate(stars.length, (i) => [i]);
    var links = [for (final l in all) (l.a, l.b, l.strength)];
    for (var level = 0; level < 6 && links.isNotEmpty; level++) {
      final n = members.length;
      final near = List.generate(n, (_) => <int, double>{});
      final degree = List<double>.filled(n, 0);
      for (final (a, b, strength) in links) {
        degree[a] += strength;
        degree[b] += strength;
        if (a == b) continue;
        near[a][b] = (near[a][b] ?? 0) + strength;
        near[b][a] = (near[b][a] ?? 0) + strength;
      }
      final label = List.generate(n, (i) => i);
      final weight = [...degree];
      var changed = false;
      for (var round = 0; round < 20; round++) {
        var moved = false;
        for (var i = 0; i < n; i++) {
          if (near[i].isEmpty) continue;
          final votes = <int, double>{label[i]: 0};
          for (final MapEntry(key: other, value: strength) in near[i].entries) {
            votes[label[other]] = (votes[label[other]] ?? 0) + strength;
          }
          weight[label[i]] -= degree[i];
          double gain(int group) =>
              votes[group]! - degree[i] * weight[group] / (2 * total);
          var best = label[i];
          for (final group in votes.keys) {
            if (gain(group) > gain(best) + 1e-9) best = group;
          }
          weight[best] += degree[i];
          if (best != label[i]) {
            label[i] = best;
            moved = changed = true;
          }
        }
        if (!moved) break;
      }
      if (!changed) break;
      final place = <int, int>{};
      for (final group in label) {
        place.putIfAbsent(group, () => place.length);
      }
      final joined = List.generate(place.length, (_) => <int>[]);
      for (var i = 0; i < n; i++) {
        joined[place[label[i]]!].addAll(members[i]);
      }
      members = joined;
      links = [
        for (final (a, b, strength) in links)
          (place[label[a]]!, place[label[b]]!, strength),
      ];
    }
    final constellations =
        [
          for (final group in members)
            if (group.length > 1) group..sort(),
        ]..sort((a, b) {
          final byLength = b.length.compareTo(a.length);
          return byLength != 0 ? byLength : a.first.compareTo(b.first);
        });
    for (var c = 0; c < constellations.length; c++) {
      for (final i in constellations[c]) {
        stars[i].constellation = c;
      }
    }
    return constellations;
  }

  /// Links pull, every star pushes the others away, the centre holds them
  /// all; it cools down until the galaxy stands still.
  static void _place(List<GalaxyStar> stars, List<GalaxyLink> links) {
    final n = stars.length;
    if (n == 1) return;
    // Start evenly on nested spheres, the biggest near the centre.
    final golden = math.pi * (3 - math.sqrt(5));
    for (var i = 0; i < n; i++) {
      final height = 1 - 2 * (i + 0.5) / n;
      final ring = math.sqrt(1 - height * height);
      final radius = 0.35 + 0.65 * math.pow(i / n, 1 / 3);
      // The order is by size: spread the neighbours in order all around.
      final angle = golden * i * 7;
      stars[i]
        ..x = ring * math.cos(angle) * radius
        ..y = height * radius
        ..z = ring * math.sin(angle) * radius;
    }
    final k = 1.5 / math.pow(n, 1 / 3);
    final dx = List<double>.filled(n, 0);
    final dy = List<double>.filled(n, 0);
    final dz = List<double>.filled(n, 0);
    const rounds = 90;
    for (var round = 0; round < rounds; round++) {
      for (var i = 0; i < n; i++) {
        dx[i] = -stars[i].x * 0.9;
        dy[i] = -stars[i].y * 0.9;
        dz[i] = -stars[i].z * 0.9;
      }
      for (var i = 0; i < n; i++) {
        final a = stars[i];
        for (var j = i + 1; j < n; j++) {
          final b = stars[j];
          final ex = a.x - b.x, ey = a.y - b.y, ez = a.z - b.z;
          final d2 = math.max(ex * ex + ey * ey + ez * ez, 1e-4);
          // Far stars do not feel each other: groups stay apart but near.
          final push = k * k / d2 * 0.55;
          dx[i] += ex * push;
          dy[i] += ey * push;
          dz[i] += ez * push;
          dx[j] -= ex * push;
          dy[j] -= ey * push;
          dz[j] -= ez * push;
        }
      }
      for (final link in links) {
        final a = stars[link.a], b = stars[link.b];
        final ex = a.x - b.x, ey = a.y - b.y, ez = a.z - b.z;
        final d = math.sqrt(ex * ex + ey * ey + ez * ez);
        final pull = d / k * (0.9 + math.min(link.strength, 2));
        dx[link.a] -= ex * pull;
        dy[link.a] -= ey * pull;
        dz[link.a] -= ez * pull;
        dx[link.b] += ex * pull;
        dy[link.b] += ey * pull;
        dz[link.b] += ez * pull;
      }
      final step = 0.12 * (1 - round / rounds) + 0.004;
      for (var i = 0; i < n; i++) {
        final d = math.sqrt(dx[i] * dx[i] + dy[i] * dy[i] + dz[i] * dz[i]);
        if (d < 1e-9) continue;
        final move = math.min(d, step) / d;
        stars[i]
          ..x += dx[i] * move
          ..y += dy[i] * move
          ..z += dz[i] * move;
      }
    }
    // Centred, the farthest star at 1.
    var cx = 0.0, cy = 0.0, cz = 0.0;
    for (final star in stars) {
      cx += star.x / n;
      cy += star.y / n;
      cz += star.z / n;
    }
    var far = 1e-6;
    for (final star in stars) {
      star
        ..x -= cx
        ..y = (star.y - cy) * 0.8
        ..z -= cz;
      far = math.max(
        far,
        math.sqrt(star.x * star.x + star.y * star.y + star.z * star.z),
      );
    }
    for (final star in stars) {
      star
        ..x /= far
        ..y /= far
        ..z /= far;
    }
  }
}
