/// قياس اللاتنسي: كل مرحلة بتتسجل هنا بالمللي ثانية.
class Stage {
  static const wake = 'wake';
  static const verify = 'verify';
  static const stt = 'stt';
  static const intent = 'intent';
  static const brain = 'brain';
  static const tts = 'tts';
  static const total = 'total';
  static const hand = 'hand';
}

class LatencyLog {
  LatencyLog._();
  static final LatencyLog i = LatencyLog._();
  final Map<String, List<int>> _samples = <String, List<int>>{};
  final Map<String, int> _last = <String, int>{};

  void add(String stage, int ms) {
    (_samples[stage] ??= <int>[]).add(ms);
    if (_samples[stage]!.length > 50) _samples[stage]!.removeAt(0);
    _last[stage] = ms;
  }

  int? last(String stage) => _last[stage];

  int? median(String stage) {
    final s = _samples[stage];
    if (s == null || s.isEmpty) return null;
    final c = List<int>.from(s)..sort();
    return c[c.length ~/ 2];
  }

  int? p90(String stage) {
    final s = _samples[stage];
    if (s == null || s.isEmpty) return null;
    final c = List<int>.from(s)..sort();
    return c[((c.length - 1) * 0.9).round()];
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        for (final e in _samples.entries)
          e.key: <String, dynamic>{
            'n': e.value.length,
            'median_ms': median(e.key),
            'p90_ms': p90(e.key),
            'last_ms': _last[e.key],
          }
      };

  void clear() {
    _samples.clear();
    _last.clear();
  }
}
