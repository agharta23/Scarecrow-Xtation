import '../logic/lang.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/app_state.dart';
import '../logic/screen_layout.dart';
import '../logic/shortcuts.dart';
import '../skin/skin.dart';

/// Cómo se toca un bloque en el editor (pedido de el autor, como en Mixing Station:
/// con el dedo en la tablet se mezclan mover y agrandar, mejor poder separarlos).
enum EditMode {
  both('MOVER Y TAMAÑO'),
  move('SOLO MOVER'),
  size('SOLO TAMAÑO');

  const EditMode(this._label);
  final String _label;
  String get label => term(_label);
}

IconData blockIcon(BlockKind k) => switch (k) {
  BlockKind.mixer => Icons.tune,
  BlockKind.keys => Icons.apps,
  BlockKind.eq => Icons.graphic_eq,
  BlockKind.rta => Icons.bar_chart,
  BlockKind.shortcuts => Icons.smart_button,
  BlockKind.dyn => Icons.compress,
  BlockKind.tap => Icons.touch_app,
  BlockKind.mixes => Icons.speaker_group,
  BlockKind.layers => Icons.layers,
  BlockKind.controls => Icons.toggle_on,
  BlockKind.menu => Icons.more_vert,
};

Color blockColor(BlockKind k) => switch (k) {
  BlockKind.mixer => Skin.green,
  BlockKind.keys => const Color(0xFF6E9DFF),
  BlockKind.eq => Skin.amber,
  BlockKind.rta => const Color(0xFF35DCF2),
  BlockKind.shortcuts => Skin.neon,
  BlockKind.dyn => Skin.red,
  BlockKind.tap => const Color(0xFFFF7AE0),
  BlockKind.mixes => Skin.x18Color(6),
  BlockKind.layers => Skin.green,
  BlockKind.controls => const Color(0xFFB0B0C0),
  BlockKind.menu => Skin.neon,
};

/// EDITAR PANTALLA: los bloques de la pantalla principal sobre una cuadrícula. Se tocan
/// para elegirlos y se arrastran para moverlos o agrandarlos.
class LayoutEditor extends StatefulWidget {
  const LayoutEditor({super.key, required this.state, required this.wide});
  final AppState state;

  /// Pantalla acostada (true) o parada.
  final bool wide;

  @override
  State<LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends State<LayoutEditor> {
  AppState get s => widget.state;
  late ScreenLayout _layout;
  final List<ScreenLayout> _undo = [];
  BlockKind? _picked;
  static EditMode _mode = EditMode.both;

  // Lo que hace el dedo que está arrastrando.
  Block? _start;
  ScreenLayout? _before;
  Offset _drag = Offset.zero;
  bool _moving = false;
  int _hx = 0, _hy = 0; // -1 borde izquierdo/arriba, 1 derecho/abajo, 0 no se toca

  // Igual que la pantalla de siempre: acostada, la fila de botones va solo si hay otros además del TAP.
  bool get _shortcuts =>
      !s.restricted && (!widget.wide || s.config.shortcuts.any((x) => x.kind != ShortcutKind.tap));

  ScreenLayout _standard() =>
      ScreenLayout.standard(wide: widget.wide, panelLeft: s.config.panelLeft, shortcuts: _shortcuts);

  @override
  void initState() {
    super.initState();
    _layout = (widget.wide ? s.config.wideLayout : s.config.narrowLayout) ?? _standard();
  }

  void _set(ScreenLayout l) {
    if (identical(l, _layout)) return;
    setState(() {
      _undo.add(_layout);
      _layout = l;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Skin.black,
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            _bar(),
            const SizedBox(height: 4),
            Expanded(child: _canvas()),
          ],
        ),
      ),
    ),
  );

  // ---------- teclas de arriba ----------

  Widget _key(String text, VoidCallback? onTap, {bool lit = false, Color? color, double flex = 1}) =>
      Expanded(
        flex: (flex * 10).round(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: ConsoleKey(
            lit: lit,
            color: color,
            dim: onTap == null,
            onTap: onTap,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(text, textAlign: TextAlign.center, style: const TextStyle(height: 1.05)),
            ),
          ),
        ),
      );

  Widget _bar() {
    final picked = _picked;
    final modes = [
      for (final m in EditMode.values)
        _key(m.label, () => setState(() => _mode = m), lit: _mode == m, color: Skin.amber, flex: 1.5),
    ];
    final actions = [
      _key(t('+ AGREGAR', '+ ADD'), _layout.blocks.length < BlockKind.values.length ? _add : null),
      _key(
        t('QUITAR', 'REMOVE'),
        picked != null && _layout.canRemove(_layout.of(picked)!)
            ? () {
                _set(_layout.without(picked));
                setState(() => _picked = null);
              }
            : null,
      ),
      _key(t('DESHACER', 'UNDO'), _undo.isEmpty ? null : () => setState(() => _layout = _undo.removeLast())),
      _key(t('DISEÑOS', 'LAYOUTS'), _designs),
    ];
    final end = [
      _key(t('CANCELAR', 'CANCEL'), () => Navigator.of(context).pop()),
      _key(t('GUARDAR', 'SAVE'), _save, lit: true, color: Skin.green),
    ];
    final title = Text(
      _picked == null
          ? (widget.wide ? t('PANTALLA ACOSTADA: tocá un bloque', 'LANDSCAPE: tap a block') : t('PANTALLA PARADA: tocá un bloque', 'PORTRAIT: tap a block'))
          : t('${_picked!.label}: arrastralo', '${_picked!.label}: drag it'),
      style: Skin.label.copyWith(fontSize: 13),
    );
    if (widget.wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 50,
            child: Row(
              children: [...modes, const SizedBox(width: 10), ...actions, const SizedBox(width: 10), ...end],
            ),
          ),
          const SizedBox(height: 2),
          title,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 46, child: Row(children: [...modes, ...end])),
        const SizedBox(height: 4),
        SizedBox(height: 46, child: Row(children: actions)),
        const SizedBox(height: 2),
        title,
      ],
    );
  }

  // ---------- el plano ----------

  Widget _canvas() => LayoutBuilder(
    builder: (context, box) {
      final cw = box.maxWidth / _layout.cols;
      final ch = box.maxHeight / _layout.rows;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _picked = null),
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _GridPainter(_layout))),
            for (final b in _layout.blocks)
              Positioned(
                left: b.x * cw,
                top: b.y * ch,
                width: b.w * cw,
                height: b.h * ch,
                child: _block(b, Size(cw, ch)),
              ),
          ],
        ),
      );
    },
  );

  Widget _block(Block b, Size cell) {
    final picked = b.kind == _picked;
    final color = blockColor(b.kind);
    final handles = picked && _mode != EditMode.move;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _picked = b.kind),
      onPanStart: (d) => _grab(b, d.localPosition, Size(b.w * cell.width, b.h * cell.height)),
      onPanUpdate: (d) => _dragTo(d.delta, cell),
      onPanEnd: (_) => _drop(),
      onPanCancel: _drop,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: color.withValues(alpha: picked ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: picked ? color : color.withValues(alpha: 0.5),
                  width: picked ? 3 : 1.5,
                ),
              ),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(blockIcon(b.kind), color: color, size: 34),
                        Text(b.kind.label, style: Skin.label.copyWith(fontSize: 18, color: color)),
                        Text('${b.w} x ${b.h}', style: Skin.label.copyWith(fontSize: 12, color: Skin.dim)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (handles)
              for (final (ax, ay) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)])
                Align(
                  alignment: Alignment(ax.toDouble(), ay.toDouble()),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: Skin.black, width: 3),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  /// Dónde agarró el dedo: el medio mueve, cerca de un borde o una esquina agranda.
  void _grab(Block b, Offset at, Size size) {
    HapticFeedback.selectionClick();
    _picked = b.kind;
    _start = b;
    _before = _layout;
    _drag = Offset.zero;
    int side(double v, double length, double reach) => v < reach ? -1 : (v > length - reach ? 1 : 0);
    switch (_mode) {
      case EditMode.move:
        _moving = true;
      case EditMode.both:
        // Solo las esquinas (donde están los círculos) agrandan.
        const reach = 40.0;
        _hx = side(at.dx, size.width, reach);
        _hy = side(at.dy, size.height, reach);
        _moving = _hx == 0 || _hy == 0;
      case EditMode.size:
        // Cualquier lugar agranda: el borde más cercano al dedo (el medio, la esquina de abajo a la derecha).
        _hx = side(at.dx, size.width, size.width / 3);
        _hy = side(at.dy, size.height, size.height / 3);
        if (_hx == 0 && _hy == 0) _hx = _hy = 1;
        _moving = false;
    }
    setState(() {});
  }

  void _dragTo(Offset delta, Size cell) {
    final b = _start;
    if (b == null) return;
    _drag += delta;
    final dx = (_drag.dx / cell.width).round();
    final dy = (_drag.dy / cell.height).round();
    Block next;
    if (_moving) {
      next = b.at(b.x + dx, b.y + dy);
    } else {
      var x = b.x, y = b.y, w = b.w, h = b.h;
      if (_hx == 1) w = b.w + dx;
      if (_hx == -1) {
        x = b.x + dx;
        w = b.w - dx;
      }
      if (_hy == 1) h = b.h + dy;
      if (_hy == -1) {
        y = b.y + dy;
        h = b.h - dy;
      }
      next = b.sized(x, y, w, h);
    }
    // Si choca con otro bloque o se sale, se queda en el último lugar posible.
    if (next != _layout.of(b.kind) && _layout.fits(next)) {
      HapticFeedback.selectionClick();
      setState(() => _layout = _layout.replace(next));
    }
  }

  void _drop() {
    final before = _before;
    if (before != null && !identical(before, _layout)) _undo.add(before);
    _start = null;
    _before = null;
    setState(() {});
  }

  // ---------- agregar, diseños, guardar ----------

  Future<void> _add() async {
    final free = [
      for (final k in BlockKind.values)
        if (_layout.of(k) == null) k,
    ];
    final k = await showModalBottomSheet<BlockKind>(
      context: context,
      backgroundColor: Skin.black,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(10),
          children: [
            Text(t('¿QUÉ AGREGO?', 'ADD A BLOCK'), style: Skin.label.copyWith(fontSize: 16)),
            const SizedBox(height: 8),
            for (final k in free)
              _choice(blockIcon(k), blockColor(k), k.label, k.help, () => Navigator.pop(context, k)),
          ],
        ),
      ),
    );
    if (k == null) return;
    final next = _layout.add(k);
    if (next.of(k) == null) {
      _tell(t('No hay lugar: achicá un bloque y probá de nuevo.', 'No room: make a block smaller and try again.'));
      return;
    }
    _set(next);
    setState(() => _picked = k);
  }

  Widget _choice(IconData icon, Color color, String title, String help, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: SizedBox(
      height: 64,
      child: ConsoleKey(
        lit: false,
        onTap: onTap,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Icon(icon, color: color, size: 34),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Skin.label.copyWith(fontSize: 17, color: color)),
                  Text(help, style: Skin.label.copyWith(fontSize: 13, color: Skin.dim)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _designs() async {
    final wide = widget.wide;
    final left = s.config.panelLeft;
    final options = [
      (t('COMO VENÍA', 'DEFAULT'), t('Faders y teclas, sin bloques nuevos.', 'Faders and buttons, no extra blocks.'), _standard()),
      (
        t('EQ GRANDE ARRIBA', 'BIG EQ ON TOP'),
        t('El EQ del canal que tocás, arriba de los faders.', 'EQ of the selected channel, above the faders.'),
        ScreenLayout.eqOnTop(wide: wide, panelLeft: left),
      ),
      (
        t('EQ Y ESPECTRO ARRIBA', 'EQ & RTA ON TOP'),
        t('EQ y espectro del canal que tocás, lado a lado.', 'EQ and RTA of the selected channel, side by side.'),
        ScreenLayout.eqAndRta(wide: wide, panelLeft: left),
      ),
    ];
    final l = await showModalBottomSheet<ScreenLayout>(
      context: context,
      backgroundColor: Skin.black,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(10),
          children: [
            Text(t('DISEÑOS LISTOS (después lo podés retocar)', 'READY-MADE LAYOUTS (you can edit them later)'), style: Skin.label.copyWith(fontSize: 16)),
            const SizedBox(height: 8),
            for (final (title, help, layout) in options)
              _choice(Icons.dashboard, Skin.accent, title, help, () => Navigator.pop(context, layout)),
          ],
        ),
      ),
    );
    if (l == null) return;
    _set(l);
    setState(() => _picked = null);
  }

  void _save() {
    final full = _layout.filled();
    final standard =
        full.blocks.length == _standard().blocks.length && full.blocks.every(_standard().blocks.contains);
    // Igual a como venía: no se guarda nada (así siguen valiendo las teclas a la izquierda, etc.).
    final keep = standard ? null : full;
    if (widget.wide) {
      s.config.wideLayout = keep;
    } else {
      s.config.narrowLayout = keep;
    }
    s.saveConfig();
    Navigator.of(
      context,
    ).pop(full.emptyCells == _layout.emptyCells ? null : t('Los huecos se rellenaron agrandando los bloques.', 'Gaps were filled by enlarging the blocks.'));
  }

  void _tell(String text) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
}

/// Cuadrícula de fondo; los huecos sin bloque, rayados.
class _GridPainter extends CustomPainter {
  _GridPainter(this.layout);
  final ScreenLayout layout;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / layout.cols;
    final ch = size.height / layout.rows;
    final line = Paint()
      ..color = const Color(0x22FFFFFF)
      ..strokeWidth = 1;
    for (var x = 0; x <= layout.cols; x++) {
      canvas.drawLine(Offset(x * cw, 0), Offset(x * cw, size.height), line);
    }
    for (var y = 0; y <= layout.rows; y++) {
      canvas.drawLine(Offset(0, y * ch), Offset(size.width, y * ch), line);
    }
    final hatch = Paint()
      ..color = const Color(0x55FF3347)
      ..strokeWidth = 2;
    for (var y = 0; y < layout.rows; y++) {
      for (var x = 0; x < layout.cols; x++) {
        if (layout.blocks.any((b) => b.covers(x, y))) continue;
        final r = Rect.fromLTWH(x * cw, y * ch, cw, ch);
        canvas.save();
        canvas.clipRect(r);
        for (var t = -ch; t < cw; t += 8) {
          canvas.drawLine(Offset(r.left + t, r.bottom), Offset(r.left + t + ch, r.top), hatch);
        }
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.layout != layout;
}
