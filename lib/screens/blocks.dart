import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../x18/channel_params.dart';
import '../x18/strip_ids.dart';
import '../skin/eq_graph.dart';
import '../skin/mini_graphs.dart' show eqCurveBands, DynGraph, gatePoints, compPoints;
import '../skin/rta_view.dart';
import '../skin/skin.dart';
import 'detail_screen.dart';

/// Bloques grandes de la pantalla principal que muestran el último canal tocado
/// (EQ GRANDE y ESPECTRO). Mientras se ven, la consola mide el espectro de ese canal.
class TouchedBlock extends StatefulWidget {
  const TouchedBlock({super.key, required this.state, required this.eq});
  final AppState state;

  /// true = EQ GRANDE (con el espectro detrás); false = solo ESPECTRO.
  final bool eq;

  @override
  State<TouchedBlock> createState() => _TouchedBlockState();
}

class _TouchedBlockState extends State<TouchedBlock> {
  AppState get s => widget.state;
  int _band = 0;
  String? _loaded;

  /// Cuántos bloques de estos hay en pantalla: el último en irse devuelve el espectro.
  static int _alive = 0;

  @override
  void initState() {
    super.initState();
    _alive++;
    s.touched.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    s.touched.removeListener(_follow);
    if (--_alive == 0) s.pinRta(null);
    super.dispose();
  }

  void _follow() {
    final id = s.touched.value;
    if (id == _loaded) return;
    _loaded = id;
    _band = 0;
    if (hasDetail(id)) s.requestDetail(id);
    s.pinRta(hasDetail(id) || id == 'lr' ? id : null);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final id = s.touched.value;
    final name = s.stripName(id);
    final has = widget.eq ? eqBands(id) > 0 : hasDetail(id) || id == 'lr';
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!has)
            ColoredBox(
              color: Skin.black,
              child: Center(
                child: Text(
                  widget.eq ? t('$name no tiene EQ.\nTocá un canal.', '$name has no EQ.\nTap a channel.') : t('Tocá un canal para ver su espectro.', 'Tap a channel to see its RTA.'),
                  textAlign: TextAlign.center,
                  style: Skin.label.copyWith(color: Skin.dim),
                ),
              ),
            )
          else
            RtaBackdrop(state: s, grid: !widget.eq, child: widget.eq ? _eq(id) : null),
          Positioned(
            left: 44,
            top: 4,
            child: IgnorePointer(
              child: Text(
                t('${widget.eq ? 'EQ' : 'ESPECTRO'} · ${name.toUpperCase()}', '${widget.eq ? 'EQ' : 'RTA'} · ${name.toUpperCase()}'),
                style: Skin.label.copyWith(fontSize: 13, color: Skin.ink),
              ),
            ),
          ),
          if (has && !s.restricted)
            Positioned(
              right: 4,
              top: 4,
              width: 64,
              height: 30,
              child: ConsoleKey(
                lit: false,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DetailScreen(state: s, id: id, tab: DetailTab.eq),
                  ),
                ),
                child: Text(t('ABRIR', 'OPEN')),
              ),
            ),
        ],
      ),
    );
  }

  Widget _eq(String id) => ListenableBuilder(
    listenable: s,
    builder: (context, _) {
      final base = stripBase(id);
      int? type(int b) => s.params.integer('$base/${eqType(b + 1).path}');
      final off = {
        for (var b = 0; b < eqBands(id); b++)
          if (s.bandOff(id, b + 1)) b,
      };
      final cut = isMic(id) ? s.params.number('$base/${kLowCut.path}') : null;
      return EqGraph(
        bands: eqCurveBands(s.params, id),
        active: s.eqInUse(id) == 0,
        off: off,
        selected: _band.clamp(0, eqBands(id) - 1),
        speed: s.slow,
        onSelect: (b) => setState(() => _band = b),
        cut: cut == null ? null : kLowCut.toReal(cut),
        cutOn: s.params.integer('$base/preamp/hpon') == 1,
        onCut: (f) => s.params.setNumber('$base/${kLowCut.path}', kLowCut.toOsc(f)),
        onQ: (b, q) {
          final t = type(b);
          if (t == 0 || t == 5) return; // los cortes no tienen Q
          s.params.setNumber('$base/${eqQ(b + 1).path}', eqQ(b + 1).toOsc(q));
        },
        onMove: (b, f, g) {
          final t = type(b);
          s.params.setNumber('$base/${eqFreq(b + 1).path}', eqFreq(b + 1).toOsc(f));
          if (t != 0 && t != 5 && !off.contains(b)) {
            s.params.setNumber('$base/${eqGain(b + 1).path}', eqGain(b + 1).toOsc(g));
          }
        },
      );
    },
  );
}

/// PUERTA Y COMP en grande, del último canal tocado. Tocar uno abre su pestaña.
class DynBlock extends StatelessWidget {
  const DynBlock({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: state.touched,
    builder: (context, id, _) => ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        bool on(String path) => !isGroup(id) && state.params.integer('${stripBase(id)}/$path') == 1;
        Widget half(bool gate) {
          final exists = gate ? hasGate(id) : hasDyn(id);
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: !exists || state.restricted
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            DetailScreen(state: state, id: id, tab: gate ? DetailTab.gate : DetailTab.dyn),
                      ),
                    ),
              child: Container(
                margin: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Skin.black,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: const Color(0xFF3A3841)),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (exists)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 24, 6, 6),
                        child: DynGraph(
                          state: state,
                          id: id,
                          gate: gate,
                          points: gate ? gatePoints(state.params, id) : compPoints(state.params, id),
                          active: on(gate ? 'gate/on' : 'dyn/on'),
                        ),
                      )
                    else
                      Center(
                        child: Text(
                          t('Sin ${gate ? 'puerta' : 'compresor'}', 'No ${gate ? 'gate' : 'compressor'}'),
                          style: Skin.label.copyWith(color: Skin.dim),
                        ),
                      ),
                    Positioned(
                      left: 6,
                      top: 4,
                      child: Text(
                        t('${gate ? 'PUERTA' : 'COMP'} · ${state.stripName(id).toUpperCase()}', '${gate ? 'GATE' : 'COMP'} · ${state.stripName(id).toUpperCase()}'),
                        style: Skin.label.copyWith(fontSize: 13, color: Skin.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [half(true), half(false)]);
      },
    ),
  );
}
