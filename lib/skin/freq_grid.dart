import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'skin.dart';

/// Rejilla de frecuencias de 20 Hz a 20 kHz, con las marcas de Mixing Station (pedido de el autor,
/// 2026-12-18: "en nuestro eq se ven muy pocas, y parece terminar en poco más de 10k").
void paintFreqGrid(Canvas canvas, Size size, {double pad = 0, double bottom = 14, bool labels = true}) {
  double xOf(double f) => pad + math.log(f / 20) / math.log(1000) * (size.width - pad * 2);

  final minor = Paint()..color = Colors.white.withValues(alpha: 0.05);
  final major = Paint()..color = Colors.white.withValues(alpha: 0.13);
  for (var decade = 10; decade <= 10000; decade *= 10) {
    for (var n = 1; n <= 9; n++) {
      final f = (decade * n).toDouble();
      if (f < 20 || f > 20000) continue;
      final x = xOf(f);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), n == 1 ? major : minor);
    }
  }

  if (labels) paintFreqLabels(canvas, size, pad: pad, bottom: bottom);
}

/// Los números de la rejilla. Van aparte para ponerlos encima de lo pintado (las curvas del EQ los
/// tapaban). Si no entran todos, se saltean los que se pisarían; 20k va siempre, contra el borde.
void paintFreqLabels(Canvas canvas, Size size, {double pad = 0, double bottom = 14}) {
  double xOf(double f) => pad + math.log(f / 20) / math.log(1000) * (size.width - pad * 2);
  final last = xOf(20000);
  final end = _label('20k');
  var free = 0.0;
  for (final f in _marks) {
    final tp = _label(f >= 1000 ? '${f ~/ 1000}k' : '$f');
    final x = xOf(f.toDouble()) - tp.width / 2;
    if (x < free || x + tp.width > last - end.width - 6) continue;
    tp.paint(canvas, Offset(math.max(x, pad + 2), size.height - bottom));
    free = x + tp.width + 7;
  }
  end.paint(canvas, Offset(last - end.width - 2, size.height - bottom));
}

const _marks = [
  40, 60, 80, 100, 200, 300, 400, 600, 800, 1000, 2000, 3000, 4000, 5000, 6000, 8000, 10000, //
];

/// Armadas una sola vez: el EQ se redibuja seguido y medir texto cuesta en la tablet.
final _cache = <String, TextPainter>{};
TextPainter _label(String s) => _cache.putIfAbsent(
    s,
    () => TextPainter(
          text: TextSpan(
              text: s,
              // Sombra: se leen aunque pase por encima una curva o un relleno.
              style: Skin.digits.copyWith(fontSize: 11, color: Skin.dim, shadows: const [
                Shadow(color: Colors.black, blurRadius: 3),
                Shadow(color: Colors.black, blurRadius: 1),
              ])),
          textDirection: TextDirection.ltr,
        )..layout());
