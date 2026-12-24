import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../x18/strip_ids.dart';
import 'spectrum.dart';

/// Niveles de cada tira, para los vúmetros.
///
/// Formato y orden según el documento oficial del protocolo (ver CLAUDE.md).
/// Va aparte de AppState para redibujar solo los LEDs y no toda la pantalla.
class Meters extends ChangeNotifier {
  static const double floorDb = -60;
  static const double _fallPerFrame = 1.6;
  static const int _peakHoldFrames = 20;

  final Map<String, double> _level = {};
  final Map<String, double> _peak = {};
  final Map<String, int> _hold = {};

  /// Blob: cantidad (int32) y valores (int16), little-endian, en 1/256 de dB.
  /// Orden: canales 1..16, Aux L/R, retornos de FX 1..4 L/R, buses 1..6,
  /// envíos a FX 1..4, Main L/R, Monitor L/R.
  void onBlob(Uint8List blob) {
    if (blob.length < 4) return;
    final bd = ByteData.sublistView(blob);
    final n = math.min(bd.getInt32(0, Endian.little), (blob.length - 4) ~/ 2);
    void read(String id, int i, [int count = 1]) {
      if (i + count > n) return;
      var db = -128.0;
      for (var k = i; k < i + count; k++) {
        db = math.max(db, bd.getInt16(4 + k * 2, Endian.little) / 256);
      }
      _update(id, db);
    }

    for (var i = 0; i < 16; i++) {
      read('${i + 1}'.padLeft(2, '0'), i);
    }
    read('aux', 16, 2);
    for (var i = 0; i < 4; i++) {
      read('rtn${i + 1}', 18 + i * 2, 2);
      read('fxs${i + 1}', 32 + i);
    }
    for (var i = 0; i < 6; i++) {
      read('bus${i + 1}', 26 + i);
    }
    read('lr', 36, 2);
    _remember();
    notifyListeners();
  }

  final Map<String, double> _gate = {};
  final Map<String, double> _dyn = {};

  /// Cuántos dB está bajando la puerta o el compresor (siempre positivo).
  double reduction(String id, {required bool gate}) => (gate ? _gate : _dyn)[id] ?? 0;

  /// OJO: el documento no aclara el signo; se toma el valor absoluto.
  void onDynBlob(Uint8List blob) {
    final v = decodeMeterBlob(blob);
    if (v.length < 39) return;
    double db(int i) => v[i] <= -127 ? 0 : math.min(v[i].abs(), 60);
    for (var i = 0; i < 16; i++) {
      _gate[kMicChannels[i]] = db(i);
      _dyn[kMicChannels[i]] = db(16 + i);
    }
    for (var i = 0; i < 6; i++) {
      _dyn[kBuses[i]] = db(32 + i);
    }
    _dyn['lr'] = db(38);
    notifyListeners();
  }

  /// Unos 8 segundos (llegan cerca de 20 cuadros por segundo).
  static const int historyFrames = 160;
  final Map<String, double> _raw = {};
  final List<({double level, double gate, double dyn})> _history = [];
  String? _tracked;

  /// Empieza a guardar la historia de una tira, para dibujar la onda que pasa.
  void track(String? id) {
    if (id == _tracked) return;
    _tracked = id;
    _history.clear();
  }

  /// Últimos cuadros de la tira seguida, del más viejo al más nuevo.
  List<({double level, double gate, double dyn})> historyOf(String id) =>
      id == _tracked ? _history : const [];

  void _remember() {
    final id = _tracked;
    final level = _raw[id];
    if (id == null || level == null) return;
    if (_history.length >= historyFrames) _history.removeAt(0);
    _history.add((level: level, gate: _gate[id] ?? 0, dyn: _dyn[id] ?? 0));
  }

  void _update(String id, double db) {
    _raw[id] = db;
    _level[id] = math.max(db, (_level[id] ?? -128) - _fallPerFrame);
    final hold = _hold[id] ?? 0;
    if (db >= (_peak[id] ?? -128) || hold <= 0) {
      _peak[id] = db;
      _hold[id] = _peakHoldFrames;
    } else {
      _hold[id] = hold - 1;
    }
  }

  double level(List<String> ids) => _max(_level, ids);
  double peak(List<String> ids) => _max(_peak, ids);

  static double _max(Map<String, double> m, List<String> ids) =>
      ids.fold(-128.0, (a, id) => math.max(a, m[id] ?? -128));

  /// dBFS -> altura 0..1 en el vúmetro.
  static double position(double db) => (1 - db / floorDb).clamp(0.0, 1.0).toDouble();

  void clear() {
    _level.clear();
    _peak.clear();
    _hold.clear();
    _gate.clear();
    _dyn.clear();
    _raw.clear();
    _history.clear();
    notifyListeners();
  }
}
