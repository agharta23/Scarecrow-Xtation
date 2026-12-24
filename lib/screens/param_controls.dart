import '../logic/lang.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/app_state.dart';
import '../skin/console_knob.dart';
import '../skin/fx_looks.dart';
import '../skin/skin.dart';
import '../x18/channel_params.dart';

/// Controles que comparten el detalle del canal y los efectos.

/// Perilla de un parámetro continuo. Doble toque = valor natural; tocar el número = escribirlo.
class ParamKnob extends StatelessWidget {
  const ParamKnob({super.key, required this.state, required this.param, required this.address, this.color});
  final AppState state;
  final Param param;
  final String address;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = param;
    final v = state.params.number(address);
    return ConsoleKnob(
      label: p.label,
      // En pantalla siempre crece hacia la derecha, aunque la consola lo invierta.
      value: v == null ? null : (p.inverted ? 1 - v : v),
      text: v == null ? '' : p.format(v),
      color: color,
      // Las de frecuencia van de 20 a 20k: con el recorrido de las demás saltaban de a 10 valores
      // (el autor, 2026-12-19). Necesitan unas tres veces más dedo.
      speed: state.slow * (p.log && p.max / p.min >= 100 ? 0.35 : 1),
      bipolar: p.min < 0 && p.max == -p.min,
      onChanged: (x) => state.params.setNumber(address, p.inverted ? 1 - x : x),
      onReset: p.reset == null ? null : () => state.params.setNumber(address, p.toOsc(p.reset!)),
      onTapValue: () => _type(context),
    );
  }

  Future<void> _type(BuildContext context) async {
    final p = param;
    final now = state.params.number(address);
    if (now == null) return;
    final text = await askText(
      context,
      p.label,
      '${_short(p.min)} a ${_short(p.max)} ${p.unit}',
      initial: p.toReal(now).toStringAsFixed(p.unit == 'Hz' && p.max > 20 ? 0 : p.digits),
      number: true,
    );
    final v = text == null ? null : double.tryParse(text.replaceAll(',', '.'));
    // Mientras se escribía pudo cambiar el efecto: solo si sigue siendo un valor conocido.
    if (v != null && state.params.number(address) != null) {
      state.params.setNumber(address, p.toOsc(v));
    }
  }

  static String _short(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// Perilla de opciones.
class ChoiceKnob extends StatelessWidget {
  const ChoiceKnob({super.key, required this.state, required this.choice, required this.address});
  final AppState state;
  final Choice choice;
  final String address;

  @override
  Widget build(BuildContext context) {
    final v = state.params.integer(address);
    final last = choice.options.length - 1;
    return ConsoleKnob(
      label: choice.label,
      value: v == null ? null : (v / last).clamp(0.0, 1.0).toDouble(),
      text: v == null ? '' : choice.options[v.clamp(0, last)],
      step: 1 / last,
      onChanged: (x) {
        final n = (x * last).round();
        if (n != state.params.integer(address)) state.params.setInteger(address, n);
      },
    );
  }
}

/// Opción de dos o tres valores: una tecla que pasa al siguiente.
class ChoiceKey extends StatelessWidget {
  const ChoiceKey({super.key, required this.state, required this.choice, required this.address});
  final AppState state;
  final Choice choice;
  final String address;

  @override
  Widget build(BuildContext context) {
    final v = state.params.integer(address);
    final onOff = choice.options.first == 'OFF';
    final look = FxTheme.of(context);
    if (look != null && look.toggles && choice.options.length == 2) {
      return ToggleSwitch(
        label: choice.label,
        options: choice.options,
        value: v,
        ink: look.ink,
        lamp: onOff,
        onChanged: v == null ? null : (n) => state.params.setInteger(address, n),
      );
    }
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            choice.label,
            maxLines: 1,
            style: Skin.label.copyWith(fontSize: 12, height: 1.2, color: FxTheme.of(context)?.ink ?? Skin.style.panelInk),
          ),
        ),
        Expanded(
          child: Center(
            child: SizedBox(
              height: 46,
              child: ConsoleKey(
                lit: onOff && v == 1,
                color: Skin.green,
                onTap: v == null
                    ? null
                    : () => state.params.setInteger(address, (v + 1) % choice.options.length),
                child: Text(
                  v == null ? '…' : choice.options[v.clamp(0, choice.options.length - 1)],
                  style: const TextStyle(fontSize: 15),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Perillas en filas parejas, tan grandes como permita el ancho.
class KnobGrid extends StatelessWidget {
  const KnobGrid({super.key, required this.children, this.minWidth = 88, this.maxWidth = 150, this.height});

  /// Alto disponible: si sobra, se reparte entre las filas.
  final double? height;
  final List<Widget> children;
  final double minWidth;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (children.isEmpty) return const SizedBox.shrink();
      final fit = math.max(1, (box.maxWidth / minWidth).floor());
      final rows = (children.length / fit).ceil();
      final cell = box.maxWidth / (children.length / rows).ceil();
      final w = math.min(cell - 4, maxWidth);
      final free = ((height ?? 0) - rows * ConsoleKnob.heightFor(w)) / rows;
      return Wrap(
        runSpacing: free.clamp(10.0, 70.0),
        children: [
          for (final k in children)
            SizedBox(
              width: cell,
              height: ConsoleKnob.heightFor(w),
              child: Center(
                child: SizedBox(width: w, child: k),
              ),
            ),
        ],
      );
    },
  );
}

Future<String?> askText(
  BuildContext context,
  String title,
  String hint, {
  String initial = '',
  bool number = false,
}) {
  var value = initial;
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.text,
        decoration: InputDecoration(helperText: hint),
        onChanged: (v) => value = v,
        onFieldSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('Cancelar', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.of(context).pop(value), child: Text(t('Listo', 'Done'))),
      ],
    ),
  );
}

Future<bool> askYes(BuildContext context, String title, String body, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(t('Cancelar', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Lista de controles con una barra a la derecha para deslizarla. Arrastrando sobre las
/// perillas se mueven las perillas: la barra es para bajar sin tocar ninguna
/// (pedido de el autor, 2026-12-19). Si todo entra, no hay barra.
class GripScroll extends StatefulWidget {
  const GripScroll({super.key, required this.children});
  final List<Widget> children;

  @override
  State<GripScroll> createState() => _GripScrollState();
}

class _GripScrollState extends State<GripScroll> {
  final _c = ScrollController();
  double _max = 0;

  /// Una vez que la barra aparece, se queda hasta que cambie el tamaño del lugar. Si no, temblaba (el autor,
  /// 2026-12-22): la barra angosta las perillas, ya entran, la barra se va, se agrandan, y otra vez.
  bool _bar = false;
  BoxConstraints? _room;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool _metrics(ScrollMetricsNotification n) {
    final max = n.metrics.maxScrollExtent;
    if ((max > 0) != (_max > 0) || (max - _max).abs() > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {
          _max = max;
          _bar = _bar || max > 0;
        });
      });
    }
    return false;
  }

  void _to(double y, double track, double thumb) {
    if (!_c.hasClients) return;
    final p = _c.position;
    final f = ((y - thumb / 2) / (track - thumb)).clamp(0.0, 1.0);
    _c.jumpTo(f * p.maxScrollExtent);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      if (room != _room) {
        _room = room;
        _bar = _max > 0;
      }
      return _body();
    },
  );

  Widget _body() => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: _metrics,
          child: ListView(controller: _c, padding: EdgeInsets.zero, children: widget.children),
        ),
      ),
      if (_bar) ...[
        const SizedBox(width: 6),
        SizedBox(
          width: 30,
          child: LayoutBuilder(
            builder: (context, box) {
              final track = box.maxHeight;
              double thumb() {
                final view = _c.hasClients ? _c.position.viewportDimension : track;
                return (track * view / (view + _max)).clamp(56.0, track);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _to(d.localPosition.dy, track, thumb()),
                onVerticalDragStart: (d) => _to(d.localPosition.dy, track, thumb()),
                onVerticalDragUpdate: (d) => _to(d.localPosition.dy, track, thumb()),
                child: ListenableBuilder(
                  listenable: _c,
                  builder: (context, _) {
                    final t = thumb();
                    final f = _c.hasClients && _max > 0 ? (_c.offset / _max).clamp(0.0, 1.0) : 0.0;
                    return CustomPaint(painter: _GripPainter(f * (track - t), t));
                  },
                ),
              );
            },
          ),
        ),
      ],
    ],
  );
}

class _GripPainter extends CustomPainter {
  const _GripPainter(this.top, this.thumb);
  final double top;
  final double thumb;

  @override
  void paint(Canvas canvas, Size size) {
    final r = const Radius.circular(8);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = Skin.black);
    final rect = Rect.fromLTWH(3, top + 3, size.width - 6, thumb - 6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, r),
      Paint()
        ..shader = const LinearGradient(colors: [Color(0xFF6A6672), Color(0xFF3C3942)]).createShader(rect),
    );
    final line = Paint()
      ..color = Skin.amber
      ..strokeWidth = 2;
    for (var i = -1; i <= 1; i++) {
      final y = rect.center.dy + i * 7;
      canvas.drawLine(Offset(rect.left + 7, y), Offset(rect.right - 7, y), line);
    }
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.top != top || old.thumb != thumb;
}

/// Tecla FINO: un toque FINO, otro MÁS FINO, otro vuelve a normal.
class FineKey extends StatelessWidget {
  const FineKey({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ConsoleKey(
    lit: state.fine,
    color: state.fineLevel == 2 ? Skin.amber : Skin.green,
    onTap: state.toggleFine,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        state.fineLevel == 2 ? t('MÁS\nFINO', 'EXTRA\nFINE') : t('FINO', 'FINE'),
        textAlign: TextAlign.center,
        style: const TextStyle(height: 1.05),
      ),
    ),
  );
}

/// Llave de palanca de aparato viejo: arriba la segunda opción (ON), abajo la primera, con las dos
/// impresas en la chapa. Si es un ON/OFF lleva lamparita piloto. Se cambia tocándola o arrastrando.
class ToggleSwitch extends StatelessWidget {
  const ToggleSwitch({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.ink,
    required this.lamp,
    required this.onChanged,
  });
  final String label;
  final List<String> options;
  final int? value;
  final Color ink;
  final bool lamp;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final style = Skin.label.copyWith(fontSize: 12, height: 1.1, color: ink);
    void set(int n) {
      if (v != null && n != v) {
        HapticFeedback.selectionClick();
        onChanged?.call(n);
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: v == null ? null : () => set(1 - v),
      onVerticalDragEnd: (d) => set((d.primaryVelocity ?? 0) < 0 ? 1 : 0),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, style: style),
          ),
          Text(options[1], maxLines: 1, style: style.copyWith(fontSize: 11)),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 40, child: CustomPaint(painter: _TogglePainter(v))),
                if (lamp) ...[
                  const SizedBox(width: 8),
                  Center(
                    child: SizedBox(width: 18, height: 18, child: CustomPaint(painter: _LampPainter(v == 1))),
                  ),
                ],
              ],
            ),
          ),
          Text(options[0], maxLines: 1, style: style.copyWith(fontSize: 11)),
        ],
      ),
    );
  }
}

class _TogglePainter extends CustomPainter {
  const _TogglePainter(this.value);
  final int? value;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * 0.36;
    // Arandela y tuerca de cromo.
    canvas.drawCircle(c + const Offset(0, 2), r + 2, Paint()..color = const Color(0x88000000));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF4F5F8), Color(0xFF8C8F97), Color(0xFF4A4C52)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(c, r * 0.55, Paint()..color = const Color(0xFF2A2B2F));
    final v = value;
    if (v == null) return;
    // Palanca: sale del centro hacia arriba (1) o hacia abajo (0), con la punta redonda.
    final dir = v == 1 ? -1.0 : 1.0;
    final tip = c + Offset(0, dir * math.min(size.height * 0.42, r * 2.4));
    canvas.drawLine(
      c + const Offset(2, 3),
      tip + const Offset(2, 3),
      Paint()
        ..color = const Color(0x66000000)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      c,
      tip,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF6E7178), Color(0xFFF2F3F6), Color(0xFF6E7178)],
        ).createShader(Rect.fromCenter(center: c, width: 7, height: 1))
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(tip, 5.5, Paint()..color = const Color(0xFFDADCE1));
    canvas.drawCircle(tip - const Offset(1.5, 1.5), 2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_TogglePainter old) => old.value != value;
}

/// Lamparita piloto roja (joya) que se prende con el ON.
class _LampPainter extends CustomPainter {
  const _LampPainter(this.on);
  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF8C8F97));
    if (on) {
      canvas.drawCircle(
        c,
        r * 1.4,
        Paint()
          ..color = const Color(0x88FF3B2F)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    canvas.drawCircle(c, r * 0.75, Paint()..color = on ? const Color(0xFFFF4A3A) : const Color(0xFF4A1612));
    canvas.drawCircle(
      c - Offset(r * 0.25, r * 0.25),
      r * 0.22,
      Paint()..color = Colors.white.withValues(alpha: on ? 0.8 : 0.25),
    );
  }

  @override
  bool shouldRepaint(_LampPainter old) => old.on != on;
}
