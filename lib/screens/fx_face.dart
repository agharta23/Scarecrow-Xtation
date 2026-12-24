import '../logic/lang.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/db_scale.dart' show cleanFixed;
import '../skin/baked.dart';
import '../skin/console_knob.dart';
import '../skin/fx_art.dart';
import '../skin/fx_looks.dart';
import '../skin/fx_paint.dart';
import '../skin/skin.dart';
import '../x18/channel_params.dart';
import '../x18/fx.dart';
import '../x18/fx_types.dart';
import 'detail_screen.dart' show GeqFader;
import 'param_controls.dart';

/// La cara del efecto puesto en [slot], con los controles de [from] a [to].
class FxFace extends StatelessWidget {
  const FxFace(
      {super.key,
      required this.state,
      required this.fx,
      required this.slot,
      required this.from,
      required this.to});
  final AppState state;
  final FxType fx;
  final int slot;
  final int from;
  final int to;

  FxLook get look => kFxLooks[fx.code]!;
  String _a(int i) => fxParamAddress(slot, i);
  List<int> get _all => [for (var i = from; i < to; i++) i];

  @override
  Widget build(BuildContext context) => FxTheme(
        look: look,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Baked(
                margin: 0, child: CustomPaint(size: Size.infinite, painter: FxPlatePainter(look))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: FxPlatePainter.ear + 6, vertical: 7),
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // En un celular acostado la tapa se achica: primero las perillas.
                    SizedBox(
                        height: (box.maxHeight * 0.2).clamp(36.0, 84.0),
                        child: _head(box.maxWidth)),
                    const SizedBox(height: 7),
                    Expanded(child: _body(box.maxWidth)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  // ---------- tapa ----------

  Widget _head(double width) {
    final name = Text(fx.name.toUpperCase(),
        style: look.screen
            ? Skin.digits.copyWith(
                fontSize: 25, color: look.led, shadows: [Shadow(color: look.led, blurRadius: 9)])
            : Skin.label.copyWith(
                fontSize: 29,
                fontWeight: FontWeight.w700,
                letterSpacing: 2.5,
                color: look.ink));
    final arts = [look.art, if (look.second != null) look.second!];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 5,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: look.screen ? 12 : 0, vertical: 4),
            decoration: look.screen
                ? BoxDecoration(
                    color: const Color(0xFF08090A),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: const Color(0x55FFFFFF)))
                : null,
            alignment: Alignment.centerLeft,
            child: FittedBox(fit: BoxFit.scaleDown, child: name),
          ),
        ),
        for (final a in arts) ...[
          const SizedBox(width: 8),
          Expanded(
            flex: arts.length == 1 ? 3 : 2,
            child: Baked(
                margin: 0,
                child: CustomPaint(size: Size.infinite, painter: FxArtPainter(a, look.accent))),
          ),
        ],
        // El óptico y el FET llevan la aguja grande abajo.
        if (look.needle && look.plan == FxPlan.grid && width > 330) ...[
          const SizedBox(width: 8),
          SizedBox(width: 130, child: _needle()),
        ],
      ],
    );
  }

  Widget _needle() => Stack(fit: StackFit.expand, children: [
        const Baked(
            margin: 0, child: CustomPaint(size: Size.infinite, painter: NeedleFacePainter())),
        RepaintBoundary(
            child: CustomPaint(
                size: Size.infinite, painter: NeedlePainter(state.meters, 'rtn$slot'))),
      ]);

  // ---------- controles ----------

  Widget _body(double width) {
    if (fx.isGraphicEq) return _graphic();
    final odd = [
      for (final i in _all)
        if (state.params.raw(_a(i)) case final v? when (fx.params[i] is Choice) != (v is int)) i,
    ];
    if (odd.isEmpty) {
      final special = switch (look.plan) {
        FxPlan.levers when width > 520 => _levers(),
        FxPlan.buttons => _buttons(),
        FxPlan.opto when width > 520 => _opto(),
        FxPlan.fet when width > 520 => _fet(),
        _ => null,
      };
      if (special != null) return special;
    }
    return LayoutBuilder(
      builder: (context, box) => ListView(
        padding: EdgeInsets.zero,
        children: [
          if (odd.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                  t('Hay controles de este efecto que la consola ordena distinto: quedan apagados.', 'Some controls of this effect are ordered differently by the mixer: they are disabled.'),
                  style: Skin.label.copyWith(fontSize: 13, color: look.ink)),
            ),
          _grid(box.maxWidth, odd.isEmpty ? box.maxHeight : double.infinity),
        ],
      ),
    );
  }

  /// Todos los controles a la vista y lo más grandes que se pueda: se elige cuántas filas
  /// aprovechan mejor el lugar. Si ni así entran (celular), se desliza hacia abajo.
  Widget _grid(double width, double height) {
    final n = to - from;
    const least = 58.0;
    var cols = math.max(1, (width / 92).floor()), knob = 0.0;
    for (var c = 1; c <= n; c++) {
      final rows = (n / c).ceil();
      final w = math.min(math.min(width / c - 6, 190.0), height / rows - 32);
      if (w > knob) (cols, knob) = (c, w);
    }
    final fits = knob >= least;
    if (!fits) {
      cols = math.max(1, (width / 92).floor());
      knob = math.min(width / cols - 6, 124);
    }
    final rows = (n / cols).ceil();
    final tall = fits && height.isFinite ? height / rows : ConsoleKnob.heightFor(knob) + 12;
    return Column(children: [
      for (var r = 0; r < rows; r++)
        SizedBox(
          height: tall,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = from + r * cols; i < math.min(to, from + (r + 1) * cols); i++)
              SizedBox(
                width: width / cols,
                child: Center(
                  child: SizedBox(
                      width: knob, height: ConsoleKnob.heightFor(knob), child: _control(i)),
                ),
              ),
          ]),
        ),
    ]);
  }

  Widget _control(int i) => switch (fx.params[i]) {
        final Param p => ParamKnob(key: ValueKey(_a(i)), state: state, param: p, address: _a(i)),
        final Choice c when c.options.length <= 3 =>
          ChoiceKey(key: ValueKey(_a(i)), state: state, choice: c, address: _a(i)),
        final Choice c =>
          ChoiceKnob(key: ValueKey(_a(i)), state: state, choice: c, address: _a(i)),
      };

  Widget _graphic() => LayoutBuilder(
        builder: (context, box) => ListView(
          scrollDirection: Axis.horizontal,
          // En la tablet entran las 32 bandas de una vez.
          itemExtent: math.max(box.maxWidth / (to - from), box.maxWidth > 600 ? 18 : 24),
          children: [for (final i in _all) _band(fx.params[i] as Param, _a(i))],
        ),
      );

  Widget _band(Param p, String address) {
    final v = state.params.number(address);
    return GeqFader(
      key: ValueKey(address),
      label: p.label,
      value: v,
      text: v == null ? '…' : cleanFixed(p.toReal(v), 1),
      speed: state.slow,
      color: look.led,
      onChanged: (x) => state.params.setNumber(address, x),
      onReset: () => state.params.setNumber(address, p.toOsc(0)),
    );
  }

  /// Reverb digital de los 70: palancas en vez de perillas.
  Widget _levers() {
    final keys = _all.where((i) => fx.params[i] is Choice);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in _all)
          if (fx.params[i] case final Param p)
            Expanded(
                child: FxLever(
                    key: ValueKey(_a(i)), state: state, param: p, address: _a(i), look: look)),
        SizedBox(
          width: 92,
          child: Column(children: [for (final i in keys) Expanded(child: _control(i))]),
        ),
      ],
    );
  }

  /// Chorus de botones: cuatro teclas grandes y las llaves abajo.
  Widget _buttons() {
    final big = _all.where((i) => fx.params[i].labelEs.startsWith('TECLA')).toList();
    return Column(
      children: [
        Expanded(
          flex: 3,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (n, i) in big.indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: ConsoleKey(
                      lit: state.params.integer(_a(i)) == 1,
                      color: look.led,
                      onTap: switch (state.params.integer(_a(i))) {
                        null => null,
                        final v => () => state.params.setInteger(_a(i), v == 1 ? 0 : 1),
                      },
                      child: Text('${n + 1}', style: const TextStyle(fontSize: 42)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: Row(children: [
            for (final i in _all)
              if (!big.contains(i)) Expanded(child: _control(i)),
          ]),
        ),
      ],
    );
  }

  Widget _shaped(int i, [double ratio = 0.84]) =>
      Center(child: AspectRatio(aspectRatio: ratio, child: _control(i)));

  /// Compresor óptico: dos perillas grandes con la aguja en el medio.
  Widget _opto() {
    final [on, gain, reduction, mode, out] = _all;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: 4, child: _shaped(gain)),
        Expanded(
          flex: 4,
          child: Column(children: [
            Expanded(
                flex: 5, child: Padding(padding: const EdgeInsets.all(6), child: _needle())),
            Expanded(
              flex: 4,
              child: Row(children: [
                Expanded(child: _control(on)),
                Expanded(child: _control(mode)),
              ]),
            ),
          ]),
        ),
        Expanded(flex: 4, child: _shaped(reduction)),
        Expanded(flex: 2, child: _shaped(out, 0.72)),
      ],
    );
  }

  /// Compresor FET: entrada y salida grandes, tiempos chicos, relaciones en botones y aguja.
  Widget _fet() {
    final [on, input, output, attack, release, ratio] = _all;
    final c = fx.params[ratio] as Choice;
    final now = state.params.integer(_a(ratio));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: 5, child: _shaped(input)),
        Expanded(flex: 5, child: _shaped(output)),
        Expanded(
          flex: 3,
          child: Column(children: [
            for (final i in [attack, release]) Expanded(child: _shaped(i, 0.76)),
          ]),
        ),
        SizedBox(
          width: 62,
          child: Column(children: [
            Text(c.label, style: Skin.label.copyWith(fontSize: 12, color: look.ink)),
            for (final (n, o) in c.options.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: ConsoleKey(
                    lit: now == n,
                    color: look.accent,
                    onTap: now == null ? null : () => state.params.setInteger(_a(ratio), n),
                    child: Text(o),
                  ),
                ),
              ),
          ]),
        ),
        Expanded(
          flex: 5,
          child: Column(children: [
            Expanded(
                flex: 3, child: Padding(padding: const EdgeInsets.all(6), child: _needle())),
            Expanded(flex: 2, child: _control(on)),
          ]),
        ),
      ],
    );
  }
}

/// Palanca vertical. Se arrastra relativa, como todo: tocarla no la mueve.
class FxLever extends StatefulWidget {
  const FxLever(
      {super.key,
      required this.state,
      required this.param,
      required this.address,
      required this.look});
  final AppState state;
  final Param param;
  final String address;
  final FxLook look;

  @override
  State<FxLever> createState() => _FxLeverState();
}

class _FxLeverState extends State<FxLever> {
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.param;
    final s = widget.state;
    final v = s.params.number(widget.address);
    void set(double x) => s.params.setNumber(widget.address, x);
    return Column(
      children: [
        FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(p.label,
                style: Skin.label.copyWith(fontSize: 12, color: widget.look.ink))),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: v == null || p.reset == null ? null : () => set(p.toOsc(p.reset!)),
              onVerticalDragStart: v == null ? null : (_) => _drag = v,
              onVerticalDragUpdate: v == null
                  ? null
                  : (d) {
                      final travel = math.max(box.maxHeight - 40, 60);
                      _drag = (_drag - d.primaryDelta! / travel * s.slow)
                          .clamp(0.0, 1.0)
                          .toDouble();
                      set(_drag);
                    },
              child: Baked(
                  child: CustomPaint(
                      size: Size.infinite,
                      painter: _LeverPainter(v, widget.look.accent, widget.look.ink))),
            ),
          ),
        ),
        Container(
          height: 23,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Skin.black, borderRadius: BorderRadius.circular(3)),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(v == null ? '…' : p.format(v),
                  style: Skin.digits.copyWith(fontSize: 14, color: widget.look.led))),
        ),
      ],
    );
  }
}

class _LeverPainter extends CustomPainter {
  const _LeverPainter(this.value, this.color, this.ink);
  final double? value;
  final Color color;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    double y(double v) => 20 + (1 - v) * (size.height - 40);
    for (var i = 0; i <= 10; i++) {
      final big = i % 5 == 0;
      for (final s in const [-1, 1]) {
        canvas.drawLine(
            Offset(cx + s * 13, y(i / 10)),
            Offset(cx + s * (big ? 23 : 18), y(i / 10)),
            Paint()
              ..color = ink.withValues(alpha: big ? 0.9 : 0.5)
              ..strokeWidth = big ? 1.8 : 1);
      }
    }
    canvas.drawRRect(
        RRect.fromLTRBR(cx - 6, 8, cx + 6, size.height - 8, const Radius.circular(6)),
        Paint()..color = const Color(0xFF07080A));
    final v = value;
    if (v == null) return;
    final c = Offset(cx, y(v));
    // El brazo de metal y la bocha de color.
    canvas.drawLine(
        Offset(cx, size.height / 2),
        c,
        Paint()
          ..color = const Color(0xFFB9BDC6)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(
        c + const Offset(0, 4),
        17,
        Paint()
          ..color = Colors.black54
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    canvas.drawCircle(
        c,
        17,
        Paint()
          ..shader = RadialGradient(center: const Alignment(-0.4, -0.5), colors: [
            Color.lerp(color, Colors.white, 0.6)!, color, Color.lerp(color, Colors.black, 0.5)!, //
          ]).createShader(Rect.fromCircle(center: c, radius: 17)));
  }

  @override
  bool shouldRepaint(_LeverPainter old) =>
      old.value != value || old.color != color || old.ink != ink;
}
