import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/meters.dart';
import '../x18/channel_params.dart';
import '../x18/curves.dart';
import '../x18/param_store.dart';
import '../x18/strip_ids.dart';
import 'baked.dart';
import 'skin.dart';

/// Curva chica para la tira: lista de puntos 0..1 (x, y hacia arriba).
/// Se compara por valor, así solo se redibuja cuando la curva cambia.
class MiniGraph extends StatelessWidget {
  const MiniGraph({super.key, required this.points, required this.active, this.baseline, this.filled = true});

  final List<double>? points;
  final bool active;

  /// Sin fondo, para poner el espectro atrás.
  final bool filled;

  /// Altura desde la que se rellena (0 = abajo, 0.5 = línea de 0 dB del EQ).
  final double? baseline;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.infinite,
        painter: _CurvePainter(points, active, baseline ?? 0, filled),
      );
}

class _CurvePainter extends CustomPainter {
  const _CurvePainter(this.points, this.active, this.baseline, this.filled);
  final bool filled;
  final List<double>? points;
  final bool active;
  final double baseline;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (filled) canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = Skin.black);
    final base = size.height * (1 - baseline);
    canvas.drawLine(Offset(0, base), Offset(size.width, base),
        Paint()..color = Skin.dim.withValues(alpha: 0.25));
    final p = points;
    if (p == null || p.length < 2) return;
    canvas.save();
    canvas.clipRect(rect);
    final line = Path();
    for (var i = 0; i < p.length; i++) {
      final o = Offset(size.width * i / (p.length - 1), size.height * (1 - p[i]));
      i == 0 ? line.moveTo(o.dx, o.dy) : line.lineTo(o.dx, o.dy);
    }
    final color = active ? Skin.amber : Skin.dim.withValues(alpha: 0.5);
    if (active) {
      final fill = Path.from(line)
        ..lineTo(size.width, base)
        ..lineTo(0, base)
        ..close();
      canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.28));
    }
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CurvePainter old) {
    if (old.active != active || old.baseline != baseline) return true;
    final a = old.points, b = points;
    if (a == null || b == null) return a != b;
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return true;
    }
    return false;
  }
}

const int _n = 40;
const double _floor = -80;
double _norm(double db) => ((db - _floor) / -_floor).clamp(0.0, 1.0).toDouble();

/// Curva de la puerta, o null si todavía no llegaron los valores.
List<double>? gatePoints(ParamStore p, String id) {
  if (!hasGate(id)) return null;
  final b = stripBase(id);
  final mode = p.integer('$b/gate/mode');
  final thr = p.number('$b/gate/thr');
  final range = p.number('$b/gate/range');
  if (mode == null || thr == null || range == null) return null;
  return [
    for (var i = 0; i < _n; i++)
      _norm(gateOutput(_floor * (1 - i / (_n - 1)),
          mode: mode, thr: linValue(thr, -80, 0), range: linValue(range, 3, 60))),
  ];
}

/// Curva del low cut: 0.8 = 0 dB, abajo = -40 dB (dibujo aproximado).
List<double>? lowCutPoints(ParamStore p, String id) {
  final v = p.number('${stripBase(id)}/${kLowCut.path}');
  if (v == null) return null;
  final band = EqBand(EqType.lowCut, kLowCut.toReal(v), 0, 1);
  return [
    for (var i = 0; i < _n; i++)
      (0.8 + band.response(20 * math.pow(1000, i / (_n - 1)).toDouble()) / 50)
          .clamp(0.0, 1.0)
          .toDouble(),
  ];
}

/// Curva del filtro que abre la puerta, con el alto en amplitud (no en dB), como la dibuja X AIR
/// Edit: comparado por el autor el 2026-12-19 con BP 3 en 108.7 Hz, la campana coincide.
List<double>? gateFilterPoints(ParamStore p, String id) {
  final b = stripBase(id);
  final type = p.integer('$b/${kGateFilterType.path}');
  final f = p.number('$b/${kGateFilterFreq.path}');
  if (type == null || f == null) return null;
  final fc = kGateFilterFreq.toReal(f);
  const q = [1.0, 2.0, 3.0, 5.0, 10.0];
  double db(double x) {
    final r = x / fc;
    return switch (type) {
      0 || 1 => -10 * math.log(1 + math.pow(1 / r, 2 * (type + 1))) / math.ln10,
      2 || 3 => -10 * math.log(1 + math.pow(r, 2 * (type - 1))) / math.ln10,
      _ => -10 *
          math.log(1 + math.pow(q[(type - 4).clamp(0, 4)] * (r - 1 / r), 2)) /
          math.ln10,
    };
  }

  // Muchos puntos: con 40, la punta de la campana caía entre dos y cambiaba de forma al girar la
  // frecuencia (lo vio el autor, 2026-12-21).
  const n = 480;
  return [
    for (var i = 0; i < n; i++)
      0.03 + 0.8 * math.pow(10, db(20 * math.pow(1000, i / (n - 1)).toDouble()) / 20).toDouble(),
  ];
}

/// Curva del compresor.
List<double>? compPoints(ParamStore p, String id) {
  if (!hasDyn(id)) return null;
  final b = stripBase(id);
  final mode = p.integer('$b/dyn/mode');
  final thr = p.number('$b/dyn/thr');
  final ratio = p.integer('$b/dyn/ratio');
  final gain = p.number('$b/dyn/mgain');
  if (mode == null || thr == null || ratio == null || gain == null) return null;
  return [
    for (var i = 0; i < _n; i++)
      _norm(dynOutput(_floor * (1 - i / (_n - 1)),
          mode: mode,
          thr: linValue(thr, -60, 0),
          ratio: kDynRatios[ratio.clamp(0, kDynRatios.length - 1)],
          knee: ((p.number('$b/dyn/knee') ?? 0) * 5).round(),
          gain: linValue(gain, 0, 24))),
  ];
}

List<EqBand>? eqCurveBands(ParamStore p, String id) {
  final b = stripBase(id);
  final out = <EqBand>[];
  for (var n = 1; n <= eqBands(id); n++) {
    final type = p.integer('$b/eq/$n/type');
    final f = p.number('$b/eq/$n/f');
    final g = p.number('$b/eq/$n/g');
    final q = p.number('$b/eq/$n/q');
    if (type == null || f == null || g == null || q == null) return null;
    out.add(EqBand.fromOsc(type, f, g, q));
  }
  return out.isEmpty ? null : out;
}

/// Curva del EQ de 20 Hz a 20 kHz; 0.5 = 0 dB, los bordes son ±15 dB.
List<double>? eqPoints(ParamStore p, String id) {
  final bands = eqCurveBands(p, id);
  if (bands == null) return null;
  return [
    for (var i = 0; i < _n; i++)
      () {
        final f = 20 * math.pow(1000, i / (_n - 1)).toDouble();
        final db = bands.fold(0.0, (a, b) => a + b.response(f));
        return (0.5 + db / 30).clamp(0.0, 1.0).toDouble();
      }(),
  ];
}

/// Curva de la puerta o del compresor para la tira: un punto sigue el nivel del
/// canal y una barrita roja muestra cuánto está bajando.
class DynGraph extends StatelessWidget {
  const DynGraph(
      {super.key,
      required this.state,
      required this.id,
      required this.gate,
      required this.points,
      required this.active,
      this.curve = true,
      this.dot = true});

  /// El puntito que marca el nivel sobre la curva.
  final bool dot;

  /// false = la curva ya la dibuja otro; acá solo lo que se mueve.
  final bool curve;
  final List<double>? points;
  final AppState state;
  final String id;
  final bool gate;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (curve) Baked(margin: 0, child: MiniGraph(points: points, active: active)),
        if (active)
          RepaintBoundary(
            child: CustomPaint(painter: _DynPainter(state.meters, id, gate, dot ? points : null)),
          ),
      ],
    );
  }
}

class _DynPainter extends CustomPainter {
  _DynPainter(this.meters, this.id, this.gate, this.points) : super(repaint: meters);
  final Meters meters;
  final String id;
  final bool gate;
  final List<double>? points;

  @override
  void paint(Canvas canvas, Size size) {
    final gr = meters.reduction(id, gate: gate);
    canvas.drawRect(
        Rect.fromLTWH(size.width - 3, 0, 3,
            size.height * (gr / (gate ? 60 : 24)).clamp(0.0, 1.0).toDouble()),
        Paint()..color = Skin.cut);

    final p = points;
    final db = meters.level([id]);
    if (p == null || db <= _floor) return;
    final x = _norm(db);
    final i = math.min((x * (p.length - 1)).floor(), p.length - 2);
    final y = p[i] + (p[i + 1] - p[i]) * (x * (p.length - 1) - i);
    final c = Offset(x * size.width, (1 - y) * size.height);
    canvas.drawCircle(c, 5, Paint()..color = Skin.neon.withValues(alpha: 0.35));
    canvas.drawCircle(c, 2.2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_DynPainter old) => true;
}

/// Puerta y compresor, en ese orden, a la derecha del vúmetro, para SOLO FADERS.
/// Las dos bajan desde arriba según cuánto atenúan; la puerta abierta es una luz verde.
class DynBars extends CustomPainter {
  DynBars(this.meters, this.id, {required this.gate, required this.comp}) : super(repaint: meters);
  final Meters meters;
  final String id;
  final bool gate;
  final bool comp;

  static const double _wide = 3;

  /// Lo que se le saca al ancho del fader para que entren.
  static const double room = 5;

  @override
  void paint(Canvas canvas, Size size) {
    // El mismo alto que el vúmetro (`_MeterPainter._box`).
    final top = (size.height * 0.2).clamp(38.0, 60.0) / 2 - 8;
    final long = size.height - top * 2;
    void bar(double x, double part, {bool open = false}) {
      canvas.drawRect(Rect.fromLTWH(x, top, _wide, long), Paint()..color = const Color(0x66000000));
      if (open) {
        canvas.drawRect(Rect.fromLTWH(x, top, _wide, 14), Paint()..color = Skin.green);
      } else if (part > 0) {
        canvas.drawRect(Rect.fromLTWH(x, top, _wide, long * part), Paint()..color = Skin.cut);
      }
    }

    // El vúmetro termina 3 puntos antes del borde del fader.
    if (gate) {
      final gr = meters.reduction(id, gate: true);
      bar(size.width - 2, (gr / 60).clamp(0.0, 1.0).toDouble(), open: gr < 1);
    }
    if (comp) {
      final gr = meters.reduction(id, gate: false);
      // 12 dB ya es muchísimo: así 3 dB se ven de lejos.
      bar(size.width + 2, (gr / 12).clamp(0.0, 1.0).toDouble());
    }
  }

  @override
  bool shouldRepaint(DynBars old) => old.id != id || old.gate != gate || old.comp != comp;
}
