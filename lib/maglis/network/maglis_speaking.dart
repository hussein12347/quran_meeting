import 'dart:math';
import 'package:flutter_webrtc/flutter_webrtc.dart' show StatsReport;

/// Reads how loud a voice is from what one connection reports about it.
class MaglisVoiceMeter {
  /// An average over more seconds than this tells nothing about now.
  static const double _longest = 2;

  /// The totals of the last look, by report.
  final Map<String, ({double energy, double seconds})> _totals = {};

  /// Some platforms send numbers as text.
  static double? _number(Object? value) => switch (value) {
        final num number => number.toDouble(),
        final String text => double.tryParse(text),
        _ => null,
      };

  /// From 0 to 1, or null for what is no voice or does not say. Where the level
  /// itself is missing it comes from the energy since the last look.
  double? read(StatsReport report) {
    final values = report.values;
    if ((values['kind'] ?? values['mediaType'] ?? 'audio') != 'audio') {
      return null;
    }
    if (_number(values['audioLevel']) case final level?) return level;
    final energy = _number(values['totalAudioEnergy']);
    final seconds = _number(values['totalSamplesDuration']);
    if (energy == null || seconds == null) return null;
    final before = _totals[report.id];
    _totals[report.id] = (energy: energy, seconds: seconds);
    if (before == null) return null;
    final time = seconds - before.seconds;
    if (time < 0 || time > _longest) return null;
    return time == 0 ? 0 : sqrt(max(0, energy - before.energy) / time);
  }
}

/// Tells from how loud everyone is who is speaking, and which of the others the
/// large picture is for. Counts looks instead of time, so a clock that is set
/// back changes nothing.
class MaglisSpeaking {
  /// A silent room is never quite silent, so beginning takes more than going
  /// on.
  static const double _start = 0.02, _stop = 0.01;

  /// Quiet looks until somebody has stopped: words have pauses between them.
  static const int _patience = 2;

  /// Loud looks until the large picture follows. A cough is over by then.
  static const int _convincing = 3;

  final String _ownId;
  final Map<String, ({int lastLoud, int loudLooks})> _speaking = {};
  int _looks = 0;
  String? _main;

  MaglisSpeaking(this._ownId);

  /// Everyone who is speaking, ourselves included.
  Set<String> get speakers => Set.unmodifiable(_speaking.keys);

  /// Which of the others spoke last, and did not only make a noise.
  String? get main => _main;

  /// Before each round of asking how loud everyone is.
  void nextLook() {
    _speaking.removeWhere((_, voice) => _looks - voice.lastLoud >= _patience);
    _looks++;
    _chooseMain();
  }

  void hear(String id, double level) {
    final voice = _speaking[id];
    if (!(level >= (voice == null ? _start : _stop))) return;
    // Every connection reports our own voice.
    if (voice?.lastLoud == _looks) return;
    _speaking[id] = (lastLoud: _looks, loudLooks: (voice?.loudLooks ?? 0) + 1);
    _chooseMain();
  }

  /// They are muted now.
  void silence(String id) => _speaking.remove(id);

  /// Nobody listens for now. Who spoke last stays known.
  void silenceAll() => _speaking.clear();

  void leave(String id) {
    _speaking.remove(id);
    if (_main != id) return;
    _main = null;
    _chooseMain();
  }

  /// Stays with whoever is still speaking.
  void _chooseMain() {
    if (_speaking.containsKey(_main)) return;
    var most = _convincing - 1;
    _speaking.forEach((id, voice) {
      if (id == _ownId || voice.loudLooks <= most) return;
      most = voice.loudLooks;
      _main = id;
    });
  }
}
