import 'dart:math' as math;

/// Conversión de valores OSC (0..1) a unidades reales, y curvas para dibujar.
double linValue(double x, double min, double max) => min + (max - min) * x;
double logValue(double x, double min, double max) => min * math.exp(math.log(max / min) * x);

const List<double> kDynRatios = [1.1, 1.3, 1.5, 2, 2.5, 3, 4, 5, 7, 10, 20, 100];

enum EqType { lowCut, lowShelf, peak, vintage, highShelf, highCut }

class EqBand {
  const EqBand(this.type, this.freq, this.gain, this.q);

  /// Valores tal cual llegan de la consola. El Q va al revés: 0 = 10, 1 = 0.3.
  factory EqBand.fromOsc(int type, double f, double g, double q) => EqBand(
        EqType.values[type.clamp(0, EqType.values.length - 1)],
        logValue(f, 20, 20000),
        linValue(g, -15, 15),
        logValue(1 - q, 0.3, 10),
      );

  final EqType type;
  final double freq;
  final double gain;
  final double q;

  /// Respuesta en dB a la frecuencia [f] (filtros RBJ a 48 kHz).
  double response(double f) {
    const fs = 48000.0;
    final w0 = 2 * math.pi * freq / fs;
    final cw = math.cos(w0);
    // Los shelf no usan el Q: con él aparecían pozos y jorobas que no existen. Así queda igual
    // que el dibujo de Mixing Station (comparado con el BASS de el autor, 2026-12-17).
    final shelf = type == EqType.lowShelf || type == EqType.highShelf;
    final alpha = math.sin(w0) / (2 * (shelf ? math.sqrt1_2 : q));
    final a = math.pow(10, gain / 40).toDouble();
    final sq = 2 * math.sqrt(a) * alpha;
    final (double b0, double b1, double b2, double a0, double a1, double a2) = switch (type) {
      EqType.peak || EqType.vintage => (
          1 + alpha * a,
          -2 * cw,
          1 - alpha * a,
          1 + alpha / a,
          -2 * cw,
          1 - alpha / a,
        ),
      EqType.lowShelf => (
          a * ((a + 1) - (a - 1) * cw + sq),
          2 * a * ((a - 1) - (a + 1) * cw),
          a * ((a + 1) - (a - 1) * cw - sq),
          (a + 1) + (a - 1) * cw + sq,
          -2 * ((a - 1) + (a + 1) * cw),
          (a + 1) + (a - 1) * cw - sq,
        ),
      EqType.highShelf => (
          a * ((a + 1) + (a - 1) * cw + sq),
          -2 * a * ((a - 1) + (a + 1) * cw),
          a * ((a + 1) + (a - 1) * cw - sq),
          (a + 1) - (a - 1) * cw + sq,
          2 * ((a - 1) - (a + 1) * cw),
          (a + 1) - (a - 1) * cw - sq,
        ),
      EqType.lowCut => _cut(cw, 1),
      EqType.highCut => _cut(cw, -1),
    };
    final w = 2 * math.pi * f / fs;
    double mag2(double c0, double c1, double c2) {
      final re = c0 + c1 * math.cos(w) + c2 * math.cos(2 * w);
      final im = c1 * math.sin(w) + c2 * math.sin(2 * w);
      return re * re + im * im;
    }

    return 10 * math.log(math.max(mag2(b0, b1, b2) / mag2(a0, a1, a2), 1e-9)) / math.ln10;
  }

  /// Cortes de 12 dB por octava (no usan el Q). [side]: 1 = graves, -1 = agudos.
  static (double, double, double, double, double, double) _cut(double cw, int side) {
    final alpha = math.sqrt(1 - cw * cw) / math.sqrt2;
    final s = 1 + side * cw;
    return (s / 2, -side * s, s / 2, 1 + alpha, -2 * cw, 1 - alpha);
  }
}

/// Salida en dB de la puerta para una entrada [db].
/// [mode]: 0..2 = expansor 1:2, 1:3, 1:4; 3 = gate; 4 = ducker.
double gateOutput(double db, {required int mode, required double thr, required double range}) {
  final below = db < thr;
  if (mode == 4) return below ? db : db - range;
  if (!below) return db;
  if (mode == 3) return db - range;
  return math.max(thr - (thr - db) * (mode + 2), db - range);
}

/// Salida en dB del compresor (modo 0) o expansor (modo 1). La rodilla (0..5) es un
/// dibujo aproximado: la consola no documenta cuántos dB abarca cada paso.
double dynOutput(double db,
    {required int mode, required double thr, required double ratio, required double gain, int knee = 0}) {
  final half = knee * 2.5;
  if (mode == 0 && half > 0 && (db - thr).abs() < half) {
    final over = db - thr + half;
    return db + (1 / ratio - 1) * over * over / (4 * half) + gain;
  }
  if (mode == 1) return (db < thr ? thr - (thr - db) * ratio : db) + gain;
  return (db > thr ? thr + (db - thr) / ratio : db) + gain;
}
