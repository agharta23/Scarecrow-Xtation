import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'baked.dart';
import 'fx_looks.dart';
import 'fx_paint.dart';
import 'skin.dart';
import 'upright_drag.dart';

/// Perilla de consola con anillo de LEDs. Se gira arrastrando hacia arriba o
/// abajo, siempre en forma relativa: tocarla no la hace saltar.
class ConsoleKnob extends StatefulWidget {
  const ConsoleKnob({
    super.key,
    required this.label,
    required this.value,
    required this.text,
    required this.onChanged,
    this.color,
    this.speed = 1,
    this.step,
    this.bipolar = false,
    this.onReset,
    this.onTapValue,
  });

  final String label;

  /// 0..1, o null si la consola todavía no contestó.
  final double? value;
  final String text;
  final ValueChanged<double> onChanged;

  /// null = ámbar, o el de la cara del efecto.
  final Color? color;
  final double speed;

  /// Cuánto avanza cada muesca de la rueda del mouse (perillas de opciones: una opción).
  final double? step;

  /// El anillo se prende desde el centro (ganancias de EQ).
  final bool bipolar;
  final VoidCallback? onReset;

  /// Tocar el número, para escribir un valor exacto.
  final VoidCallback? onTapValue;

  /// Alto que le corresponde a cada ancho.
  static double heightFor(double width) => width + 30;

  @override
  State<ConsoleKnob> createState() => _ConsoleKnobState();
}

class _ConsoleKnobState extends State<ConsoleKnob> {
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    final look = FxTheme.of(context);
    final color = widget.color ?? look?.led ?? Skin.amber;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            widget.label,
            maxLines: 1,
            style: Skin.label.copyWith(fontSize: 12, height: 1.2, color: look?.ink ?? Skin.style.panelInk),
          ),
        ),
        Expanded(
          child: WheelTurn(
            onTurn: v == null
                ? null
                : (n) => widget.onChanged(
                    (v + n * (widget.step ?? 0.01 * widget.speed)).clamp(0.0, 1.0).toDouble(),
                  ),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: v == null ? null : widget.onReset,
              onVerticalDragStart: v == null ? null : (_) => _drag = v,
              onVerticalDragUpdate: v == null
                  ? null
                  : (d) {
                      _drag = (_drag - d.primaryDelta! / 220 * widget.speed).clamp(0.0, 1.0).toDouble();
                      widget.onChanged(_drag);
                    },
              child: Baked(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: look == null
                      ? _KnobPainter(v, color, widget.bipolar)
                      : FxKnobPainter(v, look, widget.bipolar),
                ),
              ),
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: v == null ? null : widget.onTapValue,
          child: Container(
            width: double.infinity,
            height: 23,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Skin.black,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: const Color(0xFF4A4852)),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                v == null ? '…' : widget.text,
                style: Skin.digits.copyWith(fontSize: 14, color: color),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _KnobPainter extends CustomPainter {
  const _KnobPainter(this.value, this.color, this.bipolar);
  final double? value;
  final Color color;
  final bool bipolar;

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(const Offset(0, 2));
    final outer = math.min(size.width, size.height) / 2 - 3;
    final r = outer - 8;
    Offset at(double angle, double radius) => c + Offset(math.cos(angle), math.sin(angle)) * radius;
    final v = value;

    // Anillo de LEDs.
    const n = 21;
    for (var i = 0; i < n; i++) {
      final t = i / (n - 1);
      final on =
          v != null &&
          (bipolar ? (t - 0.5).abs() < 0.01 || (t > 0.5 ? t <= v + 0.01 : t >= v - 0.01) : t <= v + 0.01);
      canvas.drawCircle(
        at(_start + _sweep * t, outer),
        math.max(2, outer * 0.045),
        Paint()..color = on ? color : color.withValues(alpha: 0.15),
      );
    }

    // Sombra, falda y tapa de metal.
    canvas.drawCircle(
      c + const Offset(0, 3),
      r,
      Paint()
        ..color = Colors.black87
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    final box = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF77747F), Color(0xFF1C1B20)],
        ).createShader(box),
    );
    final grip = Paint()
      ..color = Colors.black45
      ..strokeWidth = 1.4;
    for (var i = 0; i < 28; i++) {
      final a = i * math.pi / 14;
      canvas.drawLine(at(a, r * 0.86), at(a, r), grip);
    }
    canvas.drawCircle(
      c,
      r * 0.78,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0xFF8E8B97), Color(0xFF4A4852), Color(0xFF8E8B97), //
            Color(0xFF4A4852), Color(0xFF8E8B97),
          ],
        ).createShader(box),
    );
    if (v == null) return;
    final a = _start + _sweep * v;
    canvas.drawLine(
      at(a, r * 0.28),
      at(a, r * 0.92),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_KnobPainter old) => old.value != value || old.color != color || old.bipolar != bipolar;
}
