import 'dart:math' as math;

/// Escala de faders/envíos de la X18 (igual que X32): valor OSC 0..1 <-> dB.
/// 0.0 = -inf, 0.0625 = -60 dB, 0.25 = -30 dB, 0.5 = -10 dB, 0.75 = 0 dB, 1.0 = +10 dB.
const double kMaxDb = 10.0;
const double kMinDb = -90.0;

double levelToDb(double f) {
  if (f <= 0) return double.negativeInfinity;
  if (f >= 0.5) return f * 40 - 30;
  if (f >= 0.25) return f * 80 - 50;
  if (f >= 0.0625) return f * 160 - 70;
  return f * 480 - 90;
}

double dbToLevel(double db) {
  if (db.isNaN || db <= kMinDb) return 0;
  double f;
  if (db < -60) {
    f = (db + 90) / 480;
  } else if (db < -30) {
    f = (db + 70) / 160;
  } else if (db < -10) {
    f = (db + 50) / 80;
  } else {
    f = (db + 30) / 40;
  }
  return f.clamp(0.0, 1.0).toDouble();
}

bool isOff(double db) => db.isInfinite && db < 0 || db <= kMinDb;

/// Nivel de un canal = su "trim" dentro del grupo + la posición del fader de grupo.
/// Los dos en dB. Se limita a +10 dB (el máximo de la consola).
double applyGroup(double trimDb, double groupDb) {
  if (isOff(groupDb) || isOff(trimDb)) return double.negativeInfinity;
  return math.min(trimDb + groupDb, kMaxDb);
}

String formatDb(double db) {
  if (isOff(db)) return '-∞';
  final s = cleanFixed(db, 1);
  return db > 0 && s != '0.0' ? '+$s' : s;
}

/// Como `toStringAsFixed`, sin el "-0.0" que queda al redondear (el autor, 2026-12-21: "es medio raro eso").
String cleanFixed(double v, int digits) {
  final s = v.toStringAsFixed(digits);
  return s.startsWith('-') && double.parse(s) == 0 ? s.substring(1) : s;
}
