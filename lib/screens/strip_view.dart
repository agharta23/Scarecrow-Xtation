import '../logic/lang.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/app_state.dart';
import '../logic/db_scale.dart';
import '../logic/ui_config.dart';
import '../skin/baked.dart';
import '../skin/console_fader.dart';
import '../skin/glow_digits.dart';
import '../skin/mini_graphs.dart';
import '../skin/skin.dart';
import '../x18/strip_ids.dart';
import 'detail_screen.dart' show DetailTab;
import 'pan_editor.dart';

/// Tira de consola completa. Qué elementos muestra y en qué orden sale de
/// [UiConfig.items]; si no entran, se sacan solos para que el fader no quede chico.
class StripView extends StatefulWidget {
  const StripView({
    super.key,
    required this.state,
    required this.id,
    this.layer,
    this.onOpen,
    this.onHold,
    this.foot = false,
    this.dragIndex,
    this.group,
    this.onMixer,
    this.onOpenAt,
    this.compact = false,
    this.bare = false,
  });
  final VoidCallback? onMixer;

  /// Tocar la puerta, el EQ, el compresor o la ganancia: abre el canal justo ahí.
  final ValueChanged<DetailTab>? onOpenAt;

  /// Con el botón de abajo. Sin [dragIndex] (el master, que está fijo) queda el lugar vacío.
  final bool foot;

  /// Su lugar en la lista, para moverla arrastrando del botón.
  final int? dragIndex;

  /// El subgrupo desplegado del que sale, o null.
  final String? group;

  /// Solo nombre, mute, solo y fader, como SOLO FADERS (en la PC, debajo de las solapas).
  final bool bare;

  final AppState state;
  final String id;

  /// Las tiras que se ven juntas: todas dejan el mismo lugar, para quedar alineadas.
  final List<String>? layer;

  /// Tocar el nombre.
  final VoidCallback? onOpen;

  /// Dejar apretado el nombre unos segundos.
  final VoidCallback? onHold;

  /// Solo mute, solo y paneo (para el detalle del canal).
  final bool compact;

  @override
  State<StripView> createState() => _StripViewState();
}

/// Guarda la tira armada y la reusa mientras nada de lo que muestra haya cambiado:
/// al mover un fader se rearma esa tira y no las 18.
class _StripViewState extends State<StripView> {
  _Strip? _built;
  int _revision = -1;
  double? _groupLevel; // el de un subgrupo no está en los parámetros de la consola

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final old = _built;
    final groupLevel = isGroup(widget.id) ? s.faderLevel(widget.id) : null;
    if (old != null &&
        _revision == s.revision &&
        _groupLevel == groupLevel &&
        identical(old.state, s) &&
        old.id == widget.id &&
        old.compact == widget.compact &&
        old.bare == widget.bare &&
        old.foot == widget.foot &&
        old.dragIndex == widget.dragIndex &&
        old.group == widget.group &&
        listEquals(old.layer, widget.layer) &&
        s.params.unchanged(old.log)) {
      return old;
    }
    _revision = s.revision;
    _groupLevel = groupLevel;
    return _built = _Strip(
      state: s,
      id: widget.id,
      layer: widget.layer,
      onOpen: widget.onOpen,
      onHold: widget.onHold,
      onPanHold: () => showPanEditor(context, s, widget.id),
      foot: widget.foot,
      dragIndex: widget.dragIndex,
      group: widget.group,
      onMixer: widget.onMixer,
      onOpenAt: widget.onOpenAt,
      compact: widget.compact,
      bare: widget.bare,
    );
  }
}

class _Strip extends StatelessWidget {
  _Strip({
    required this.state,
    required this.id,
    this.layer,
    this.onOpen,
    this.onHold,
    this.onPanHold,
    this.foot = false,
    this.dragIndex,
    this.group,
    this.onMixer,
    this.onOpenAt,
    required this.compact,
    required this.bare,
  });
  final bool bare;
  bool get _onlyFaders => bare || state.config.fadersOnly;
  final ValueChanged<DetailTab>? onOpenAt;
  final bool foot;
  final int? dragIndex;
  final String? group;

  /// Tocar el ojito de un subgrupo, si hay que hacer algo más que sacarlo.
  final VoidCallback? onMixer;
  final VoidCallback? onPanHold;
  final AppState state;
  final String id;
  final List<String>? layer;
  final VoidCallback? onOpen;
  final VoidCallback? onHold;
  final bool compact;

  /// Los valores de la consola que se usaron para armarla.
  final Map<String, Object?> log = {};

  /// el autor probó 2 segundos y le parecieron muchos.
  static const holdTime = Duration(milliseconds: 800);

  static const double _nameHeight = 40;
  static const double _valueHeight = 21;

  /// El valor del fader, cuando va adentro del botón de abajo.
  static const double _footValue = 17;
  static const double _gap = 4;

  /// Achica el texto si la tira es angosta, en vez de cortarlo.
  static Widget _fit(Widget text) => FittedBox(fit: BoxFit.scaleDown, child: text);

  /// Lo que se esconde con SOLO FADERS.
  static const processing = {
    StripItem.gain, StripItem.flags, StripItem.sends, StripItem.gate, StripItem.eq, StripItem.comp, //
  };

  static bool _applies(AppState s, String id, StripItem item) {
    if (id == kBlank) return false;
    if (s.restricted) {
      // Mezcla de monitoreo: solo lo que no cambia nada en las demás.
      if (item == StripItem.mute) return isGroup(id);
      if (item == StripItem.solo) return isGroup(id);
      if (item != StripItem.pan || !isInput(id)) return false;
    }
    if (item == StripItem.mute) return true;
    // En un subgrupo, el lugar del SOLO es para ponerlo o sacarlo del mixer.
    if (isGroup(id)) return item == StripItem.solo;
    return switch (item) {
      StripItem.gain => isMic(id),
      StripItem.flags => hasGate(id) || hasDyn(id) || eqBands(id) > 0,
      StripItem.sends => isInput(id),
      StripItem.gate => hasGate(id),
      StripItem.eq => eqBands(id) > 0,
      StripItem.comp => hasDyn(id),
      StripItem.solo => soloAddress(id) != null,
      StripItem.pan => s.stripPanAddress(id) != null,
      StripItem.mute => true,
    };
  }

  static const _graphs = {StripItem.gate, StripItem.eq, StripItem.comp};

  /// Cuánto se pueden achicar los dibujos antes de tener que sacar alguno.
  static const double _leastGraph = 24;

  /// Qué elementos entran, y el alto de cada uno.
  static List<(StripItem, double)> itemsThatFit(
    AppState s,
    List<String> layer,
    double height, {
    bool foot = false,
    bool bare = false,
  }) {
    final c = s.config;
    // Si entre los canales el único con paneo es el master, no se le hace lugar en todas
    // las tiras (sigue estando en su detalle).
    final channels = layer.any(isInput);
    bool used(StripItem i) =>
        layer.any((id) => _applies(s, id, i) && (i != StripItem.pan || isInput(id) || !channels));
    final items = [
      for (final i in c.items)
        if (!c.hiddenItems.contains(i) && !((bare || c.fadersOnly) && processing.contains(i)) && used(i)) i,
    ];
    final noPan =
        channels && !s.restricted && !c.hiddenItems.contains(StripItem.pan) && !items.contains(StripItem.pan);
    // Con SOLO FADERS a un toque, no hace falta esconder el EQ para agrandar el fader.
    // el autor prefiere el fader largo antes que los dibujos altos.
    final minFader = (height * 0.43).clamp(130.0, 260.0);
    double heightOf(StripItem i, double graph) =>
        _graphs.contains(i) ? math.min(c.heightOf(i), graph) : c.heightOf(i);
    double free(double graph) =>
        height -
        minFader -
        _nameHeight -
        (foot ? 0 : _valueHeight + _gap) -
        _gap * 3 -
        // Sin paneo en esta mezcla, su lugar es para el fader; lo de arriba queda igual que en LR.
        (noPan ? c.heightOf(StripItem.pan) + _gap : 0) -
        items.fold(0.0, (a, i) => a + heightOf(i, graph) + _gap);
    for (final i in StripItem.dropOrder) {
      if (free(_leastGraph) >= 0) break;
      items.remove(i);
    }
    var graph = 60.0;
    while (graph > _leastGraph && free(graph) < 0) {
      graph--;
    }
    return [for (final i in items) (i, heightOf(i, graph))];
  }

  @override
  Widget build(BuildContext context) {
    if (id == kBlank) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1.5),
        child: Stack(
          children: [
            const Positioned.fill(child: MetalPanel(radius: 5, screws: true, child: SizedBox.expand())),
            if (foot)
              Positioned(
                left: 3,
                right: 3,
                bottom: _pad,
                height: _footHeight,
                child: _footTouch(Baked(margin: 0, child: _footLook(Skin.dim))),
              ),
          ],
        ),
      );
    }
    final p = state.params;
    final color = p.tracked(log, () => Skin.x18Color(state.stripColor(id)));
    return LayoutBuilder(
      builder: (context, strip) {
        final narrow = strip.maxWidth < 46;
        final side = narrow ? 2.0 : 4.0;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: narrow ? 0.75 : 1.5),
          child: p.tracked(
            log,
            () => _layers(color, strip.maxWidth - (narrow ? 1.5 : 3), strip.maxHeight, side),
          ),
        );
      },
    );
  }

  static const double _pad = 4;
  static const double _footHeight = 40;

  /// El número para reconocer la columna al moverla.
  String get _footLabel {
    if (id == kBlank) return '';
    if (isMic(id)) return '${int.parse(id)}';
    if (id == 'aux') return ConsoleModel.current.usb ? '17' : 'USB';
    final n = id.substring(id.length - 1);
    return switch (id.substring(0, 2)) {
      'rt' => 'FX$n',
      'bu' => 'B$n',
      'fx' => 'S$n',
      'dc' => 'D$n',
      _ => 'LR',
    };
  }

  bool get _open => isGroup(id) && state.isOpen(id);

  /// El botón de abajo: en un subgrupo despliega sus canales; en todos, dejándolo
  /// apretado, se arrastra la columna.
  Widget _footLook(Color color) {
    final isG = isGroup(id);
    final from = group;
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isG
            ? (_open ? color : Color.lerp(color, Colors.black, 0.72))
            : from != null
            ? Color.lerp(Skin.x18Color(state.stripColor(from)), Colors.black, 0.72)
            : const Color(0xFF17161B),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: isG ? color : const Color(0xFF4A4852)),
      ),
      child: Column(
        children: [
          Expanded(
            child: _fit(
              isG
                  ? Icon(
                      _open != state.config.groupLast
                          ? Icons.keyboard_double_arrow_left
                          : Icons.keyboard_double_arrow_right,
                      size: 30,
                      color: _open ? Skin.black : color,
                    )
                  : Text(_footLabel, style: Skin.digits.copyWith(fontSize: 19, height: 1, color: Skin.ink)),
            ),
          ),
          if (id != kBlank) _footBox,
        ],
      ),
    );
  }

  /// Donde se lee el valor del fader.
  static final Widget _footBox = Container(
    height: _footValue,
    decoration: const BoxDecoration(
      color: Skin.black,
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(3)),
    ),
  );

  Widget _footTouch(Widget child) {
    final i = dragIndex;
    final touch = GestureDetector(
      behavior: HitTestBehavior.opaque,
      // En el modo fácil el subgrupo no se despliega: abre la ventanita con sus canales.
      onTap: isGroup(id) ? (state.easyMode ? onOpen : () => state.toggleOpen(id)) : null,
      child: child,
    );
    return i == null ? const SizedBox() : _DragHandle(index: i, child: touch);
  }

  /// En modo GAIN el fader es la ganancia de entrada (en el detalle del canal, no).
  bool get _gain => state.gainMode && !compact && (isMic(id) || id == 'aux');

  double? _levelOf() => _gain ? state.gainLevel(id) : state.faderLevel(id);

  /// Abajo, en UNA sola imagen, todo lo quieto; encima, solo lo que se mueve.
  /// Lo que va encima de una pieza: el dibujo vivo de puerta/compresor y la zona que abre el canal.
  void _overlays(List<Widget> moving, StripItem i, double h, double y, double side) {
    final gate = i == StripItem.gate;
    if ((gate && hasGate(id)) || (i == StripItem.comp && hasDyn(id))) {
      moving.add(
        Positioned(
          top: y,
          left: side,
          right: side,
          height: h,
          child: DynGraph(
            state: state,
            id: id,
            gate: gate,
            curve: false,
            // Sin puntito blanco en la puerta ni en el compresor (el autor, 2026-12-20); las barras rojas quedan.
            dot: false,
            points: gate ? _gatePoints : _compPoints,
            active: _on(gate ? 'gate/on' : 'dyn/on'),
          ),
        ),
      );
    }
    if (onOpenAt != null) {
      moving.add(
        Positioned(
          // Se toca todo el ancho de la tira, y también la separación de abajo.
          top: y,
          left: 0,
          right: 0,
          height: h + _gap,
          child: _shortcuts(i),
        ),
      );
    }
  }

  Widget _layers(Color color, double width, double height, double side) {
    final bottom = state.config.nameBottom;
    final still = <Widget>[
      if (!bottom) ...[_name(color, width - side * 2 - 6), const SizedBox(height: _gap)],
    ];
    final moving = <Widget>[];
    // Como subgrupo el nivel del envío no cuenta: que no parezca que sí.
    final sub = !_gain && state.inSubgroup(id, state.mix) == true;
    var y = _pad + (bottom ? 0 : _nameHeight + _gap);
    final footSpace = foot ? _footHeight + _gap : 0.0;
    final fit = itemsThatFit(state, layer ?? [id], height - _pad * 2 - footSpace, foot: foot, bare: bare);
    final eyeAt = isGroup(id) && !state.restricted && state.layerHasChannels
        ? _eyePlaces.where((p) => fit.any((f) => f.$1 == p)).firstOrNull
        : null;
    // Cada pieza va arriba o ABAJO del fader (Personalizar → TIRA; el autor: "todo tiene que ser movible").
    final below = state.config.belowItems;
    bool shown(StripItem i) => !compact || const {StripItem.mute, StripItem.solo, StripItem.pan}.contains(i);
    final upper = [
      for (final f in fit)
        if (!below.contains(f.$1) && shown(f.$1)) f,
    ];
    final lower = [
      for (final f in fit)
        if (below.contains(f.$1) && shown(f.$1)) f,
    ];
    final footSpace0 = foot ? _footHeight + _gap : 0.0;
    final under0 = _pad + footSpace0 + (bottom ? _nameHeight + _gap : 0);
    final lowHeight = lower.fold(0.0, (a, f) => a + f.$2 + _gap);
    final lowStill = <Widget>[];
    var ly = height - under0 - lowHeight;
    for (final (i, h) in lower) {
      ly += _gap;
      lowStill.add(const SizedBox(height: _gap));
      final item = i == eyeAt ? _eye() : _item(i);
      if (i == StripItem.pan) {
        moving.add(
          Positioned(
            top: ly,
            left: side,
            right: side,
            height: h,
            child: RepaintBoundary(child: item),
          ),
        );
        lowStill.add(SizedBox(height: h));
      } else {
        lowStill.add(SizedBox(height: h, width: double.infinity, child: item));
      }
      _overlays(moving, i, h, ly - _gap, side);
      ly += h;
    }
    for (final (n, (i, h)) in upper.indexed) {
      final item = i == eyeAt ? _eye() : _item(i);
      if (i == StripItem.pan) {
        // Aparte: en LR está y en otras mezclas no, y no hay que repintar la tira por eso.
        moving.add(
          Positioned(
            top: y,
            left: side,
            right: side,
            height: h,
            child: RepaintBoundary(child: item),
          ),
        );
        // El lugar se guarda también si abajo va el cuadrito negro del valor (si no, quedaba tapado por el paneo).
        if (n < upper.length - 1 || !foot) still.add(SizedBox(height: h + _gap));
      } else {
        still.add(SizedBox(height: h, width: double.infinity, child: item));
        still.add(const SizedBox(height: _gap));
      }
      _overlays(moving, i, h, y, side);
      y += h + _gap;
    }
    final box = BoxDecoration(
      color: Skin.black,
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: const Color(0xFF4A4852)),
    );
    still.addAll([
      if (!foot) ...[Container(height: _valueHeight, decoration: box), const SizedBox(height: _gap)],
      const Spacer(),
      ...lowStill,
      if (bottom) ...[const SizedBox(height: _gap), _name(color, width - side * 2 - 6)],
      if (foot) ...[
        const SizedBox(height: _gap),
        SizedBox(
          height: _footHeight,
          width: double.infinity,
          // El master no se mueve: todo el lugar es para su valor.
          child: dragIndex == null ? DecoratedBox(decoration: box) : _footLook(color),
        ),
      ],
    ]);
    final light = isGroup(id);
    final top = foot ? y : y + _valueHeight + _gap;
    final under = under0 + lowHeight;
    // Con SOLO FADERS, en todas las tiras por igual, lugar a la derecha del vúmetro para puerta y compresor.
    final right = side + (_onlyFaders && !compact ? DynBars.room : 0);
    final fader = Rect.fromLTRB(side, top, width - right, height - under);
    return Stack(
      children: [
        Positioned.fill(
          child: Baked(
            margin: 0,
            hole: (fader.top, fader.bottom),
            child: MetalPanel(
              radius: 5,
              light: light,
              padding: EdgeInsets.symmetric(vertical: _pad, horizontal: side),
              child: Column(children: still),
            ),
          ),
        ),
        Positioned.fill(
          // Solo se mira: los toques son de lo que está abajo (nombre, MUTE…).
          child: IgnorePointer(
            child: FaderBase(
              gain: _gain ? state.gainParam(id).max : null,
              strip: (size: Size(width, height), fader: fader, radius: 5, light: light),
            ),
          ),
        ),
        ...moving,
        if (foot)
          Positioned(
            // Se toca todo el ancho y hasta el borde, no solo lo dibujado.
            left: 0,
            right: 0,
            bottom: 0,
            height: _footHeight + _pad + _gap,
            child: _footTouch(const SizedBox.expand()),
          ),
        Positioned(
          top: foot ? null : y,
          bottom: foot ? _pad : null,
          left: side,
          right: side,
          height: !foot
              ? _valueHeight
              : dragIndex == null
              ? _footHeight
              : _footValue,
          child: IgnorePointer(
            child: _Level(
              state: state,
              read: _levelOf,
              builder: (level) => RepaintBoundary(child: _value(color, level, sub)),
            ),
          ),
        ),
        Positioned(
          top: top,
          left: side,
          right: right,
          bottom: under,
          child: _Level(
            state: state,
            read: _levelOf,
            builder: (level) => ConsoleFader(
              level: level,
              color: color,
              alert: _gain,
              big: !_gain && (isGroup(id) || id == AppState.mixStrip(state.mix)),
              base: false,
              meters: state.meters,
              meterChannels: state.meterChannels(id),
              speed: state.slow,
              onChanged: (v) => _gain ? state.setGain(id, v) : state.setFader(id, v),
              // SIN doble toque a 0 dB: en vivo, tocando un fader que no respondía, saltó a 0 dB y el
              // metrónomo sonó fortísimo (el autor, 2026-12-19). Un fader solo se mueve arrastrándolo.
            ),
          ),
        ),
        if (_showsWork)
          Positioned(
            top: top,
            left: side,
            right: right,
            bottom: under,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: DynBars(
                    state.meters,
                    id,
                    gate: _works(StripItem.gate),
                    comp: _works(StripItem.comp),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Con SOLO FADERS no están los dibujos: unas barritas al costado del fader dicen qué canal comprime y qué
  /// puerta está cerrada (el autor, 2026-12-21). El que esconde el dibujo en Personalizar tampoco ve la barrita.
  bool _works(StripItem i) =>
      _onlyFaders &&
      !compact &&
      !state.config.hiddenItems.contains(i) &&
      _applies(state, id, i) &&
      _on(i == StripItem.gate ? 'gate/on' : 'dyn/on');

  bool get _showsWork => !isGroup(id) && (_works(StripItem.gate) || _works(StripItem.comp));

  String get _tag {
    if (isGroup(id)) return t('${state.meterChannels(id).length} CANALES', '${state.meterChannels(id).length} CHANNELS');
    if (isMic(id)) return id;
    if (id == 'aux') return ConsoleModel.current.usb ? '17-18' : 'USB';
    return AppState.defaultStripName(id).toUpperCase();
  }

  Widget _name(Color color, double textWidth) => RawGestureDetector(
    gestures: {
      TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
        TapGestureRecognizer.new,
        (r) => r.onTap = onOpen,
      ),
      if (onHold != null)
        LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: holdTime),
          (r) => r.onLongPress = () {
            HapticFeedback.mediumImpact();
            onHold!();
          },
        ),
    },
    child: Container(
      width: double.infinity,
      height: _nameHeight,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: namePlate(color, group: isGroup(id)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Nombres largos: se achican hasta un punto y después se ABREVIAN (el autor: con la letra chiquita no se leía).
          ShortName(
            state.stripName(id),
            width: textWidth,
            style: Skin.label.copyWith(
              fontSize: 15,
              height: 1.1,
              fontWeight: FontWeight.w700,
              color: nameInk(color, group: isGroup(id)),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _tag,
                  style: Skin.digits.copyWith(
                    fontSize: 9,
                    height: 1,
                    color: nameInk(color, group: isGroup(id)).withValues(alpha: 0.7),
                  ),
                ),
                if (isMic(id) && state.preamp(id)?.phantom == true) ...[
                  const SizedBox(width: 4),
                  const _PhantomLight(),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _value(Color color, double? level, bool sub) => GlowDigits(
    sub
        ? 'SUB'
        : level == null
        ? '…'
        : _gain
        ? cleanFixed(state.gainParam(id).toReal(level), 1)
        : formatDb(levelToDb(level)),
    color: _gain ? Skin.red : color,
  );

  /// Las zonas que abren el canal en lo que se toca.
  Widget _shortcuts(StripItem item) {
    Widget zone(DetailTab tab, bool exists) => exists
        ? GestureDetector(
            key: ValueKey((id, item, tab)),
            behavior: HitTestBehavior.opaque,
            onTap: () => onOpenAt!(tab),
            child: const SizedBox.expand(),
          )
        : const SizedBox.expand();
    final gate = zone(DetailTab.gate, hasGate(id));
    final eq = zone(DetailTab.eq, eqBands(id) > 0);
    final comp = zone(DetailTab.dyn, hasDyn(id));
    final pre = zone(DetailTab.preamp, isMic(id));
    return switch (item) {
      StripItem.gain => pre,
      StripItem.gate => gate,
      StripItem.eq => eq,
      StripItem.comp => comp,
      StripItem.sends => zone(DetailTab.sends, isInput(id)),
      StripItem.flags => Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: pre),
                Expanded(child: gate),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(child: eq),
                Expanded(child: comp),
              ],
            ),
          ),
        ],
      ),
      _ => const IgnorePointer(child: SizedBox.expand()),
    };
  }

  bool _on(String path) => !isGroup(id) && state.params.integer('${stripBase(id)}/$path') == 1;

  /// Pone o saca el subgrupo del mixer.
  Widget _eye() {
    final on = state.groupInMixer(id);
    return ConsoleKey(
      lit: on,
      color: const Color(0xFF8FE3FF),
      onTap: onMixer ?? () => state.toggleInMixer(id),
      child: _fit(
        Icon(on ? Icons.visibility : Icons.visibility_off, size: 17),
      ),
    );
  }

  /// Entre los canales, el ojito va en un lugar que el subgrupo no usa.
  static const _eyePlaces = [StripItem.comp, StripItem.eq, StripItem.flags, StripItem.pan];

  List<double>? get _gatePoints => state.params.remember('gate $id', () => gatePoints(state.params, id));
  List<double>? get _eqPoints => state.params.remember('eq $id', () => eqPoints(state.params, id));
  List<double>? get _compPoints => state.params.remember('comp $id', () => compPoints(state.params, id));

  Widget _item(StripItem item) {
    final p = state.params;
    final group = isGroup(id);
    switch (item) {
      case StripItem.gain:
        final pre = state.preamp(id);
        return pre == null ? const SizedBox() : _GainBar(db: pre.db);
      case StripItem.flags:
        Widget flag(String label, bool exists, bool on, Color color) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(0.75),
            child: exists ? _Flag(label, on, color) : const SizedBox(),
          ),
        );
        return Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  flag('48V', isMic(id), state.preamp(id)?.phantom ?? false, Skin.red),
                  flag('G', hasGate(id), _on('gate/on'), Skin.green),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  flag('EQ', !group && eqBands(id) > 0, _on('eq/on'), Skin.green),
                  flag('C', hasDyn(id), _on('dyn/on'), Skin.green),
                ],
              ),
            ),
          ],
        );
      case StripItem.sends:
        if (!isInput(id)) return const SizedBox();
        return CustomPaint(
          painter: _SendsPainter([
            for (var m = 1; m <= kMixCount; m++)
              if (ConsoleModel.current.hasMix(m)) p.number(faderAddress(id, m)) ?? 0,
          ]),
        );
      case StripItem.gate:
        return hasGate(id) ? MiniGraph(points: _gatePoints, active: _on('gate/on')) : const SizedBox();
      case StripItem.eq:
        return !group && eqBands(id) > 0
            ? MiniGraph(points: _eqPoints, active: state.eqInUse(id) == 0, baseline: 0.5)
            : const SizedBox();
      case StripItem.comp:
        return hasDyn(id) ? MiniGraph(points: _compPoints, active: _on('dyn/on')) : const SizedBox();
      case StripItem.mute:
        if (state.restricted && !group) return const SizedBox();
        final muted = state.stripMuted(id);
        return ConsoleKey(
          dim: !state.mutesEnabled && muted != true,
          lit: muted == true,
          color: Skin.red,
          onTap: () => state.toggleStripMute(id),
          child: _fit(Text(muted == null ? '…' : 'MUTE', style: const TextStyle(fontSize: 13))),
        );
      case StripItem.solo:
        // En monitoreo no hay solo: el lugar es del ojito.
        // En el modo fácil los subgrupos se ven siempre: el ojito no hace falta.
        if (group && state.restricted) return state.easyMode ? const SizedBox() : _eye();
        if (state.restricted || (!group && soloAddress(id) == null)) return const SizedBox();
        final solo = ConsoleKey(
          lit: state.stripSolo(id) == true,
          color: const Color(0xFFFFD640),
          onTap: () => state.toggleSolo(id),
          child: _fit(const Text('SOLO', style: TextStyle(fontSize: 13))),
        );
        // En la capa Subgrupos no hay otro lugar libre para el ojito: van juntos.
        return group && !state.layerHasChannels
            ? Row(
                children: [
                  Expanded(child: solo),
                  const SizedBox(width: 3),
                  Expanded(child: _eye()),
                ],
              )
            : solo;
      case StripItem.pan:
        final a = state.stripPanAddress(id);
        if (a == null) return const SizedBox();
        return PanSlider(value: p.number(a), onChanged: (v) => state.setPan(id, v), onHold: onPanHold);
    }
  }
}

/// Dejándolo apretado un momento se levanta la columna y se arrastra.
class _DragHandle extends ReorderableDragStartListener {
  const _DragHandle({required super.index, required super.child});

  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(debugOwner: this, delay: const Duration(milliseconds: 180));
}

/// Se rearma solo cuando cambia el nivel: es lo que más se mueve, y así arrastrar un
/// fader no toca el resto de la tira.
class _Level extends StatefulWidget {
  const _Level({required this.state, required this.read, required this.builder});
  final AppState state;
  final double? Function() read;
  final Widget Function(double? level) builder;

  @override
  State<_Level> createState() => _LevelState();
}

class _LevelState extends State<_Level> {
  double? _shown;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_check);
  }

  @override
  void didUpdateWidget(_Level old) {
    super.didUpdateWidget(old);
    if (identical(old.state, widget.state)) return;
    old.state.removeListener(_check);
    widget.state.addListener(_check);
  }

  @override
  void dispose() {
    widget.state.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (widget.read() != _shown) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(_shown = widget.read());
}

/// Tiene 48V. El borde negro es para que se vea también sobre un nombre rojo.
class _PhantomLight extends StatelessWidget {
  const _PhantomLight();

  @override
  Widget build(BuildContext context) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: const Color(0xFFFF1E2E),
      border: Border.all(color: Skin.black, width: 2),
    ),
  );
}

class _Flag extends StatelessWidget {
  const _Flag(this.label, this.on, this.color);
  final String label;
  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: on ? color : Color.lerp(color, Colors.black, 0.82),
      borderRadius: BorderRadius.circular(2),
      boxShadow: on ? [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 4)] : null,
    ),
    child: _Strip._fit(
      Text(
        label,
        style: Skin.label.copyWith(
          fontSize: 9,
          height: 1,
          letterSpacing: 0,
          color: on ? Skin.black : Skin.dim,
        ),
      ),
    ),
  );
}

class _GainBar extends StatelessWidget {
  const _GainBar({required this.db});
  final double db;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _Strip._fit(
        Text(
          '${cleanFixed(db, 1)} dB',
          style: Skin.digits.copyWith(fontSize: 11, height: 1.1, color: Skin.style.panelInk),
        ),
      ),
      const SizedBox(height: 2),
      ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: (db + 12) / 72,
          minHeight: 4,
          color: const Color(0xFF6E9DFF),
          backgroundColor: Skin.black,
        ),
      ),
    ],
  );
}

/// Paneo horizontal: se arrastra en forma relativa; doble toque = centro; dejarlo
/// apretado abre el paneo fino.
class PanSlider extends StatefulWidget {
  const PanSlider({super.key, required this.value, required this.onChanged, this.onHold});
  final VoidCallback? onHold;
  final double? value;
  final ValueChanged<double> onChanged;

  @override
  State<PanSlider> createState() => _PanSliderState();
}

class _PanSliderState extends State<PanSlider> {
  double _drag = 0.5;

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    return LayoutBuilder(
      builder: (context, box) => RawGestureDetector(
        gestures: {
          if (v != null && widget.onHold != null)
            LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: _Strip.holdTime),
              (r) => r.onLongPress = () {
                HapticFeedback.mediumImpact();
                widget.onHold!();
              },
            ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: v == null ? null : () => widget.onChanged(0.5),
          onHorizontalDragStart: v == null ? null : (_) => _drag = v,
          onHorizontalDragUpdate: v == null
              ? null
              : (d) {
                  _drag = (_drag + d.primaryDelta! / box.maxWidth).clamp(0.0, 1.0).toDouble();
                  widget.onChanged(_drag);
                },
          child: CustomPaint(
            size: Size.infinite,
            painter: _PanPainter(v, MediaQuery.devicePixelRatioOf(context)),
          ),
        ),
      ),
    );
  }
}

class _PanPainter extends CustomPainter {
  _PanPainter(this.value, this.ratio) : super(repaint: Baked.epoch);
  final double? value;
  final double ratio;

  /// Casi todos están al centro: la misma imagen sirve para todos.
  static final _cache = ImageCacheOf<Object>(60);
  static const double _margin = 2;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final v = value == null ? null : (value! * size.width * ratio).round() / (size.width * ratio);
    final box = Size(size.width + _margin * 2, size.height + _margin * 2);
    final image = _cache.get(
      (box, v, ratio),
      box,
      ratio,
      (c) => _draw(c..translate(_margin, _margin), size, v),
    );
    drawBaked(canvas, image, const Offset(-_margin, -_margin), ratio);
  }

  static void _draw(Canvas canvas, Size size, double? v) {
    final slot = RRect.fromRectAndRadius(
      Rect.fromCenter(center: size.center(Offset.zero), width: size.width, height: math.min(size.height, 14)),
      const Radius.circular(3),
    );
    canvas.drawRRect(slot, Paint()..color = Skin.black);
    final cx = size.width / 2;
    if (v != null) {
      final x = 4 + v * (size.width - 8);
      canvas.drawRect(
        Rect.fromLTRB(math.min(x, cx), slot.top + 3, math.max(x, cx), slot.bottom - 3),
        Paint()..color = const Color(0xFF6E9DFF),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, size.height / 2), width: 7, height: 20),
          const Radius.circular(2),
        ),
        Paint()..color = Skin.ink,
      );
    }
    canvas.drawLine(Offset(cx, slot.top - 2), Offset(cx, slot.bottom + 2), Paint()..color = Skin.dim);
  }

  @override
  bool shouldRepaint(_PanPainter old) => old.value != value || old.ratio != ratio;
}

/// Un nombre en una línea que se achica como mucho hasta [minScale]; si igual no entra, se abrevia
/// (cada palabra a 4 letras, después a 3, después sin vocales) y por último se corta.
class ShortName extends StatelessWidget {
  const ShortName(this.name, {super.key, required this.style, this.minScale = 0.6, this.width});
  final String name;

  /// El ancho disponible, si ya se sabe: así no hace falta un LayoutBuilder (que rehace la tira entera).
  final double? width;
  final TextStyle style;
  final double minScale;

  static double _width(String text, TextStyle style) => (TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: TextDirection.ltr,
  )..layout()).width;

  /// La versión más larga de [name] que entra en [width] con [style].
  static String fit(String name, TextStyle style, double width) {
    if (_width(name, style) <= width) return name;
    final all = name.trim().split(RegExp(r"\s+"));
    // Primero se van las palabritas que no dicen nada ("Bajo y Gtr" -> "Bajo Gtr").
    const filler = {'y', 'e', 'de', 'del', 'la', 'el', 'and', '&', '+', '-', '/'};
    final kept = all.where((w) => !filler.contains(w.toLowerCase())).toList();
    final words = kept.isEmpty ? all : kept;
    String cut(String w, int n) => w.length <= n ? w : w.substring(0, n);
    String noVowels(String w) =>
        w.isEmpty ? w : w[0] + w.substring(1).replaceAll(RegExp('[aeiouáéíóúAEIOUÁÉÍÓÚ]'), '');
    final tries = [
      words.join(' '),
      for (final n in const [5, 4, 3]) words.map((w) => cut(w, n)).join(' '),
      words.map((w) => cut(noVowels(w), 4)).join(' '),
      words.map((w) => cut(noVowels(w), 3)).join(''),
    ];
    for (final t in tries) {
      if (_width(t, style) <= width) return t;
    }
    var t = tries.last;
    while (t.length > 1 && _width(t, style) > width) {
      t = t.substring(0, t.length - 1);
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final w = width;
    if (w != null) return _text(w);
    return LayoutBuilder(builder: (context, box) => _text(box.maxWidth));
  }

  Widget _text(double maxWidth) {
    final small = style.copyWith(fontSize: (style.fontSize ?? 14) * minScale);
    final full = _width(name, style);
    final text = !maxWidth.isFinite || full * minScale <= maxWidth ? name : fit(name, small, maxWidth);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1, style: style),
    );
  }
}

/// La cinta del nombre según la skin (ver [NameStyle]). El color del canal siempre se ve.
/// La de un subgrupo va al revés que la de los canales, como la tapa de su fader (el autor, 2026-12-23).
Decoration namePlate(Color color, {bool group = false}) {
  if (group) {
    final round = Skin.style.names == NameStyle.solid || Skin.style.names == NameStyle.neon;
    return BoxDecoration(
      borderRadius: round ? BorderRadius.circular(3) : null,
      color: _darkNames ? color : Skin.black,
      border: Border.all(color: color, width: 1.6),
    );
  }
  // Sin esquinas redondas: Flutter no deja redondear un borde de colores distintos.
  BoxDecoration stripe(Color fill, {required bool top, Color? edge}) => BoxDecoration(
    color: fill,
    border: Border(
      top: top ? BorderSide(color: color, width: 5) : BorderSide.none,
      bottom: top ? BorderSide.none : BorderSide(color: color, width: 4),
      left: BorderSide(color: edge ?? Colors.transparent, width: edge == null ? 0 : 1),
      right: BorderSide(color: edge ?? Colors.transparent, width: edge == null ? 0 : 1),
    ),
  );
  return switch (Skin.style.names) {
    NameStyle.solid => BoxDecoration(
      borderRadius: BorderRadius.circular(3),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color.lerp(color, Colors.white, 0.2)!, color],
      ),
      boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 8)],
    ),
    // Cinta de papel: crema, un poco torcida de color, con la franja del canal arriba.
    NameStyle.tape => BoxDecoration(
      color: const Color(0xFFF1ECDC),
      border: Border(top: BorderSide(color: color, width: 6)),
      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 2, offset: Offset(0, 1))],
    ),
    NameStyle.outline => stripe(const Color(0xFF16161A), top: false, edge: const Color(0x33FFFFFF)),
    NameStyle.engraved => stripe(const Color(0xFF2A2C2A), top: true),
    NameStyle.neon => BoxDecoration(
      borderRadius: BorderRadius.circular(5),
      color: const Color(0xFF1A2227),
      border: Border.all(color: color, width: 1.6),
      boxShadow: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 9)],
    ),
  };
}

/// Estilos en los que la cinta de los canales ya es oscura.
bool get _darkNames => switch (Skin.style.names) {
  NameStyle.solid || NameStyle.tape => false,
  NameStyle.outline || NameStyle.engraved || NameStyle.neon => true,
};

/// Color de la letra sobre la cinta del nombre.
Color nameInk(Color color, {bool group = false}) => group ? (_darkNames ? Skin.black : color) : switch (Skin.style.names) {
  NameStyle.solid => Skin.black,
  NameStyle.tape => const Color(0xFF1C1A16),
  NameStyle.outline => color,
  NameStyle.engraved => const Color(0xFFF1EAD6),
  NameStyle.neon => Color.lerp(color, Colors.white, 0.25)!,
};

/// Cuánto manda el canal a cada mezcla: 6 monitores y 4 efectos, una barrita por renglón (como X AIR Edit).
/// Solo se mira; tocarlas abre ENVÍOS.
class _SendsPainter extends CustomPainter {
  const _SendsPainter(this.levels);
  final List<double> levels;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3)),
      Paint()..color = Skin.black,
    );
    final h = (size.height - 2) / levels.length;
    for (final (i, v) in levels.indexed) {
      final y = 1 + i * h;
      final row = Rect.fromLTWH(2, y + 0.5, size.width - 4, h - 1);
      canvas.drawRect(row, Paint()..color = const Color(0xFF24222A));
      if (v <= 0) continue;
      canvas.drawRect(
        Rect.fromLTWH(row.left, row.top, row.width * v.clamp(0.0, 1.0), row.height),
        Paint()..color = Skin.x18Color(i < levels.length - 4 ? 6 : 4),
      );
    }
  }

  @override
  bool shouldRepaint(_SendsPainter old) => !listEquals(old.levels, levels);
}
