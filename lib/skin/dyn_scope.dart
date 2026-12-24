import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/meters.dart';
import '../x18/channel_params.dart';
import '../x18/curves.dart';
import '../x18/param_store.dart';
import '../x18/strip_ids.dart';
import 'skin.dart';

/// Valores de la puerta o del compresor, ya en unidades reales.
class DynCurve {
  const DynCurve({
    required this.gate,
    required this.mode,
    required this.thr,
    this.range = 0,
    this.ratio = 1,
    this.knee = 0,
    this.gain = 0,
  });

  final bool gate;
  final int mode;
  final double thr;
  final double range;
  final double ratio;
  final int knee;
  final double gain;

  /// null si la consola todavía no informó los valores.
  static DynCurve? read(ParamStore p, String id, {required bool gate}) {
    final b = stripBase(id);
    if (gate) {
      final mode = p.integer('$b/${kGateMode.path}');
      final thr = p.number('$b/${kGateParams[0].path}');
      final range = p.number('$b/${kGateParams[1].path}');
      if (mode == null || thr == null || range == null) return null;
      return DynCurve(
        gate: true,
        mode: mode,
        thr: kGateParams[0].toReal(thr),
        range: kGateParams[1].toReal(range),
      );
    }
    final mode = p.integer('$b/${kDynMode.path}');
    final thr = p.number('$b/${kDynThr.path}');
    final ratio = p.integer('$b/${kDynRatio.path}');
    final gain = p.number('$b/${kDynParams[0].path}');
    if (mode == null || thr == null || ratio == null || gain == null) return null;
    return DynCurve(
      gate: false,
      mode: mode,
      thr: kDynThr.toReal(thr),
      ratio: kDynRatios[ratio.clamp(0, kDynRatios.length - 1)],
      knee: ((p.number('$b/${kDynKnee.path}') ?? 0) * 5).round(),
      gain: kDynParams[0].toReal(gain),
    );
  }

  double output(double db) => gate
      ? gateOutput(db, mode: mode, thr: thr, range: range)
      : dynOutput(db, mode: mode, thr: thr, ratio: ratio, gain: gain, knee: knee);

  /// Segundo punto que se arrastra: el ratio (medido a 0 dB) o el rango de la puerta.
  (double, double)? get secondHandle {
    if (gate) return mode >= 3 ? (thr, thr - range) : null;
    return mode == 0 ? (0, output(0)) : null;
  }
}

/// Pantalla de la puerta y del compresor: la onda del canal va pasando de fondo,
/// la curva encima y, arriba en rojo, cuánto está bajando la señal.
///
/// Los dos puntos se arrastran: el del umbral hacia los costados y el otro
/// (ratio o rango) hacia arriba y abajo.
class DynScope extends StatefulWidget {
  const DynScope({
    super.key,
    required this.state,
    required this.id,
    required this.gate,
    required this.active,
  });
  final AppState state;
  final String id;
  final bool gate;
  final bool active;

  @override
  State<DynScope> createState() => _DynScopeState();
}

class _DynScopeState extends State<DynScope> {
  static const double _reach = 48; // cuán cerca hay que tocar, en píxeles
  int? _handle;
  double _value = 0;

  ParamStore get _params => widget.state.params;
  String get _base => stripBase(widget.id);

  void _start(Offset at, _Scale scale, DynCurve c) {
    final second = c.secondHandle;
    final points = [
      scale.handle(c.thr, c.output(c.thr)),
      if (second != null) scale.handle(second.$1, second.$2),
    ];
    _handle = null;
    var best = _reach;
    for (final (i, p) in points.indexed) {
      final d = (p - at).distance;
      if (d >= best) continue;
      best = d;
      _handle = i;
    }
    _value = switch (_handle) {
      0 => c.thr,
      1 when widget.gate => c.range,
      1 => c.thr - c.thr / c.ratio, // salida para 0 dB, sin la ganancia
      _ => 0,
    };
  }

  void _move(Offset delta, _Scale scale, DynCurve c) {
    final speed = widget.state.slow;
    final dx = delta.dx / scale.plot.width * _Scale.spanX(widget.gate) * speed;
    final up = -delta.dy / scale.plot.height * _Scale.spanY(widget.gate) * speed;
    if (_handle == 0) {
      final p = widget.gate ? kGateParams[0] : kDynThr;
      _value = (_value + dx).clamp(p.min, p.max).toDouble();
      _params.setNumber('$_base/${p.path}', p.toOsc(_value));
    } else if (_handle == 1 && widget.gate) {
      final p = kGateParams[1];
      _value = (_value - up).clamp(p.min, p.max).toDouble();
      _params.setNumber('$_base/${p.path}', p.toOsc(_value));
    } else if (_handle == 1 && c.thr < -1) {
      double out(double ratio) => c.thr - c.thr / ratio;
      _value = (_value + up).clamp(out(kDynRatios.last), out(kDynRatios.first)).toDouble();
      var best = 0;
      for (var i = 1; i < kDynRatios.length; i++) {
        if ((out(kDynRatios[i]) - _value).abs() < (out(kDynRatios[best]) - _value).abs()) best = i;
      }
      final a = '$_base/${kDynRatio.path}';
      if (best != _params.integer(a)) _params.setInteger(a, best);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final scale = _Scale(box.biggest, widget.gate);
          final curve = DynCurve.read(_params, widget.id, gate: widget.gate);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: curve == null ? null : (d) => _start(d.localPosition, scale,
                    DynCurve.read(_params, widget.id, gate: widget.gate) ?? curve),
            onPanUpdate: curve == null
                ? null
                : (d) => _move(
                    d.delta, scale, DynCurve.read(_params, widget.id, gate: widget.gate) ?? curve),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _ScopePainter(
                      widget.state.meters, widget.id, scale, curve, widget.gate, widget.active),
                ),
              ),
            ),
          );
        },
      );
}

/// Pasa de dB a píxeles. La altura sirve para todo: onda, curva y reducción.
class _Scale {
  _Scale(this.size, this.gate)
      : plot = Rect.fromLTRB(30, 0, math.max(31, size.width - 36), math.max(1, size.height - 18));
  final Size size;
  final bool gate;
  final Rect plot;

  static const double topDb = 3;
  static const double rightDb = 6;
  static double floorDb(bool gate) => gate ? -80 : -60;
  static double spanX(bool gate) => rightDb - floorDb(gate);
  static double spanY(bool gate) => topDb - floorDb(gate);

  double x(double db) => plot.left + (db - floorDb(gate)) / spanX(gate) * plot.width;
  double y(double db) => plot.top + (topDb - db) / spanY(gate) * plot.height;

  /// Dónde va un punto arrastrable: siempre a la vista, aunque la curva se salga.
  Offset handle(double inDb, double outDb) => Offset(
        x(inDb).clamp(plot.left + 9, plot.right - 9).toDouble(),
        y(outDb).clamp(plot.top + 9, math.max(plot.top + 9, plot.bottom - 9)).toDouble(),
      );
}

class _ScopePainter extends CustomPainter {
  _ScopePainter(this.meters, this.id, this.scale, this.curve, this.gate, this.active)
      : super(repaint: meters);
  final Meters meters;
  final String id;
  final _Scale scale;
  final DynCurve? curve;
  final bool gate;
  final bool active;

  static const _wave = Color(0xFF4F9BFF);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Skin.black);
    final plot = scale.plot;
    final floor = _Scale.floorDb(gate);
    final history = meters.historyOf(id);
    final step = plot.width / (Meters.historyFrames - 1);
    // Lo último que sonó está a la derecha; lo viejo se va yendo por la izquierda.
    double time(int i) => plot.right - (history.length - 1 - i) * step;

    canvas.save();
    canvas.clipRect(plot);
    if (history.length > 1) {
      final wave = Path()..moveTo(time(0), plot.bottom);
      for (var i = 0; i < history.length; i++) {
        wave.lineTo(time(i), scale.y(math.max(history[i].level, floor)));
      }
      wave
        ..lineTo(plot.right, plot.bottom)
        ..close();
      canvas.drawPath(
          wave,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_wave.withValues(alpha: 0.95), _wave.withValues(alpha: 0.5)],
            ).createShader(plot));
    }
    _grid(canvas, floor);
    _curve(canvas, floor);
    if (history.length > 1) {
      final line = Path();
      for (var i = 0; i < history.length; i++) {
        final gr = active ? (gate ? history[i].gate : history[i].dyn) : 0.0;
        final y = scale.y(-gr);
        i == 0 ? line.moveTo(time(i), y) : line.lineTo(time(i), y);
      }
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
          line,
          stroke
            ..strokeWidth = 5
            ..color = Colors.black54);
      canvas.drawPath(
          line,
          stroke
            ..strokeWidth = 2.5
            ..color = Skin.red);
    }
    canvas.restore();
    _labels(canvas, floor);
    _meter(canvas, size);
  }

  void _grid(Canvas canvas, double floor) {
    final plot = scale.plot;
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.16);
    for (var db = 0.0; db >= floor; db -= 10) {
      canvas.drawLine(Offset(plot.left, scale.y(db)), Offset(plot.right, scale.y(db)), paint);
      canvas.drawLine(Offset(scale.x(db), plot.top), Offset(scale.x(db), plot.bottom), paint);
    }
  }

  void _curve(Canvas canvas, double floor) {
    final c = curve;
    if (c == null) return;
    final plot = scale.plot;
    final color = active ? Skin.green : Skin.dim;
    final line = Path();
    const n = 160;
    for (var i = 0; i <= n; i++) {
      final db = floor + _Scale.spanX(gate) * i / n;
      final p = Offset(scale.x(db), scale.y(c.output(db)));
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }
    final fill = Path.from(line)
      ..lineTo(plot.right, plot.bottom)
      ..lineTo(plot.left, plot.bottom)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: active ? 0.34 : 0.1));
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color);
    final second = c.secondHandle;
    for (final p in [
      scale.handle(c.thr, c.output(c.thr)),
      if (second != null) scale.handle(second.$1, second.$2),
    ]) {
      canvas.drawCircle(p, 8, Paint()..color = Skin.black.withValues(alpha: 0.6));
      canvas.drawCircle(
          p,
          8,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = color);
    }
  }

  void _labels(Canvas canvas, double floor) {
    final plot = scale.plot;
    final stepY = plot.height < 260 ? 20 : 10;
    final stepX = plot.width < 320 ? 20 : 10;
    for (var db = 0; db >= floor; db -= 10) {
      if (db % stepY == 0) {
        final y = math.min(scale.y(db.toDouble()), plot.bottom - 6);
        _text(canvas, '$db', Offset(plot.left - 4, y), alignX: 1);
      }
      if (db % stepX == 0) {
        _text(canvas, '$db', Offset(scale.x(db.toDouble()), plot.bottom + 9), alignX: 0.5);
      }
    }
  }

  /// Medidor de reducción: LEDs rojos que bajan desde arriba.
  void _meter(Canvas canvas, Size size) {
    final gr = active ? meters.reduction(id, gate: gate) : 0.0;
    final range = gate ? 60.0 : 20.0;
    const top = 20.0;
    final height = scale.plot.bottom - top;
    final leds = math.max(6, (height / 8).floor());
    final left = scale.plot.right + 5;
    for (var i = 0; i < leds; i++) {
      final lit = gr > range * i / leds + 0.05;
      canvas.drawRect(
          Rect.fromLTWH(left, top + height * i / leds, 9, height / leds - 2),
          Paint()..color = lit ? Skin.red : Skin.red.withValues(alpha: 0.16));
    }
    final marks = height < 200 ? 2 : 4;
    for (var i = 1; i < marks; i++) {
      _text(canvas, '${(range * i / marks).round()}', Offset(left + 12, top + height * i / marks));
    }
    _text(canvas, gr < 0.05 ? '0.0' : '-${gr.toStringAsFixed(1)}', Offset(size.width - 2, 9),
        alignX: 1, size: 13, color: gr < 0.05 ? Skin.dim : Skin.red);
  }

  /// [alignX]: 0 = a la derecha del punto, 0.5 = centrado, 1 = a la izquierda.
  static void _text(Canvas canvas, String text, Offset at,
      {double alignX = 0, double size = 11, Color color = Skin.dim}) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: Skin.digits.copyWith(fontSize: size, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(at.dx - tp.width * alignX, at.dy - tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_ScopePainter old) => true;
}
