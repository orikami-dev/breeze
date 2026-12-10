import 'package:musify/ongaku/ensemble/ensemble_player.dart';

/// A player on a simulated clock: loads in [loadMs], lands [seekLagMs]
/// late after a seek (the stream buffers), drifts by [skewPpm].
class FakePlayer implements EnsemblePlayer {
  FakePlayer(this.now, {this.loadMs = 900, this.seekLagMs = 220});

  final int Function() now; // ms
  final int loadMs;
  final int seekLagMs;
  double skewPpm = 0;

  Map? song;
  bool _playing = false;
  int _readyAt = 0;
  double _posMs = 0;
  int _lastMs = 0;
  double _speed = 1;
  int seeks = 0;
  int loads = 0;
  final List<double> speeds = [];

  void advance() {
    final t = now();
    if (_playing && t > _readyAt) {
      final from = _lastMs > _readyAt ? _lastMs : _readyAt;
      _posMs += (t - from) * _speed * (1 + skewPpm / 1e6);
    }
    _lastMs = t;
  }

  @override
  Map? get currentSong => song;
  @override
  List<Map> get upcoming => const [];
  @override
  bool get playing => _playing;
  @override
  bool get ready => now() >= _readyAt;
  @override
  Duration get position {
    advance();
    return Duration(microseconds: (_posMs * 1000).round());
  }

  @override
  double get speed => _speed;
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> play() async {
    advance();
    _playing = true;
  }

  @override
  Future<void> pause() async {
    advance();
    _playing = false;
  }

  @override
  Future<void> seek(Duration position) async {
    advance();
    seeks++;
    _posMs = position.inMicroseconds / 1000;
    _readyAt = now() + seekLagMs;
  }

  @override
  Future<void> setSpeed(double speed) async {
    advance();
    _speed = speed;
    speeds.add(speed);
  }

  @override
  Future<void> next() async {}
  @override
  Future<void> previous() async {}
  @override
  Future<void> playQueue(List<Map> songs) async {
    advance();
    loads++;
    song = songs.first;
    _posMs = 0;
    _playing = true;
    _readyAt = now() + loadMs;
  }

  @override
  Future<void> insertAfter(Map song, Set<String> after) async {}
  @override
  Future<void> removeUpcoming(String songId) async {}
  @override
  EnsembleQueueSnapshot? snapshot() => null;
  @override
  Future<void> restore(EnsembleQueueSnapshot snapshot) async {}
}
