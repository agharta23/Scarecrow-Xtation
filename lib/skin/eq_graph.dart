import '../logic/lang.dart';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../logic/ui_config.dart';
import '../x18/curves.dart';
import 'baked.dart';
import 'freq_grid.dart';
import 'skin.dart';

/// Colores de los puntos del EQ, uno por banda.
const kBandColors = [
  Color(0xFFFF4354), Color(0xFFFFB03A), Color(0xFF35DE70), //
  Color(0xFF35DCF2), Color(0xFF4C86FF), Color(0xFFFF4FD8),
];

const kLowCutColor = Color(0xFF6E9DFF);

/// EQ grande, transparente para ver el espectro por detrás. Con un dedo se arrastra un
/// punto (frecuencia a los costados, ganancia hacia arriba y abajo); juntando o separando
/// dos dedos se angosta o ensancha la banda elegida, sin moverla de lugar.
class EqGraph extends StatefulWidget {
  const EqGraph({
    super.key,
    required this.bands,
    required this.active,
    required this.selected,
    required this.onSelect,
    required this.onMove,
    required this.onQ,
    this.cut,
    this.cutOn = false,
    this.onCut,
    this.off = const {},
    this.speed = 1,
  });

  /// null = todavía no llegaron los valores.
  final List<EqBand>? bands;
  final bool active;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Banda, frecuencia en Hz y ganancia en dB nuevas.
  final void Function(int band, double freq, double gain) onMove;
  final void Function(int band, double q) onQ;

  /// Frecuencia del corte de graves del previo, o null si la tira no tiene.
  final double? cut;
  final bool cutOn;

  /// Si está, el corte de graves (prendido) también se arrastra, desde su puntito de abajo.
  final ValueChanged<double>? onCut;

  /// Bandas apagadas: se ven grises.
  final Set<int> off;
  final double speed;

  static double xOf(double freq) => math.log(freq / 20) / math.log(1000);
  static double yOf(double db) => 0.5 - db / 36; // ±18 dB de alto
  static Offset cutDot(double freq, Size size) => Offset(xOf(freq) * size.width, size.height - 38);
  static double _dotDb(EqBand b) =>
      b.type == EqType.lowCut || b.type == EqType.highCut ? 0 : b.gain;

  @override
  State<EqGraph> createState() => _EqGraphState();
}

class _EqGraphState extends State<EqGraph> {
  /// Más lejos que esto de un punto, el dedo no lo agarra.
  static const double _reach = 60;

  /// Movimiento mínimo: que un toque para elegir no corra la banda.
  static const double _slop = 6;

  /// En lugar del número de banda: lo agarrado es el corte de graves.
  static const int _cutBand = -1;

  void _send(int band, double freq, double gain) =>
      band == _cutBand ? widget.onCut?.call(freq.clamp(20.0, 400.0).toDouble()) : widget.onMove(band, freq, gain);

  final Map<int, Offset> _fingers = {};
  Offset _from = Offset.zero;
  double _x = 0, _db = 0;
  bool _moving = false;

  /// Ya hubo dos dedos: el que queda apoyado no mueve nada.
  bool _pinched = false;
  double _pinchStart = 1, _qStart = 1;

  /// Cómo estaba todo al apoyar el primer dedo, por si era el comienzo de un pellizco.
  int _selectedBefore = 0;
  (int, double, double)? _before;

  void _down(PointerDownEvent e, Size size) {
    final bands = widget.bands;
    if (bands == null) return;
    _fingers[e.pointer] = e.localPosition;
    if (_fingers.length == 2) return _startPinch(bands);
    if (_fingers.length > 1) return;
    _pinched = _moving = false;
    _selectedBefore = widget.selected;
    _from = e.localPosition;
    var best = widget.selected.clamp(0, bands.length - 1);
    var dist = _reach;
    for (final (i, b) in bands.indexed) {
      final dot = Offset(
          EqGraph.xOf(b.freq) * size.width, EqGraph.yOf(EqGraph._dotDb(b)) * size.height);
      final d = (dot - e.localPosition).distance;
      if (d < dist) {
        dist = d;
        best = i;
      }
    }
    if (widget.cut case final cut? when widget.cutOn && widget.onCut != null) {
      if ((EqGraph.cutDot(cut, size) - e.localPosition).distance < math.min(dist, 36)) {
        _x = EqGraph.xOf(cut);
        _db = 0;
        _before = (_cutBand, cut, 0);
        return;
      }
    }
    _x = EqGraph.xOf(bands[best].freq);
    _db = bands[best].gain;
    _before = (best, bands[best].freq, bands[best].gain);
    if (best != widget.selected) widget.onSelect(best);
  }

  void _startPinch(List<EqBand> bands) {
    // El primer dedo pudo agarrar otro punto o moverlo: queda todo como estaba.
    final before = _before;
    if (before != null && _moving) _send(before.$1, before.$2, before.$3);
    widget.onSelect(_selectedBefore);
    _pinched = true;
    _pinchStart = _spread;
    _qStart = bands[_selectedBefore.clamp(0, bands.length - 1)].q;
  }

  double get _spread {
    final p = _fingers.values.toList();
    return math.max((p[0] - p[1]).distance, 24);
  }

  void _move(PointerMoveEvent e, Size size) {
    if (!_fingers.containsKey(e.pointer)) return;
    _fingers[e.pointer] = e.localPosition;
    if (_fingers.length == 2 && _pinched) {
      // Juntar los dedos angosta la campana: el Q sube.
      final q = _qStart * math.pow(_pinchStart / _spread, 1.5 * widget.speed);
      widget.onQ(_selectedBefore, q.clamp(0.3, 10.0).toDouble());
      return;
    }
    if (_pinched || _fingers.length != 1) return;
    if (!_moving) {
      if ((e.localPosition - _from).distance < _slop) return;
      _moving = true;
      return;
    }
    _x = (_x + e.localDelta.dx / size.width * widget.speed).clamp(0.0, 1.0).toDouble();
    _db = (_db - e.localDelta.dy / size.height * 36 * widget.speed).clamp(-15.0, 15.0).toDouble();
    if (_before!.$1 == _cutBand) _x = _x.clamp(0.0, EqGraph.xOf(400)).toDouble();
    _send(_before!.$1, 20 * math.pow(1000, _x).toDouble(), _db);
  }

  void _up(PointerEvent e) => _fingers.remove(e.pointer);

  /// Q que va quedando con la rueda, hasta que vuelva dibujado: varias muescas seguidas no se pierden.
  double? _wheelQ;

  @override
  void didUpdateWidget(EqGraph old) {
    super.didUpdateWidget(old);
    _wheelQ = null;
  }

  /// Rueda del mouse (el autor, 2026-12-22): para arriba el Q sube (campana más angosta). Es el de la banda que está
  /// debajo del mouse; lejos de todas, el de la elegida.
  void _wheel(PointerSignalEvent e, Size size) {
    final bands = widget.bands;
    if (bands == null || _fingers.isNotEmpty || e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      var band = widget.selected.clamp(0, bands.length - 1);
      var dist = 30.0;
      for (final (i, b) in bands.indexed) {
        final dot = Offset(EqGraph.xOf(b.freq) * size.width, EqGraph.yOf(EqGraph._dotDb(b)) * size.height);
        final d = (dot - e.localPosition).distance;
        if (d < dist) {
          dist = d;
          band = i;
        }
      }
      if (band != widget.selected) widget.onSelect(band);
      final turns = (-e.scrollDelta.dy / 100).clamp(-3.0, 3.0);
      final q = ((_wheelQ ?? bands[band].q) * math.pow(1.12, turns * widget.speed)).clamp(0.3, 10.0).toDouble();
      _wheelQ = q;
      widget.onQ(band, q);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          // En la PC el dibujo es tan grande que hacerle una imagen nueva en cada movimiento bajaba el arrastre de 56 a
          // 24 cuadros por segundo (medido 2026-12-22 con tool/medir_pc.dart): ahí se pinta directo.
          final paint = CustomPaint(
                size: size,
                painter: _EqPainter(
                    widget.bands, widget.active, widget.selected, widget.cut, widget.cutOn, widget.off,
                    cutHandle: widget.onCut != null),
              );
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _down(e, size),
            onPointerMove: (e) => _move(e, size),
            onPointerUp: _up,
            onPointerCancel: _up,
            onPointerSignal: (e) => _wheel(e, size),
            child: UiConfig.pc ? paint : Baked(child: paint),
          );
        },
      );
}

class _EqPainter extends CustomPainter {
  const _EqPainter(this.bands, this.active, this.selected, this.cut, this.cutOn, this.off,
      {this.cutHandle = false});
  final bool cutHandle;
  final Set<int> off;
  final double? cut;
  final bool cutOn;

  /// Corte de graves del previo: va de fondo, aparte de la curva del EQ.
  void _lowCut(Canvas canvas, Size size, double freq) {
    final band = EqBand(EqType.lowCut, freq, 0, 1);
    final line = Path();
    const n = 120;
    for (var i = 0; i <= n; i++) {
      final db = band.response(20 * math.pow(1000, i / n).toDouble());
      final p = Offset(size.width * i / n, EqGraph.yOf(db.clamp(-40.0, 0.0)) * size.height);
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }
    final color = cutOn ? kLowCutColor : Skin.dim;
    if (cutOn) {
      // Lo que se está sacando: de la curva para arriba.
      canvas.drawPath(
          Path.from(line)
            ..lineTo(size.width, EqGraph.yOf(0) * size.height)
            ..lineTo(0, EqGraph.yOf(0) * size.height)
            ..close(),
          Paint()..color = color.withValues(alpha: 0.28));
    }
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cutOn ? 2.5 : 1
          ..color = color.withValues(alpha: cutOn ? 0.9 : 0.5));
    final x = EqGraph.xOf(freq) * size.width;
    for (var y = 0.0; y < size.height; y += 8) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 4), Paint()..color = color.withValues(alpha: 0.7));
    }
    _text(canvas, cutOn ? 'LOW CUT ${freq.round()} Hz' : t('LOW CUT apagado (${freq.round()} Hz)', 'LOW CUT off (${freq.round()} Hz)'),
        cutOn && cutHandle ? Offset(x + 18, size.height - 46) : Offset(x + 6, size.height - 32), color, size: 13);
  }

  final List<EqBand>? bands;
  final bool active;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5));
    canvas.clipRRect(rr);

    final grid = Paint()..color = Colors.white.withValues(alpha: 0.07);
    paintFreqGrid(canvas, size, labels: false);
    for (final db in const [-12, -6, 0, 6, 12]) {
      final y = EqGraph.yOf(db.toDouble()) * size.height;
      canvas.drawLine(Offset(0, y), Offset(size.width, y),
          db == 0 ? (Paint()..color = Colors.white.withValues(alpha: 0.28)) : grid);
      _text(canvas, db > 0 ? '+$db' : '$db', Offset(3, y - 13), Skin.dim);
    }

    if (cut case final freq?) _lowCut(canvas, size, freq);

    final b = bands;
    if (b == null) {
      paintFreqLabels(canvas, size);
      _text(canvas, t('Leyendo la consola…', 'Reading the mixer…'), Offset(size.width / 2 - 50, size.height / 2 + 6),
          Skin.dim);
      return;
    }
    final color = active ? Colors.white : Skin.dim;
    final zero = EqGraph.yOf(0) * size.height;
    const n = 160;
    final freqs = [for (var i = 0; i <= n; i++) 20 * math.pow(1000, i / n).toDouble()];
    final each = [
      for (final band in b) [for (final f in freqs) band.response(f)],
    ];
    Path curve(double Function(int) db) {
      final path = Path();
      for (var i = 0; i <= n; i++) {
        final y = EqGraph.yOf(db(i).clamp(-40.0, 40.0)) * size.height;
        i == 0 ? path.moveTo(0, y) : path.lineTo(size.width * i / n, y);
      }
      return path;
    }

    // Cada banda pinta con su color lo que hace ella sola; la línea es la suma de todas.
    for (final (i, own) in each.indexed) {
      if (off.contains(i) || own.every((db) => db.abs() < 0.05)) continue;
      final on = i == selected;
      final c = active ? kBandColors[i % kBandColors.length] : Skin.dim;
      final shape = curve((x) => own[x]);
      canvas.drawPath(
          Path.from(shape)
            ..lineTo(size.width, zero)
            ..lineTo(0, zero)
            ..close(),
          Paint()..color = c.withValues(alpha: active ? (on ? 0.75 : 0.55) : 0.12));
      canvas.drawPath(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = on ? 1.6 : 0.8
            ..color = c.withValues(alpha: 0.9));
    }
    final line = curve((x) => each.fold(0.0, (a, own) => a + own[x]));
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = Colors.black54);
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color);

    paintFreqLabels(canvas, size);
    if (cut case final freq? when cutOn && cutHandle) {
      final c = EqGraph.cutDot(freq, size);
      canvas.drawCircle(c, 12, Paint()..color = kLowCutColor);
      canvas.drawCircle(c, 12, Paint()..style = PaintingStyle.stroke..color = Colors.black);
      _text(canvas, 'LC', c - const Offset(6, 6.5), Skin.black, size: 12);
    }
    for (var i = 0; i < b.length; i++) {
      final c = Offset(EqGraph.xOf(b[i].freq) * size.width,
          EqGraph.yOf(EqGraph._dotDb(b[i])) * size.height);
      final on = i == selected;
      final dot = off.contains(i) ? const Color(0xFF6A6873) : kBandColors[i % kBandColors.length];
      if (on) canvas.drawCircle(c, 19, Paint()..color = dot.withValues(alpha: 0.3));
      canvas.drawCircle(c, 12, Paint()..color = dot);
      canvas.drawCircle(
          c,
          12,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = on ? 2.5 : 1
            ..color = on ? Colors.white : Colors.black);
      _text(canvas, '${i + 1}', c - const Offset(3.6, 7.5), Skin.black, size: 14);
    }
  }

  void _text(Canvas canvas, String s, Offset at, Color color, {double size = 11}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: Skin.digits.copyWith(fontSize: size, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
    tp.dispose();
  }

  // Las bandas se arman de nuevo en cada redibujo: comparar saldría igual de caro.
  @override
  bool shouldRepaint(_EqPainter old) => true;
}
