import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'baked.dart';
import 'skin.dart';

/// Un número iluminado (el valor del fader), centrado y achicado si no entra.
///
/// Las letras de cada color se pintan una sola vez, todas juntas en una imagen; después el
/// número se arma copiando pedacitos. Al cambiar de mezcla cambian los 18 de golpe, y al mover
/// un fader cambia en cada cuadro: calcular el brillo cada vez frenaba la tablet.
class GlowDigits extends StatelessWidget {
  const GlowDigits(this.text, {super.key, required this.color, this.size = 15});
  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        label: text,
        child: CustomPaint(
          size: Size.infinite,
          painter: _DigitsPainter(text, color, size, MediaQuery.devicePixelRatioOf(context)),
        ),
      );
}

class _DigitsPainter extends CustomPainter {
  _DigitsPainter(this.text, this.color, this.size, this.ratio) : super(repaint: Baked.epoch);
  final String text;
  final Color color;
  final double size;
  final double ratio;

  static const _letters = '0123456789+-.∞…SUB';

  /// Lugar para el brillo alrededor de cada letra.
  static const double _glow = 3;
  static final _sheets = ImageCacheOf<Object>(40);
  static final Map<double, Size> _cells = {};

  static TextPainter _letter(String s, double size, [Color? color]) => TextPainter(
        text: TextSpan(
            text: s,
            style: Skin.digits.copyWith(
                fontSize: size,
                color: color,
                shadows: color == null ? null : [Shadow(color: color, blurRadius: 6)])),
        textDirection: TextDirection.ltr,
      )..layout();

  static Size _cell(double size) => _cells[size] ??= () {
        final tp = _letter('0', size);
        final s = tp.size;
        tp.dispose();
        return s;
      }();

  @override
  void paint(Canvas canvas, Size box) {
    if (box.isEmpty || text.isEmpty) return;
    final wide = _cell(size).width * text.length;
    // De a medio punto, para no juntar una lámina por cada ancho posible.
    final font = wide <= box.width ? size : (size * box.width / wide * 2).floorToDouble() / 2;
    final cell = _cell(math.max(font, 6));
    // En píxeles enteros, para copiar sin estirar.
    double px(double v) => (v * ratio).ceilToDouble();
    final w = px(cell.width + _glow * 2), h = px(cell.height + _glow * 2);
    final sheet = _sheets.get((color, font, ratio), Size(w * _letters.length / ratio, h / ratio), ratio, (c) {
      for (var i = 0; i < _letters.length; i++) {
        final tp = _letter(_letters[i], math.max(font, 6), color);
        tp.paint(c, Offset(i * w / ratio + _glow + (cell.width - tp.width) / 2, _glow));
        tp.dispose();
      }
    });
    final left = (box.width - cell.width * text.length) / 2 - _glow;
    final top = ((box.height - cell.height) / 2 - _glow) * ratio;
    // Todas las letras en una sola orden de dibujo.
    final places = <RSTransform>[], parts = <Rect>[];
    for (var i = 0; i < text.length; i++) {
      final at = _letters.indexOf(text[i]);
      if (at < 0) continue;
      final x = ((left + cell.width * i) * ratio).roundToDouble();
      parts.add(Rect.fromLTWH(at * w, 0, w, h));
      places.add(RSTransform(1 / ratio, 0, x / ratio, top.roundToDouble() / ratio));
    }
    canvas.drawAtlas(
        sheet, places, parts, null, null, null, Paint()..filterQuality = FilterQuality.none);
  }

  @override
  bool shouldRepaint(_DigitsPainter old) =>
      old.text != text || old.color != color || old.size != size || old.ratio != ratio;
}
