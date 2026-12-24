import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../logic/db_scale.dart';
import '../logic/look.dart';
import '../logic/meters.dart';
import 'baked.dart';
import 'skin.dart';
import 'upright_drag.dart';

/// Fader de consola con escala en dB y vúmetro al costado.
///
/// Se arrastra en forma relativa: tocarlo NO lo hace saltar, para que un roce
/// en vivo no cambie un nivel de golpe. Doble toque = [onReset].
class ConsoleFader extends StatefulWidget {
  const ConsoleFader({
    super.key,
    required this.level,
    required this.color,
    required this.meters,
    required this.meterChannels,
    this.onChanged,
    this.onReset,
    this.speed = 1,
    this.base = true,
    this.gain,
    this.alert = false,
    this.big = false,
  });

  /// Master o subgrupo: tapa más grande y con los colores al revés, para no confundirlo.
  final bool big;

  /// Rojo entero, sea cual sea la tapa elegida (modo GAIN).
  final bool alert;

  /// Con la escala y la ranura (ver [FaderBase]).
  final bool base;

  /// Para la escala: null = fader común; si no, hasta cuántos dB llega la ganancia.
  final double? gain;

  /// Posición 0..1, o null si la consola todavía no contestó.
  final double? level;
  final Color color;
  final Meters meters;
  final List<String> meterChannels;
  final ValueChanged<double>? onChanged;
  final VoidCallback? onReset;

  /// Menos de 1 = ajuste fino.
  final double speed;

  @override
  State<ConsoleFader> createState() => _ConsoleFaderState();
}

class _ConsoleFaderState extends State<ConsoleFader> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null && widget.level != null;
    return LayoutBuilder(
      builder: (context, box) {
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final travel = box.maxHeight - _FaderPainter.capHeight(box.maxHeight);
        return WheelTurn(
          // Una muesca, 1 % del recorrido.
          onTurn: !enabled
              ? null
              : (n) =>
                    widget.onChanged!((widget.level! + n * 0.01 * widget.speed).clamp(0.0, 1.0).toDouble()),
          child: UprightDrag(
            enabled: enabled,
            onDoubleTap: widget.onReset,
            onStart: () => setState(() => _drag = widget.level),
            onMove: (dy) {
              final v = (_drag ?? widget.level!) - dy / travel * widget.speed;
              _drag = v.clamp(0.0, 1.0).toDouble();
              widget.onChanged!(_drag!);
            },
            onEnd: () {
              if (_drag != null && mounted) setState(() => _drag = null);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.base) FaderBase(gain: widget.gain),
                RepaintBoundary(
                  child: CustomPaint(painter: _MeterPainter(widget.meters, widget.meterChannels, ratio)),
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _FaderPainter(
                      widget.level,
                      widget.alert ? Skin.red : widget.color,
                      _drag != null,
                      ratio,
                      widget.alert,
                      widget.big,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Lo que no se mueve de un fader: escala, ranura y LEDs apagados.
class FaderBase extends StatelessWidget {
  const FaderBase({super.key, this.gain, this.strip});

  /// La tira donde va, para traer su chapa de fondo y no dibujar dos veces el mismo lugar.
  final FaderFloor? strip;

  /// Null = fader común; si no, hasta cuántos dB llega la ganancia (desde -12).
  final double? gain;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _BasePainter(MediaQuery.devicePixelRatioOf(context), gain, strip, Look.current.value.metal),
  );
}

/// Tamaño de la tira, dónde está el fader adentro y si es la clara.
typedef FaderFloor = ({Size size, Rect fader, double radius, bool light});

class _BasePainter extends CustomPainter {
  _BasePainter(this.ratio, this.gain, this.strip, this.metal) : super(repaint: Baked.epoch);

  /// Las 18 tiras miden lo mismo: se dibuja una sola vez para todas.
  static final _cache = ImageCacheOf<Object>(12);
  final double? gain;
  final double ratio;
  final FaderFloor? strip;
  final int metal;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final floor = strip;
    if (floor != null) {
      final image = _cache.get((floor, gain, ratio, metal), floor.size, ratio, (c) {
        paintMetal(c, floor.size, ratio, radius: floor.radius, light: floor.light);
        c.translate(floor.fader.left, floor.fader.top);
        _FaderPainter._scale(c, floor.fader.size, gain);
        _MeterPainter._draw(c, floor.fader.size, ratio, false, 0, 1 << 20);
      });
      return drawSlice(
        canvas,
        image,
        Offset.zero,
        Rect.fromLTRB(0, floor.fader.top, floor.size.width, floor.fader.bottom),
        ratio,
      );
    }
    final image = _cache.get((size, gain, ratio), size, ratio, (c) {
      _FaderPainter._scale(c, size, gain);
      _MeterPainter._draw(c, size, ratio, false, 0, 1 << 20);
    });
    drawBaked(canvas, image, Offset.zero, ratio);
  }

  @override
  bool shouldRepaint(_BasePainter old) =>
      old.ratio != ratio || old.gain != gain || old.strip != strip || old.metal != metal;
}

const double _meterWidth = 7;

/// Columna de LEDs a la derecha: verde, amarillo desde -18 y rojo desde -6 dBFS.
class _MeterPainter extends CustomPainter {
  _MeterPainter(this.meters, this.channels, this.ratio) : super(repaint: meters);
  final double ratio;

  /// La columna entera apagada y la columna entera prendida: después solo se copian pedazos.
  static final _cache = ImageCacheOf<Object>(12);
  static const double _step = 5;
  final Meters meters;
  final List<String> channels;

  static Rect _box(Size size) {
    final pad = _FaderPainter.capHeight(size.height) / 2 - 8;
    return Rect.fromLTWH(size.width - _meterWidth - 3, pad, _meterWidth, size.height - pad * 2);
  }

  /// Copia los LEDs de [from] a [to] (sin incluirlo), contando desde abajo.
  static void _draw(Canvas canvas, Size size, double ratio, bool lit, int from, int to) {
    final box = _box(size);
    final n = (box.height / _step).floor();
    if (n <= 0 || from >= to) return;
    final full = Size(_meterWidth + 3, box.height + 3);
    final image = _cache.get((full, lit, ratio), full, ratio, (c) => _column(c, full, n, lit));
    final at = box.topLeft - const Offset(1.5, 1.5);
    if (to >= n && from == 0) return drawBaked(canvas, image, at, ratio);
    drawSlice(
      canvas,
      image,
      at,
      Rect.fromLTRB(0, full.height - 1.5 - to * _step, full.width, full.height - 1.5 - from * _step),
      ratio,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = (_box(size).height / _step).floor();
    if (n <= 0) return;
    final level = Meters.position(meters.level(channels));
    final peak = Meters.position(meters.peak(channels));
    final on = (level * n + 0.5).floor().clamp(0, n);
    _draw(canvas, size, ratio, true, 0, on);
    final peakAt = peak <= 0 ? -1 : (peak * n).ceil() - 1;
    if (peakAt >= on) _draw(canvas, size, ratio, true, peakAt, peakAt + 1);
  }

  static void _column(Canvas canvas, Size size, int n, bool on) {
    final box = (Offset.zero & size).deflate(1.5);
    if (!on) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(2)),
        Paint()..color = Skin.black,
      );
    }
    for (var i = 0; i < n; i++) {
      final pos = (i + 0.5) / n;
      final db = Meters.floorDb * (1 - pos);
      final color = db > -6 ? Skin.red : (db > -18 ? Skin.amber : Skin.green);
      canvas.drawRect(
        Rect.fromLTWH(box.left, box.bottom - (i + 1) * _step + 1, box.width, _step - 1.5),
        Paint()..color = on ? color : color.withValues(alpha: 0.13),
      );
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.ratio != ratio || old.meters != meters || !listEquals(old.channels, channels);
}

class _FaderPainter extends CustomPainter {
  _FaderPainter(this.level, this.color, this.active, this.ratio, this.alert, this.big)
    : super(repaint: Baked.epoch);
  final bool alert;
  final bool big;
  late final int style = alert ? 0 : Look.current.value.caps;
  late final int skin = Look.current.value.style;
  final double ratio;

  static final _lights = ImageCacheOf<Object>(24);
  static final _caps = ImageCacheOf<Object>(40);
  static const double _blur = 12;
  static const double _shadow = 24;
  final double? level;
  final Color color;
  final bool active;

  /// En pantallas bajas el fader se achica para no perder recorrido.
  static double capHeight(double height) => (height * 0.2).clamp(38.0, 60.0);
  static const _marks = [10, 5, 0, -5, -10, -20, -30, -40, -60];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final v = level;
    if (v == null) return;
    final cap = capHeight(size.height);
    final half = cap / 2;
    final usable = size.width - _meterWidth - 6;
    final cx = size.width >= 50 ? usable / 2 + 5 : usable / 2;
    final y = half + (1 - v) * (size.height - cap);

    // Luz dentro de la ranura, desde el fader hasta abajo.
    final end = size.height - half + 5;
    final glow = Size(_blur * 2, end + _blur);
    final light = _lights.get((glow, color, ratio), glow, ratio, (c) {
      final line = Rect.fromLTRB(_blur - 1.2, 0, _blur + 1.2, end);
      c.drawRect(
        line,
        Paint()
          ..color = color.withValues(alpha: 0.8)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      c.drawRect(line, Paint()..color = color);
    });
    drawSlice(canvas, light, Offset(cx - _blur, 0), Rect.fromLTRB(0, y, glow.width, glow.height), ratio);

    var width = (usable * 0.62).clamp(usable < 26 ? usable : 26.0, 44.0);
    var height = cap;
    if (big) {
      // Solo crece el dibujo: el recorrido es el mismo, así el 0 queda alineado con los demás.
      width = math.min(width * 1.3, usable + 5);
      height = cap + 8;
    }
    final box = Size(width + _shadow * 2, height + _shadow * 2);
    final knob = _caps.get(
      (box, color, active, ratio, style, alert, big, skin),
      box,
      ratio,
      (c) => _cap(c, box.center(Offset.zero), width, height),
    );
    drawBaked(canvas, knob, Offset(cx - box.width / 2, y - box.height / 2), ratio);
  }

  /// Lo que no se mueve: la escala y la ranura.
  static void _scale(Canvas canvas, Size size, double? gain) {
    final cap = capHeight(size.height);
    final half = cap / 2;
    final travel = size.height - cap;
    double yOf(double v) => half + (1 - v) * travel;
    final usable = size.width - _meterWidth - 6;
    final wide = size.width >= 50;
    final cx = wide ? usable / 2 + 5 : usable / 2;

    // Escala.
    final marks = gain == null
        ? _marks
        : (gain > 30 ? const [60, 48, 36, 24, 12, 0, -12] : const [20, 10, 0, -12]);
    for (final db in marks) {
      final y = yOf(gain == null ? dbToLevel(db.toDouble()) : (db + 12) / (gain + 12));
      final zero = db == 0;
      final p = Paint()
        ..color = zero ? Skin.style.panelInk : Skin.style.panelDim.withValues(alpha: 0.7)
        ..strokeWidth = zero ? 1.6 : 1;
      canvas.drawLine(Offset(cx - 15, y), Offset(cx - 6, y), p);
      canvas.drawLine(Offset(cx + 6, y), Offset(cx + 15, y), p);
      if (wide)
        _text(canvas, '${db.abs()}', Offset(cx - 17, y), zero ? Skin.style.panelInk : Skin.style.panelDim);
    }
    if (wide && gain == null) _text(canvas, '∞', Offset(cx - 17, yOf(0)), Skin.style.panelDim);

    // Ranura.
    final slot = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - 3, half - 8, cx + 3, size.height - half + 8),
      const Radius.circular(3),
    );
    canvas.drawRRect(slot.shift(const Offset(0, 1)), Paint()..color = const Color(0x40FFFFFF));
    canvas.drawRRect(slot, Paint()..color = Skin.style.slot);
  }

  void _cap(Canvas canvas, Offset c, double width, double height) {
    final st = SkinStyle.all[skin];
    final rect = Rect.fromCenter(center: c, width: width, height: height);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(st.capRadius));
    if (st.capFlat || st.capOutline) return _plainCap(canvas, c, rect, rr, width, st);
    canvas.drawRRect(
      rr.shift(const Offset(0, 7)),
      Paint()
        ..color = const Color(0xB0000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    if (active) {
      canvas.drawRRect(
        rr.inflate(2),
        Paint()
          ..color = color.withValues(alpha: 0.7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }
    // Cuerpo: dos rampas que bajan hacia el hueco del dedo.
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors:
              st.capBody ??
              const [
                Color(0xFFF2F0F6), Color(0xFFB9B7C1), Color(0xFF77757F), Color(0xFF4A4851), //
                Color(0xFF8D8B96), Color(0xFFC4C2CC), Color(0xFF6B6973),
              ],
          stops: const [0, 0.1, 0.36, 0.5, 0.64, 0.9, 1],
        ).createShader(rect),
    );
    // Tinte con el color del canal, o el de la tapa elegida. La grande va al revés que las demás.
    final dark = big ? style != 2 : style == 2;
    if (big || (style != 1 && st.capTint)) {
      canvas.drawRRect(
        rr,
        Paint()
          ..color = dark ? const Color(0xE0161519) : color.withValues(alpha: alert ? 0.85 : 0.6)
          ..blendMode = dark ? BlendMode.multiply : BlendMode.hardLight,
      );
    }
    // Estrías de agarre.
    for (final s in const [-1, 1]) {
      for (var i = 0; i < 4; i++) {
        final y = c.dy + s * height * (0.16 + i * 0.073);
        canvas.drawLine(
          Offset(rect.left + 3, y),
          Offset(rect.right - 3, y),
          Paint()..color = const Color(0x80000000),
        );
        canvas.drawLine(
          Offset(rect.left + 3, y + 1),
          Offset(rect.right - 3, y + 1),
          Paint()..color = const Color(0x55FFFFFF),
        );
      }
    }
    // Línea central con el color del canal.
    final line = Rect.fromCenter(center: c, width: width, height: big ? 7 : 4.5);
    canvas.drawRect(
      big ? Rect.fromLTRB(line.left + 1, line.top - 1, line.right - 1, line.bottom + 1) : line.inflate(1),
      Paint()..color = const Color(0xCC000000),
    );
    canvas.drawRect(line, Paint()..color = (big ? !dark : style == 0) ? Colors.white : color);
    if (big) {
      canvas.drawRRect(
        rr.deflate(1.25),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = dark ? color : Colors.white,
      );
    }
    canvas.drawRRect(
      rr.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0xFF141317),
    );
  }

  /// Tapas sin relieve: DIGITAL (plana, gris con la raya del canal) y NEÓN (negra con el borde del color
  /// del canal, que brilla). Menos sombras: menos trabajo para la tablet.
  void _plainCap(Canvas canvas, Offset c, Rect rect, RRect rr, double width, SkinStyle st) {
    if (st.capOutline) {
      canvas.drawRRect(
        rr.inflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 5 : 3
          ..color = color.withValues(alpha: active ? 0.9 : 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawRRect(rr, Paint()..color = const Color(0xFF161D21));
      canvas.drawRRect(
        rr.deflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = big ? 2.5 : 1.8
          ..color = color,
      );
      final line = Rect.fromCenter(center: c, width: width - 8, height: big ? 4 : 3);
      canvas.drawRect(line, Paint()..color = Color.lerp(color, Colors.white, 0.4)!);
      return;
    }
    // Clara, para que se vea sobre el negro (el autor: con tapas negras en fondo negro no se notaba).
    canvas.drawRRect(rr, Paint()..color = big ? const Color(0xFFF2F2F5) : const Color(0xFFD9DADF));
    canvas.drawRRect(
      rr.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = active ? color : const Color(0x66000000),
    );
    final line = Rect.fromCenter(center: c, width: width, height: big ? 6 : 4.5);
    // Bordecito negro arriba y abajo: en los canales blancos la raya se perdía en la tapa blanca (el autor).
    canvas.drawRect(
      Rect.fromCenter(center: c, width: width, height: line.height + 4),
      Paint()..color = const Color(0xFF111114),
    );
    canvas.drawRect(line, Paint()..color = color);
  }

  static void _text(Canvas canvas, String s, Offset rightCenter, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: Skin.digits.copyWith(fontSize: 10, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, rightCenter - Offset(tp.width, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_FaderPainter old) =>
      old.big != big ||
      old.skin != skin ||
      old.style != style ||
      old.level != level ||
      old.color != color ||
      old.active != active ||
      old.ratio != ratio;
}
