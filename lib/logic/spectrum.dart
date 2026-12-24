import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Lee un blob de /meters: cantidad (int32) y valores (int16) en 1/256 de dB,
/// todo little-endian.
List<double> decodeMeterBlob(Uint8List blob) {
  if (blob.length < 4) return const [];
  final bd = ByteData.sublistView(blob);
  final n = math.min(math.max(bd.getInt32(0, Endian.little), 0), (blob.length - 4) ~/ 2);
  return [for (var i = 0; i < n; i++) bd.getInt16(4 + i * 2, Endian.little) / 256];
}

/// Espectro en vivo (RTA) que calcula la consola: 100 bandas de 20 Hz a 20 kHz.
/// Va aparte de AppState para redibujar solo el gráfico.
class Spectrum extends ChangeNotifier {
  static const int bins = 100;
  static const double floorDb = -80;
  static const double _peakFall = 0.35; // dB por cuadro (llegan unos 20 por segundo)
  static const Duration _maxSettle = Duration(milliseconds: 1200);

  List<double> level = const [];
  List<double> peak = const [];
  List<double> _average = const [];

  /// Foto del espectro del canal que se miraba antes, para comparar.
  List<double> frozen = const [];

  /// Nombre del canal de la foto.
  String frozenName = '';

  List<double>? _previous;
  DateTime? _switchedAt;

  /// Posición 0..1 de la banda en el eje de frecuencias (logarítmico).
  static double position(int bin) => bin / (bins - 1);

  /// Saca la foto: el promedio del último par de segundos.
  void freeze(String name) {
    if (_average.isEmpty) return;
    frozen = _average;
    frozenName = name;
    notifyListeners();
  }

  void unfreeze() {
    frozen = const [];
    notifyListeners();
  }

  /// La consola tarda en borrar el espectro del canal anterior (baja unos 20 dB
  /// por segundo). Mientras solo baja, no se muestra: sería el canal equivocado.
  void sourceChanged() {
    _switchedAt = DateTime.now();
    _previous = null;
    level = peak = _average = const [];
    notifyListeners();
  }

  void onBlob(Uint8List blob) {
    final v = decodeMeterBlob(blob);
    if (v.length < bins) return;
    final since = _switchedAt;
    if (since != null) {
      final before = _previous;
      _previous = v;
      var rising = false;
      for (var i = 0; before != null && i < bins; i++) {
        if (v[i] > before[i] + 1) rising = true;
      }
      final silent = v.take(bins).every((x) => x <= floorDb);
      if (!rising && !silent && DateTime.now().difference(since) < _maxSettle) return;
      _switchedAt = null;
    }
    level = v.sublist(0, bins);
    peak = peak.isEmpty
        ? level
        : [for (var i = 0; i < bins; i++) math.max(level[i], peak[i] - _peakFall)];
    _average = _average.isEmpty
        ? level
        : [for (var i = 0; i < bins; i++) _average[i] + (level[i] - _average[i]) * 0.06];
    notifyListeners();
  }

  void clear() {
    _switchedAt = null;
    level = peak = _average = frozen = const [];
    notifyListeners();
  }
}

/// Cómo se ve el RTA. Se guarda en el teléfono.
class RtaPrefs {
  bool on = true;

  /// false = la entrada, como llega del previo; true = la salida, ya procesada.
  bool post = false;
  bool peaks = true;

  /// dB que se suben solo en el dibujo, para ver señales bajas.
  double boost = 10;

  /// Número de fuente corregido a mano para una tira.
  Map<String, int> sources = {};

  Map<String, dynamic> toJson() =>
      {'on': on, 'post': post, 'peaks': peaks, 'boost': boost, 'sources': sources};

  static RtaPrefs fromJson(Map<String, dynamic> j) => RtaPrefs()
    ..on = j['on'] as bool? ?? true
    ..post = j['post'] as bool? ?? false
    ..peaks = j['peaks'] as bool? ?? true
    ..boost = (j['boost'] as num?)?.toDouble() ?? 10
    ..sources = ((j['sources'] as Map?) ?? {}).map((k, v) => MapEntry(k as String, v as int));
}
