/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écouter ensemble »: how a guest learns the host's clock.
///
/// Each phone keeps its own monotonic clock ([EnsembleClock]), never the
/// wall clock (it jumps when the network time is set). A guest sends a
/// ping stamped `t0`; the host stamps when it got it (`t1`) and when it
/// answers (`t2`); the guest stamps the answer's arrival (`t3`). As in NTP,
/// `offset = ((t1 - t0) + (t2 - t3)) / 2` and `rtt = (t3 - t0) - (t2 - t1)`.
/// A sample that waited in a queue on the way is asymmetric and wrong, so
/// only the samples with the shortest round trips are kept.
library;

/// The phone's monotonic clock, in microseconds. Its origin is arbitrary;
/// only differences and the estimated offset to the host matter.
class EnsembleClock {
  EnsembleClock._();

  static final Stopwatch _watch = Stopwatch()..start();

  static int nowUs() => _watch.elapsedMicroseconds;
}

/// One ping and its answer, in microseconds.
class ClockSample {
  const ClockSample(this.t0, this.t1, this.t2, this.t3);

  /// Guest sends, host receives, host answers, guest receives.
  final int t0;
  final int t1;
  final int t2;
  final int t3;

  /// Host clock minus guest clock.
  double get offsetUs => ((t1 - t0) + (t2 - t3)) / 2;

  /// Time on the network, the host's own work left out.
  int get rttUs => (t3 - t0) - (t2 - t1);
}

/// Keeps the last samples and gives the offset of the best ones.
class ClockSync {
  ClockSync({this.window = 16, this.maxRttUs = 1500000});

  /// How many recent samples are kept (older ones age out, which also
  /// follows the slow drift of two quartz clocks).
  final int window;

  /// Answers slower than this are thrown away (1.5 s).
  final int maxRttUs;

  final List<ClockSample> _samples = [];

  /// Samples needed before playback follows the host.
  static const int readyAfter = 4;

  int get count => _samples.length;

  bool get ready => _samples.length >= readyAfter;

  /// Adds a sample; returns false when it is impossible or too slow.
  bool add(ClockSample sample) {
    final rtt = sample.rttUs;
    if (rtt < 0 || rtt > maxRttUs) return false;
    if (sample.t2 < sample.t1 || sample.t3 < sample.t0) return false;
    _samples.add(sample);
    if (_samples.length > window) _samples.removeAt(0);
    return true;
  }

  void clear() => _samples.clear();

  List<ClockSample> _best() {
    if (_samples.isEmpty) return const [];
    final sorted = [..._samples]..sort((a, b) => a.rttUs.compareTo(b.rttUs));
    // The quickest quarter, at least one and at most four samples.
    final keep = (sorted.length / 4).ceil().clamp(1, 4);
    return sorted.take(keep).toList();
  }

  /// Host clock minus guest clock, in microseconds; null before any sample.
  double? get offsetUs {
    final best = _best();
    if (best.isEmpty) return null;
    return best.map((s) => s.offsetUs).reduce((a, b) => a + b) / best.length;
  }

  /// The shortest round trip seen, in microseconds.
  int? get bestRttUs => _samples.isEmpty
      ? null
      : _samples.map((s) => s.rttUs).reduce((a, b) => a < b ? a : b);

  /// Half the shortest round trip: how far off the offset may be.
  double? get uncertaintyUs {
    final rtt = bestRttUs;
    return rtt == null ? null : rtt / 2;
  }

  /// A time of the host's clock on this phone's clock.
  int toLocalUs(int hostUs) => (hostUs - (offsetUs ?? 0)).round();

  /// This phone's time on the host's clock.
  int toHostUs(int localUs) => (localUs + (offsetUs ?? 0)).round();
}

/// Where the host's song is at [hostNowUs]: it was at [positionMs] at
/// [atHostUs] and moves at [rate] while it plays.
int expectedPositionMs({
  required int positionMs,
  required int atHostUs,
  required int hostNowUs,
  required bool playing,
  double rate = 1,
}) {
  if (!playing) return positionMs;
  final elapsedMs = (hostNowUs - atHostUs) / 1000 * rate;
  final value = positionMs + elapsedMs;
  return value < 0 ? 0 : value.round();
}
