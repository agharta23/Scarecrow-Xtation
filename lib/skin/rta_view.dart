import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/spectrum.dart';
import '../x18/strip_ids.dart';
import 'freq_grid.dart';
import 'skin.dart';

/// Espectro en vivo con [child] dibujado encima (la curva del EQ, los faders del
/// gráfico...). [pad] es el margen a cada lado donde caen 20 Hz y 20 kHz.
class RtaBackdrop extends StatelessWidget {
  const RtaBackdrop(
      {super.key, required this.state, this.pad = 0, this.grid = false, this.child});
  final AppState state;
  final double pad;

  /// Dibujar también la grilla de frecuencias (si el hijo no tiene la suya).
  final bool grid;
  final Widget? child;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Skin.black),
            if (state.rta.on)
              RepaintBoundary(
                child: CustomPaint(
                  painter: _RtaPainter(state.spectrum, pad, state.rta.boost, state.rta.peaks),
                ),
              ),
            if (grid) CustomPaint(painter: _GridPainter(pad)),
            ?child,
          ],
        ),
      );
}

/// Color de la foto del otro canal.
const Color kFrozenColor = Color(0xFF5CE1FF);

class _RtaPainter extends CustomPainter {
  _RtaPainter(this.spectrum, this.pad, this.boost, this.peaks) : super(repaint: spectrum);
  final Spectrum spectrum;
  final double pad;
  final double boost;
  final bool peaks;

  static const _low = Color(0xFF7A3CFF);

  @override
  void paint(Canvas canvas, Size size) {
    final level = spectrum.level;
    final width = size.width - pad * 2;
    final step = width / (Spectrum.bins - 1);
    double x(int i) => pad + Spectrum.position(i) * width;
    double y(double db) =>
        size.height * ((db + boost) / Spectrum.floorDb).clamp(0.0, 1.0).toDouble();

    if (level.length < Spectrum.bins) {
      _line(canvas, spectrum.frozen, x, y, 2.5, kFrozenColor);
      return;
    }
    final bars = Path();
    for (var i = 0; i < Spectrum.bins; i++) {
      final top = y(level[i]);
      if (top >= size.height) continue;
      bars.addRect(
          Rect.fromLTRB(x(i) - step * 0.42, top, x(i) + step * 0.42, size.height));
    }
    canvas.drawPath(
        bars,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Skin.neon.withValues(alpha: 0.95),
              Skin.neon.withValues(alpha: 0.6),
              _low.withValues(alpha: 0.35),
            ],
          ).createShader(Offset.zero & size));
    _line(canvas, spectrum.frozen, x, y, 2.5, kFrozenColor);
    if (peaks) {
      _line(canvas, spectrum.peak, x, y, 1.3, const Color(0xFFFFC4F2).withValues(alpha: 0.75));
    }
  }

  static void _line(Canvas canvas, List<double> db, double Function(int) x,
      double Function(double) y, double width, Color color) {
    if (db.length < Spectrum.bins) return;
    final line = Path();
    for (var i = 0; i < Spectrum.bins; i++) {
      final p = Offset(x(i), y(db[i]));
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color);
  }

  @override
  bool shouldRepaint(_RtaPainter old) =>
      old.spectrum != spectrum || old.pad != pad || old.boost != boost || old.peaks != peaks;
}

class _GridPainter extends CustomPainter {
  const _GridPainter(this.pad);
  final double pad;

  @override
  void paint(Canvas canvas, Size size) {
    paintFreqGrid(canvas, size, pad: pad, bottom: 15);
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.pad != pad;
}

/// Cambia entre el espectro de la entrada y el de la salida del canal.
class RtaPointKey extends StatelessWidget {
  const RtaPointKey({super.key, required this.state, required this.id});
  final AppState state;
  final String id;

  
  Widget build(BuildContext context) {
    final post = state.rta.post;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: SizedBox(
        width: 84,
        height: 32,
        child: ConsoleKey(
          lit: post,
          color: Skin.green,
          onTap: () => state.updateRta(id, () => state.rta.post = !post),
          child: Text(post ? t('SALIDA', 'OUTPUT') : t('ENTRADA', 'INPUT'), style: const TextStyle(fontSize: 13)),
        ),
      ),
    );
  }
}

/// Cartelito del RTA: qué canal dice la consola que está midiendo. Se toca para
/// ver las opciones.
class RtaBadge extends StatelessWidget {
  const RtaBadge({super.key, required this.state, required this.id});
  final AppState state;
  final String id;

  @override
  Widget build(BuildContext context) {
    final on = state.rta.on;
    final other = state.rtaOther;
    final name = other == null ? state.rtaSourceName : state.stripName(other);
    // Ámbar = ojo, lo que se ve es de otro canal.
    final color = !on ? Skin.dim : (other == null ? Skin.neon : Skin.amber);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showRtaOptions(context, state, id),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Skin.black.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: color),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                !on
                    ? t('RTA APAGADO', 'RTA OFF')
                    : name == null
                        ? 'RTA'
                        : t('RTA ${other == null ? '·' : 'DE'} $name', 'RTA ${other == null ? '·' : 'OF'} $name'),
                style: Skin.label.copyWith(fontSize: 12, height: 1.1, color: color),
              ),
              if (on && state.spectrum.frozen.isNotEmpty)
                Text(t('FOTO · ${state.spectrum.frozenName}', 'HOLD · ${state.spectrum.frozenName}'),
                    style: Skin.label.copyWith(fontSize: 11, height: 1.3, color: kFrozenColor)),
            ],
          ),
        ),
      ),
    );
  }
}

void showRtaOptions(BuildContext context, AppState state, String id) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final r = state.rta;
        final measured = state.rtaOther ?? id;
        final source = state.rtaSourceOf(measured);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('Ver el espectro (RTA)', 'Show RTA')),
                  value: r.on,
                  onChanged: (v) => state.updateRta(id, () => r.on = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('Línea de picos', 'Peak hold')),
                  value: r.peaks,
                  onChanged: (v) => state.updateRta(id, () => r.peaks = v),
                ),
                if (r.on) ...[
                  Text(t('¿De qué canal ver el espectro?', 'RTA source')),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final o in [id, ...present(kConsoleStrips).where((o) => o != id && !isDca(o))])
                        ChoiceChip(
                          label: Text(o == id ? t('Este (${state.stripName(o)})', 'This one (${state.stripName(o)})') : state.stripName(o)),
                          selected: o == measured,
                          onSelected: (_) => state.listenRta(o),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(t('La consola mide un canal por vez. Del que dejás queda una foto '
                      'celeste para comparar. El EQ que movés es siempre el de este canal.', 'The mixer analyzes one channel at a time. The one you leave stays as a '
                      'light-blue snapshot to compare. The EQ you adjust is always this channel\'s.')),
                  const SizedBox(height: 12),
                ],
                Text(t('Realce del dibujo: +${r.boost.round()} dB', 'RTA gain: +${r.boost.round()} dB')),
                Slider(
                  max: 50,
                  divisions: 10,
                  value: r.boost,
                  onChanged: (v) => state.updateRta(id, () => r.boost = v),
                ),
                const Divider(),
                Text(t('La consola está midiendo: ${state.rtaSourceName ?? 'no lo informó'}', 'The mixer is analyzing: ${state.rtaSourceName ?? 'not reported'}')),
                const SizedBox(height: 4),
                Text(t('Si no es ${state.stripName(measured)}, cambiá el número hasta que coincida. '
                    'Queda guardado.', 'If it isn\'t ${state.stripName(measured)}, change the number until it matches. '
                    'It will be remembered.')),
                Row(
                  children: [
                    IconButton(
                      tooltip: t('Fuente anterior', 'Previous source'),
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: source <= 0
                          ? null
                          : () => state.updateRta(id, () => r.sources[measured] = source - 1),
                    ),
                    Text(t('Fuente $source', 'Source $source')),
                    IconButton(
                      tooltip: t('Fuente siguiente', 'Next source'),
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: source >= 45
                          ? null
                          : () => state.updateRta(id, () => r.sources[measured] = source + 1),
                    ),
                    if (r.sources.containsKey(measured))
                      TextButton(
                        onPressed: () => state.updateRta(id, () => r.sources.remove(measured)),
                        child: const Text('Original'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
