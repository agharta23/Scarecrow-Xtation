import '../logic/lang.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/meters.dart';
import 'fx_looks.dart';
import 'skin.dart';

void _centered(Canvas canvas, String text, TextStyle style, Offset center) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  tp.dispose();
}

/// Chapa del efecto: material, bordes y orejas de rack con tornillos.
class FxPlatePainter extends CustomPainter {
  const FxPlatePainter(this.look);
  final FxLook look;

  /// Ancho de cada oreja del rack.
  static const double ear = 16;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(look.top, Colors.white, 0.1)!, look.top, look.bottom],
          stops: const [0, 0.12, 1],
        ).createShader(rect),
    );
    final rnd = math.Random(11);
    Paint shade(Color c, double a) => Paint()..color = c.withValues(alpha: a);
    switch (look.plate) {
      case Plate.painted:
        break;
      case Plate.brushed:
        for (double y = 0; y < size.height; y += 1.5) {
          canvas.drawLine(
            Offset(0, y),
            Offset(size.width, y),
            shade(rnd.nextBool() ? Colors.white : Colors.black, rnd.nextDouble() * 0.07)..strokeWidth = 0.7,
          );
        }
      case Plate.hammered:
        for (var i = 0; i < size.width * size.height / 70; i++) {
          final c = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
          final r = 1.5 + rnd.nextDouble() * 2.5;
          canvas.drawCircle(c, r, shade(Colors.black, 0.06));
          canvas.drawCircle(c - const Offset(0.8, 0.8), r * 0.6, shade(Colors.white, 0.06));
        }
      case Plate.tolex:
        for (double y = 0; y < size.height; y += 5) {
          for (double x = (y ~/ 5).isEven ? 0 : 2.5; x < size.width; x += 5) {
            canvas.drawCircle(Offset(x, y), 1.3, shade(Colors.black, 0.06 + rnd.nextDouble() * 0.07));
          }
        }
      case Plate.wood:
        for (double y = -20; y < size.height + 20; y += 3) {
          final path = Path()..moveTo(0, y);
          final a = 3 + rnd.nextDouble() * 4;
          final w = 120 + rnd.nextDouble() * 160;
          for (double x = 0; x <= size.width + 12; x += 12) {
            path.lineTo(x, y + math.sin(x / w + y / 40) * a);
          }
          canvas.drawPath(
            path,
            shade(Colors.black, 0.05 + rnd.nextDouble() * 0.12)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.8 + rnd.nextDouble(),
          );
        }
    }
    for (final left in const [true, false]) {
      final x = left ? 0.0 : size.width - ear;
      final edge = left ? ear : x;
      if (look.woodEars) {
        // Costados de madera: veta vertical, sin tornillos de rack.
        final side = Rect.fromLTWH(x, 0, ear, size.height);
        canvas.drawRect(side, Paint()..color = const Color(0xFF6B4226));
        for (double gx = x + 1; gx < x + ear; gx += 2.2) {
          canvas.drawLine(
            Offset(gx, 0),
            Offset(gx + rnd.nextDouble() * 2, size.height),
            shade(Colors.black, 0.08 + rnd.nextDouble() * 0.15)..strokeWidth = 0.9,
          );
        }
        canvas.drawLine(Offset(edge, 0), Offset(edge, size.height), shade(Colors.black, 0.6));
        continue;
      }
      canvas.drawRect(Rect.fromLTWH(x, 0, ear, size.height), shade(Colors.black, 0.2));
      canvas.drawLine(Offset(edge, 0), Offset(edge, size.height), shade(Colors.black, 0.45));
      canvas.drawLine(Offset(edge + 1, 0), Offset(edge + 1, size.height), shade(Colors.white, 0.14));
      for (final y in [18.0, size.height - 18]) {
        _screw(canvas, Offset(x + ear / 2, y), rnd.nextDouble() * 3);
      }
    }
    canvas.restore();
    canvas.drawRRect(
      rr.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x88FFFFFF), Color(0x00000000), Color(0xCC000000)],
        ).createShader(rect),
    );
  }

  static void _screw(Canvas canvas, Offset c, double angle) {
    final box = Rect.fromCircle(center: c, radius: 4.8);
    canvas.drawCircle(c, 5.6, Paint()..color = Colors.black54);
    canvas.drawCircle(
      c,
      4.8,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE3E2E8), Color(0xFF66646E)],
        ).createShader(box),
    );
    for (final a in [angle, angle + math.pi / 2]) {
      final d = Offset(math.cos(a), math.sin(a)) * 3;
      canvas.drawLine(
        c - d,
        c + d,
        Paint()
          ..color = Colors.black87
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(FxPlatePainter old) => old.look != look;
}

/// Lo quieto del instrumento de aguja: el cuadrante amarillo con su escala.
class NeedleFacePainter extends CustomPainter {
  const NeedleFacePainter();

  static const _marks = [
    (-30.0, ''), (-20.0, '20'), (-10.0, '10'), (-6.0, '6'), (-3.0, '3'), (0.0, '0'), (3.0, '3'), //
  ];

  /// De dB a ángulo: -30 a la izquierda, +3 a la derecha, más apretado abajo.
  static double angle(double db) {
    final t = math.pow(((db + 30) / 33).clamp(0.0, 1.0), 1.5).toDouble();
    return -math.pi / 2 + (t - 0.5) * 1.65;
  }

  static Offset pivot(Size s) => Offset(s.width / 2, s.height * 1.02);
  static double reach(Size s) => math.min(s.height * 0.74, s.width * 0.48);

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6));
    canvas.drawRRect(r, Paint()..color = const Color(0xFF0D0D10));
    final face = r.deflate(4);
    canvas.drawRRect(
      face,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, 0.7),
          radius: 1.1,
          colors: [Color(0xFFFFEBB0), Color(0xFFF0C767), Color(0xFFB9883A)],
        ).createShader(face.outerRect),
    );
    const black = Color(0xFF1B1712), red = Color(0xFFC62B1E);
    final c = pivot(size), l = reach(size);
    Offset at(double a, double d) => c + Offset(math.cos(a), math.sin(a)) * d;
    final box = Rect.fromCircle(center: c, radius: l);
    canvas.drawArc(
      box,
      angle(-30),
      angle(0) - angle(-30),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = black,
    );
    canvas.drawArc(
      box,
      angle(0),
      angle(3) - angle(0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = red,
    );
    for (final (db, text) in _marks) {
      final a = angle(db);
      final color = db >= 0 ? red : black;
      canvas.drawLine(
        at(a, l),
        at(a, l + 5),
        Paint()
          ..color = color
          ..strokeWidth = 1.4,
      );
      _centered(canvas, text, Skin.digits.copyWith(fontSize: 11, color: color), at(a, l + 11));
    }
    if (l > 60) {
      _centered(
        canvas,
        t('VUELTA · dB', 'RETURN · dB'),
        Skin.label.copyWith(fontSize: 11, color: const Color(0xFF3B2F1C)),
        Offset(c.dx, c.dy - l * 0.6),
      );
    }
  }

  @override
  bool shouldRepaint(NeedleFacePainter old) => false;
}

class NeedlePainter extends CustomPainter {
  NeedlePainter(this.meters, this.id) : super(repaint: meters);
  final Meters meters;
  final String id;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)).deflate(4));
    final c = NeedleFacePainter.pivot(size);
    // El 0 del cuadrante son -12 dBFS, para que se mueva con niveles normales.
    final a = NeedleFacePainter.angle(meters.level([id]) + 12);
    final tip = c + Offset(math.cos(a), math.sin(a)) * (NeedleFacePainter.reach(size) + 4);
    const shift = Offset(2, 2);
    canvas.drawLine(
      c + shift,
      tip + shift,
      Paint()
        ..color = const Color(0x44000000)
        ..strokeWidth = 2,
    );
    canvas.drawLine(
      c,
      tip,
      Paint()
        ..color = const Color(0xFF14110D)
        ..strokeWidth = 1.8,
    );
    canvas.drawCircle(c, size.height * 0.14, Paint()..color = const Color(0xFF16140F));
  }

  @override
  bool shouldRepaint(NeedlePainter old) => old.meters != meters || old.id != id;
}

/// Perilla con la forma de la época del aparato.
class FxKnobPainter extends CustomPainter {
  const FxKnobPainter(this.value, this.look, this.bipolar);
  final double? value;
  final FxLook look;
  final bool bipolar;

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final k = look.knob;
    final c = size.center(const Offset(0, 2));
    final room = math.min(size.width, size.height) / 2 - 3;
    if (room < 10) return;
    final numbers = k.scale == KnobScale.numbers && room > 28;
    final outer = room - (numbers ? 5 : 0);
    Offset at(double a, double r) => c + Offset(math.cos(a), math.sin(a)) * r;
    final v = value;
    final r = outer - (numbers ? 11 : 8);

    final n = k.scale == KnobScale.leds ? 21 : 11;
    for (var i = 0; i < n; i++) {
      final t = i / (n - 1);
      final a = _start + _sweep * t;
      if (k.scale == KnobScale.leds) {
        final on =
            v != null &&
            (bipolar ? (t - 0.5).abs() < 0.01 || (t > 0.5 ? t <= v + 0.01 : t >= v - 0.01) : t <= v + 0.01);
        canvas.drawCircle(
          at(a, outer),
          math.max(2, outer * 0.045),
          Paint()..color = on ? look.led : look.led.withValues(alpha: 0.15),
        );
      } else if (numbers) {
        canvas.drawLine(
          at(a, r + 1.5),
          at(a, r + 5),
          Paint()
            ..color = look.ink
            ..strokeWidth = 1.2,
        );
        _centered(
          canvas,
          bipolar ? '${(i - 5).abs()}' : '$i',
          Skin.label.copyWith(fontSize: 10, height: 1, letterSpacing: 0, color: look.ink),
          at(a, outer),
        );
      } else {
        final big = i % 5 == 0;
        canvas.drawLine(
          at(a, r + 2),
          at(a, outer - (big ? 0 : 2)),
          Paint()
            ..color = look.ink.withValues(alpha: big ? 1 : 0.7)
            ..strokeWidth = big ? 2 : 1.2,
        );
      }
    }

    final box = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c + const Offset(0, 4),
      r * (k.shape == KnobShape.chicken ? 0.7 : 1),
      Paint()
        ..color = Colors.black54
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    Paint dome(Color color, [double up = 0.35, double down = 0.5]) => Paint()
      ..shader = LinearGradient(
        begin: const Alignment(-0.5, -1),
        end: const Alignment(0.5, 1),
        colors: [
          Color.lerp(color, Colors.white, up)!, color, Color.lerp(color, Colors.black, down)!, //
        ],
      ).createShader(box);
    Paint edge(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    final a = _start + _sweep * (v ?? 0);

    switch (k.shape) {
      case KnobShape.chicken: // pico de gallo
        canvas.drawCircle(c, r * 0.64, dome(k.body));
        canvas.drawCircle(c, r * 0.64, edge(Colors.black45));
        final path = Path()
          ..addPolygon([
            at(a, r), at(a + 0.9, r * 0.46), at(a + math.pi - 0.42, r * 0.84), //
            at(a + math.pi + 0.42, r * 0.84), at(a - 0.9, r * 0.46),
          ], true);
        canvas.drawPath(path, dome(k.body, 0.45, 0.25));
        canvas.drawPath(path, edge(const Color(0x88000000)));
      case KnobShape.skirt: // falda ancha y copa alta
        canvas.drawCircle(c, r, dome(k.body, 0.22));
        canvas.drawCircle(c, r * 0.64, dome(Color.lerp(k.body, Colors.white, 0.1)!, 0.4));
        canvas.drawCircle(c, r * 0.64, edge(Colors.black54));
      case KnobShape.fluted: // con gajos
        final path = Path()
          ..addPolygon([
            for (var i = 0; i < 72; i++) at(i * math.pi / 36, r * (0.97 - 0.03 * math.cos(i * math.pi / 3))),
          ], true);
        canvas.drawPath(path, dome(k.body, 0.25));
      case KnobShape.flat:
        canvas.drawCircle(c, r, dome(k.body, 0.12, 0.3));
        canvas.drawCircle(c, r - 1, edge(const Color(0x55FFFFFF)));
      case KnobShape.round:
        canvas.drawCircle(c, r, dome(k.body, 0.4));
        final grip = Paint()
          ..color = const Color(0x59000000)
          ..strokeWidth = 1.2;
        for (var i = 0; i < 32; i++) {
          canvas.drawLine(at(i * math.pi / 16, r * 0.88), at(i * math.pi / 16, r), grip);
        }
        canvas.drawCircle(c, r * 0.78, dome(k.body, 0.28, 0.2));
    }
    final cap = k.cap;
    if (cap != null) {
      final shine = Color.lerp(cap, Colors.white, 0.3)!;
      final dark = Color.lerp(cap, Colors.black, 0.3)!;
      canvas.drawCircle(
        c,
        r * 0.62,
        Paint()..shader = SweepGradient(colors: [shine, dark, shine, dark, shine]).createShader(box),
      );
      canvas.drawCircle(c, r * 0.62, edge(Colors.black45));
    }
    if (v == null) return;
    final from = switch (k.shape) {
      KnobShape.chicken => 0.1,
      _ => cap == null ? 0.3 : 0.64,
    };
    canvas.drawLine(
      at(a, r * from),
      at(a, r * 0.93),
      Paint()
        ..color = k.line
        ..strokeWidth = k.shape == KnobShape.chicken ? 2 : 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(FxKnobPainter old) => old.value != value || old.look != look || old.bipolar != bipolar;
}
