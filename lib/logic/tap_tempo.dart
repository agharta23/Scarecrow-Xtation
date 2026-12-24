/// Calcula el tiempo entre toques para el botón TAP.
class TapTempo {
  /// Si pasa más que esto entre dos toques, se empieza de nuevo.
  static const int maxGapMs = 3000;

  /// Dos toques más juntos que esto son un rebote del dedo: se ignoran.
  static const int minGapMs = 100;

  /// Cuántos intervalos se promedian.
  static const int maxIntervals = 4;

  int? _last;
  final List<int> _intervals = [];

  /// Registra un toque en el instante [nowMs]. Devuelve el promedio en ms,
  /// o null si todavía hace falta otro toque.
  double? tap(int nowMs) {
    final last = _last;
    if (last == null || nowMs - last > maxGapMs) {
      _last = nowMs;
      _intervals.clear();
      return null;
    }
    final gap = nowMs - last;
    if (gap < minGapMs) return average;
    _last = nowMs;
    final avg = average;
    // Cambio grande de tempo: es otro tema, no promediar con lo viejo.
    if (avg != null && (gap - avg).abs() > avg * 0.12) _intervals.clear();
    _intervals.add(gap);
    if (_intervals.length > maxIntervals) _intervals.removeAt(0);
    return average;
  }

  double? get average => _intervals.isEmpty
      ? null
      : _intervals.reduce((a, b) => a + b) / _intervals.length;
}
