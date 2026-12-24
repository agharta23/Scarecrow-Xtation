import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fx_looks.dart';

/// El dibujo de la tapa, en una ventanita oscura: cuenta qué hace el efecto.
class FxArtPainter extends CustomPainter {
  const FxArtPainter(this.art, this.ink);
  final FxArt art;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5));
    canvas.drawRRect(box, Paint()..color = const Color(0xF00B0B0E));
    canvas.save();
    canvas.clipRRect(box);
    final w = size.width, h = size.height;
    Paint line([double a = 1, double t = 1.4]) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = t
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink.withValues(alpha: a.clamp(0, 1));
    Paint fill([double a = 1]) => Paint()..color = ink.withValues(alpha: a.clamp(0, 1));
    void curve(double Function(double t) y, {double a = 1, double t = 1.6}) {
      final path = Path()..moveTo(0, y(0));
      for (double x = 2; x <= w; x += 2) {
        path.lineTo(x, y(x / w));
      }
      canvas.drawPath(path, line(a, t));
    }

    // Barra de [level] 0..1 apoyada abajo.
    void bar(double x, double level, double width, [double a = 1]) =>
        canvas.drawRect(Rect.fromLTRB(x, h - 5 - level * (h - 12), x + width, h - 5), fill(a));
    double bell(double t, double center, double width) =>
        math.exp(-math.pow((t - center) / width, 2)).toDouble();

    switch (art) {
      case FxArt.hall: // arcos que se van achicando
        for (var i = 0; i < 6; i++) {
          final k = math.pow(0.72, i).toDouble();
          final r = Rect.fromCenter(
              center: Offset(w / 2, h * 0.62), width: w * 0.86 * k, height: h * 1.02 * k);
          canvas.drawPath(
              Path()
                ..moveTo(r.left, r.bottom)
                ..lineTo(r.left, r.center.dy)
                ..arcToPoint(Offset(r.right, r.center.dy),
                    radius: Radius.elliptical(r.width / 2, r.height / 2))
                ..lineTo(r.right, r.bottom),
              line(1 - i * 0.13));
        }
      case FxArt.air: // ondas que se abren
        final c = Offset(w * 0.1, h / 2);
        for (var i = 1; i < 9; i++) {
          canvas.drawArc(Rect.fromCircle(center: c, radius: i * w * 0.105), -0.75, 1.5, false,
              line(1.08 - i * 0.12, 2));
        }
        canvas.drawCircle(c, 4, fill());
      case FxArt.plate: // chapa colgada de resortes
        final r = Rect.fromLTRB(w * 0.2, h * 0.24, w * 0.8, h * 0.76);
        canvas.drawRect(
            r,
            Paint()
              ..shader = const LinearGradient(colors: [
                Color(0xFF8D949E), Color(0xFFE2E6EC), Color(0xFF7A818B), Color(0xFFC8CDD5), //
              ]).createShader(r));
        for (final (from, to) in [
          (Offset.zero, r.topLeft), (Offset(w, 0), r.topRight), //
          (Offset(0, h), r.bottomLeft), (Offset(w, h), r.bottomRight),
        ]) {
          final d = to - from;
          final n = Offset(-d.dy, d.dx) / d.distance * 3;
          final path = Path()..moveTo(from.dx, from.dy);
          for (var i = 1; i < 10; i++) {
            final p = from + d * (i / 10) + (i.isEven ? n : -n);
            path.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(path..lineTo(to.dx, to.dy), line(0.9, 1.2));
        }
      case FxArt.room || FxArt.chamber: // un cuarto en perspectiva, con el rebote
        final back =
            Rect.fromCenter(center: Offset(w * 0.52, h * 0.48), width: w * 0.36, height: h * 0.42);
        final front = Rect.fromLTRB(5, 5, w - 5, h - 5);
        canvas.drawRect(back, line());
        canvas.drawRect(front, line(0.8));
        for (final (a, b) in [
          (front.topLeft, back.topLeft), (front.topRight, back.topRight), //
          (front.bottomLeft, back.bottomLeft), (front.bottomRight, back.bottomRight),
        ]) {
          canvas.drawLine(a, b, line(0.7));
        }
        canvas.drawPath(
            Path()
              ..moveTo(w * 0.16, h * 0.82)
              ..lineTo(w * 0.42, h * 0.3)
              ..lineTo(w * 0.86, h * 0.62)
              ..lineTo(w * 0.6, h * 0.86),
            line(0.5, art == FxArt.chamber ? 2.6 : 1.2));
        canvas.drawCircle(Offset(w * 0.16, h * 0.82), 3, fill());
      case FxArt.gate:
        for (var i = 0; i < 26; i++) {
          final t = i / 26;
          bar(5 + t * (w - 10), t < 0.62 ? 0.82 - t * 0.25 : 0.06, w / 44, t < 0.62 ? 1 : 0.4);
        }
      case FxArt.reverse:
        for (var i = 0; i < 26; i++) {
          final t = i / 26;
          bar(5 + t * (w - 10), t < 0.78 ? math.pow(t / 0.78, 2.2) * 0.9 + 0.04 : 0.04, w / 44);
        }
      case FxArt.echo:
        for (var i = 0; i < 8; i++) {
          bar(w * 0.06 + i * w * 0.115, math.pow(0.74, i) * 0.9, w * 0.045, 1 - i * 0.1);
        }
      case FxArt.taps:
        for (final (t, l) in const [
          (0.06, 0.9), (0.28, 0.62), (0.5, 0.78), (0.64, 0.4), (0.86, 0.54), //
        ]) {
          final top = Offset(w * t, h - 5 - l * (h - 14));
          canvas.drawLine(Offset(top.dx, h - 5), top, line(0.8, 2));
          canvas.drawCircle(top, 4, fill());
        }
      case FxArt.wave:
        for (final (i, a) in const [(0, 1.0), (1, 0.6), (2, 0.35)]) {
          curve((t) => h / 2 + math.sin(t * math.pi * 4 + i * 0.7) * h * (0.32 - i * 0.04),
              a: a, t: 2);
        }
      case FxArt.jet:
        for (var i = 0; i < 5; i++) {
          curve(
              (t) =>
                  h * 0.5 +
                  math.sin(t * math.pi * (2.2 + i * 0.35) + i * 0.2) * h * 0.36 * (1 - i * 0.1),
              a: 1 - i * 0.18);
        }
      case FxArt.phase:
        for (var i = 0; i < 2; i++) {
          curve(
              (t) =>
                  h * 0.22 + math.pow(math.cos(t * math.pi * 4 + i * 0.5).abs(), 12) * h * 0.62,
              a: i == 0 ? 1 : 0.45,
              t: 2);
        }
      case FxArt.filter:
        for (var i = 0; i < 4; i++) {
          final c = 0.4 + i * 0.13;
          curve((t) {
            final low = 1 / (1 + math.pow(t / (c + 0.03), 10));
            return h * 0.88 - (low * 0.42 + bell(t, c, 0.05) * 0.36) * h;
          }, a: 1 - i * 0.22, t: 2);
        }
      case FxArt.rotor:
        final c = Offset(w / 2, h * 0.5);
        canvas.drawOval(Rect.fromCenter(center: c, width: w * 0.8, height: h * 0.8), line(0.5));
        for (final s in const [-1.0, 1.0]) {
          canvas.drawPath(
              Path()
                ..moveTo(c.dx, c.dy - 3)
                ..quadraticBezierTo(c.dx + s * w * 0.2, c.dy - 3, c.dx + s * w * 0.32, c.dy - h * 0.26)
                ..lineTo(c.dx + s * w * 0.32, c.dy + h * 0.26)
                ..quadraticBezierTo(c.dx + s * w * 0.2, c.dy + 3, c.dx, c.dy + 3)
                ..close(),
              fill(0.85));
        }
        canvas.drawCircle(c, 6, Paint()..color = const Color(0xFF0B0B0E));
        canvas.drawCircle(c, 6, line());
      case FxArt.pan:
        curve((t) =>
            h / 2 +
            math.sin(t * math.pi * 24) *
                h * 0.4 * (0.25 + 0.75 * math.pow(math.sin(t * math.pi * 3), 2)));
      case FxArt.keys:
        const n = 10;
        final k = w / n;
        for (var i = 0; i < n; i++) {
          canvas.drawRect(Rect.fromLTRB(i * k + 1, 4, (i + 1) * k - 1, h - 4),
              Paint()..color = (i == 0 || i == 7) ? ink : const Color(0xFFDAD8D2));
        }
        for (var i = 0; i < n - 1; i++) {
          if (i % 7 == 2 || i % 7 == 6) continue;
          canvas.drawRect(Rect.fromLTRB((i + 0.7) * k, 4, (i + 1.3) * k, h * 0.6),
              Paint()..color = const Color(0xFF101013));
        }
      case FxArt.eq:
        for (var i = 1; i < 10; i++) {
          canvas.drawLine(Offset(w * i / 10, 0), Offset(w * i / 10, h), line(0.14, 1));
        }
        curve(
            (t) =>
                h * (0.5 - bell(t, 0.2, 0.11) * 0.32 + bell(t, 0.48, 0.09) * 0.28 - bell(t, 0.8, 0.12) * 0.26),
            t: 2.2);
      case FxArt.tubeEq: // realce y atenuación juntos en los graves, campana ancha arriba
        canvas.drawLine(Offset(4, h / 2), Offset(w - 4, h / 2), line(0.25, 1));
        curve(
            (t) =>
                h * (0.5 - bell(t, 0.12, 0.12) * 0.34 + bell(t, 0.34, 0.07) * 0.16 - bell(t, 0.78, 0.14) * 0.3),
            t: 2.4);
      case FxArt.deess:
        for (var i = 0; i < 34; i++) {
          final t = i / 34;
          final l = 0.5 + 0.3 * math.sin(i * 1.7) * math.cos(i * 0.6);
          final cut = t > 0.62 && t < 0.86;
          bar(5 + t * (w - 10), l * (cut ? 0.35 : 1), w / 56, cut ? 1 : 0.45);
        }
      case FxArt.transient:
        final path = Path()
          ..moveTo(4, h - 6)
          ..lineTo(w * 0.14, h * 0.1)
          ..quadraticBezierTo(w * 0.24, h * 0.52, w * 0.45, h * 0.56)
          ..quadraticBezierTo(w * 0.75, h * 0.62, w - 4, h - 6);
        canvas.drawPath(Path.from(path)..close(), fill(0.22));
        canvas.drawPath(path, line(1, 2.2));
      case FxArt.limit:
        final top = h * 0.3;
        canvas.drawLine(Offset(4, top), Offset(w - 4, top), line(0.5, 1));
        curve((t) => math.max(top, h * 0.5 - math.sin(t * math.pi * 5) * h * 0.42), t: 2);
      case FxArt.bands:
        for (var i = 0; i < 5; i++) {
          final path = Path()..moveTo(0, h);
          for (double x = 0; x <= w; x += 2) {
            final d = math.exp(-math.pow((x / w - (i + 0.5) / 5) / 0.085, 4));
            path.lineTo(x, h - 4 - d * h * (0.55 + 0.25 * math.sin(i * 2.1)));
          }
          canvas.drawPath(path..lineTo(w, h),
              Paint()..color = HSVColor.fromAHSV(0.55, i * 62.0, 0.6, 1).toColor());
        }
      case FxArt.tubes: // válvulas prendidas
        final n = math.max(2, (w / (h * 0.62)).floor());
        for (var i = 0; i < n; i++) {
          final c = Offset(w * (i + 0.5) / n, h * 0.5);
          final tw = h * 0.36;
          canvas.drawCircle(
              c + Offset(0, h * 0.1),
              h * 0.36,
              Paint()
                ..color = const Color(0x8CFF7A1E)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
          final glass = RRect.fromLTRBAndCorners(
              c.dx - tw / 2, h * 0.08, c.dx + tw / 2, h * 0.84,
              topLeft: Radius.circular(tw / 2), topRight: Radius.circular(tw / 2));
          canvas.drawRRect(glass, Paint()..color = const Color(0x33FFE2C0));
          canvas.drawRRect(
              glass, Paint()..style = PaintingStyle.stroke..color = const Color(0xAAFFE8CC));
          canvas.drawRect(Rect.fromCenter(center: c, width: tw * 0.5, height: h * 0.34),
              Paint()..color = const Color(0xFF4A4650));
          canvas.drawLine(c - Offset(0, h * 0.2), c + Offset(0, h * 0.24),
              Paint()..color = const Color(0xFFFFC36B)..strokeWidth = 2.5);
          canvas.drawRect(Rect.fromLTRB(c.dx - tw / 2, h * 0.84, c.dx + tw / 2, h),
              Paint()..color = const Color(0xFF241A16));
        }
      case FxArt.harmonics:
        for (var i = 0; i < 12; i++) {
          final l = i == 0 ? 0.92 : (i.isEven ? 0.5 : 0.7) * math.pow(0.88, i) + 0.06;
          bar(w * 0.05 + i * w * 0.078, l, w * 0.03, i == 0 ? 0.5 : 1);
        }
      case FxArt.field: // apertura estéreo
        final c = Offset(w / 2, h - 6);
        for (final r in const [0.9, 0.62, 0.34]) {
          canvas.drawArc(
              Rect.fromCircle(center: c, radius: h * r), math.pi, math.pi, false, line(0.4));
        }
        for (var i = 0; i < 7; i++) {
          final a = math.pi * (0.14 + i * 0.12);
          final long = h * (0.5 + 0.35 * math.sin(i * 2.3).abs());
          canvas.drawLine(c, c - Offset(math.cos(a), math.sin(a)) * long, line(0.9, 2.4));
        }
      case FxArt.speaker: // tela de parlante
        for (double x = -h; x < w; x += 5) {
          canvas.drawLine(Offset(x, 0), Offset(x + h, h), Paint()..color = const Color(0x66B88A4A));
          canvas.drawLine(Offset(x, h), Offset(x + h, 0), Paint()..color = const Color(0x66D9B57A));
        }
        for (final f in w > h * 1.9 ? const [0.27, 0.73] : const [0.5]) {
          final c = Offset(w * f, h / 2);
          canvas.drawCircle(c, h * 0.42, Paint()..color = const Color(0x99000000));
          canvas.drawCircle(c, h * 0.42,
              Paint()..style = PaintingStyle.stroke..color = const Color(0x88D9B57A));
          canvas.drawCircle(c, h * 0.15, Paint()..color = const Color(0xFF3A302A));
        }
    }
    canvas.restore();
    canvas.drawRRect(box.deflate(0.5),
        Paint()..style = PaintingStyle.stroke..color = const Color(0x66FFFFFF));
  }

  @override
  bool shouldRepaint(FxArtPainter old) => old.art != art || old.ink != ink;
}
