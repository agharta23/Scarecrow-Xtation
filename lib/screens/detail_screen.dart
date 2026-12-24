import '../logic/lang.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/db_scale.dart';
import '../logic/ui_config.dart';
import '../skin/pc_helpers.dart';
import '../skin/baked.dart';
import '../skin/console_fader.dart';
import '../skin/dyn_scope.dart';
import '../skin/eq_graph.dart';
import '../skin/mini_graphs.dart';
import '../skin/rta_view.dart';
import '../skin/skin.dart';
import '../skin/upright_drag.dart';
import '../x18/channel_params.dart';
import '../x18/strip_ids.dart';
import 'fx_screen.dart';
import 'param_controls.dart';
import 'strip_editor.dart';
import 'strip_view.dart';

/// En el orden en que pasa la señal por la X18: previo y corte de graves, puerta, insert,
/// EQ, compresor y fader (es fijo; dicho por Behringer, citado en Gearspace).
enum DetailTab {
  preamp('PREVIO'),
  gate('PUERTA'),
  insert('INSERT'),
  eq('EQ'),
  geq('GEQ'),
  dyn('COMP'),
  sends('ENVÍOS'),
  setup('CANAL');

  const DetailTab(this._label);
  final String _label;
  String get label => term(_label);

  bool appliesTo(String id) => switch (this) {
    preamp => isMic(id),
    gate => hasGate(id),
    insert => hasInsert(id),
    eq || setup => true,
    dyn => hasDyn(id),
    geq => hasGeq(id),
    sends => isInput(id),
  };
}

/// El detalle como segunda pantalla: sigue al canal que se toca en otro aparato.
class Following {
  const Following({
    required this.name,
    required this.tab,
    required this.lost,
    required this.readOnly,
    required this.onLeave,
  });
  final String name;

  /// La pestaña abierta allá; '' = la que haya elegido el que mira esta pantalla.
  final String tab;
  final bool lost;
  final bool readOnly;
  final VoidCallback onLeave;
}

/// Detalle de una tira: todo su procesamiento, con el fader siempre a mano.
class DetailScreen extends StatefulWidget {
  const DetailScreen({
    super.key,
    required this.state,
    required this.id,
    this.tab = DetailTab.eq,
    this.follow,
    this.embedded = false,
  });

  /// Adentro de la pantalla de PC: sin encabezado, tira ni pestañas, que ya están alrededor. Canal y pestaña
  /// los decide esa pantalla.
  final bool embedded;
  final AppState state;
  final String id;
  final DetailTab tab;
  final Following? follow;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  late String _id = widget.id;
  late DetailTab _tab = widget.tab;
  int _band = 0;

  AppState get s => widget.state;
  String get _base => stripBase(_id);

  @override
  void initState() {
    super.initState();
    // En buses y LR, entrar directo al EQ que está sonando.
    if (_tab == DetailTab.eq && (s.eqInUse(_id) ?? 0) > 0) _tab = DetailTab.geq;
    _load();
  }

  Following? get _follow => widget.follow;

  @override
  void didUpdateWidget(DetailScreen old) {
    super.didUpdateWidget(old);
    final f = _follow;
    if (widget.embedded) {
      if (old.id == widget.id && old.tab == widget.tab) return;
      if (_id != widget.id) _band = 0;
      _id = widget.id;
      _tab = widget.tab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _load();
        if (_tab == DetailTab.insert) s.askNode('${_base.substring(1)}/insert');
      });
      return;
    }
    if (f == null || (old.id == widget.id && old.follow?.tab == f.tab)) return;
    if (_id != widget.id) _band = 0;
    _id = widget.id;
    if (f.tab.isNotEmpty) _tab = widget.tab;
    if (!_tab.appliesTo(_id)) _tab = DetailTab.eq;
    // Recién después de dibujar: pedir el espectro avisa a media app.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  /// Las pantallas que siguen a este aparato muestran lo mismo.
  void _tellScreens() {
    if (_follow == null) s.devices.look(_id, _tab.name);
  }

  void _load() {
    _tellScreens();
    s.requestDetail(_id);
    s.meters.track(_id);
    _syncRta();
  }

  String? _rtaId;

  String get _gateKey => gateKeyStrip(_id, _int(kGateKey.path));

  /// El espectro se pide solo en las pestañas que lo muestran: la fuente es
  /// compartida con las otras apps.
  void _syncRta() {
    final wanted = switch (_tab) {
      DetailTab.preamp || DetailTab.eq || DetailTab.geq => _id,
      // En la puerta, el espectro de lo que la abre: así se ve dónde poner el filtro.
      DetailTab.gate => _gateKey,
      _ => null,
    };
    if (wanted == _rtaId) return;
    _rtaId = wanted;
    wanted == null ? s.closeRta() : s.openRta(wanted);
  }

  @override
  void dispose() {
    s.closeRta();
    s.meters.track(null);
    super.dispose();
  }

  /// Pasa a la tira de al lado dentro de la capa.
  void _go(int step) {
    final list = s.layer.strips.where(hasDetail).toSet().toList();
    if (list.isEmpty) return;
    final i = list.indexOf(_id);
    setState(() {
      _id = list[(i < 0 ? 0 : i + step) % list.length];
      _band = 0;
      if (!_tab.appliesTo(_id)) _tab = DetailTab.eq;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) => widget.embedded
      ? _embedded()
      : UiConfig.pc && _follow == null
      ? ArrowKeys(onStep: _go, child: _page())
      : _page();

  Widget _embedded() => ListenableBuilder(
    listenable: s,
    builder: (context, _) => MetalPanel(
      radius: 5,
      padding: const EdgeInsets.all(6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    t('${s.stripName(_id)}  ·  ${_tab == DetailTab.setup ? 'CANAL' : _tab.label}', '${s.stripName(_id)}  ·  ${_tab == DetailTab.setup ? 'CHANNEL' : _tab.label}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Skin.label.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Skin.onPanel(Skin.x18Color(s.stripColor(_id))),
                    ),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: ConsoleKey(
                    lit: false,
                    onTap: _copyMenu,
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('COPIAR / PEGAR', 'COPY / PASTE'))),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(child: _content()),
        ],
      ),
    ),
  );

  Widget _page() => Scaffold(
    backgroundColor: Skin.black,
    body: SafeArea(
      child: ListenableBuilder(
        listenable: s,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) => Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                _header(tabs: _low(box)),
                const SizedBox(height: 3),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: box.maxWidth >= 700 ? 96 : 72,
                        child: IgnorePointer(
                          ignoring: _follow?.readOnly ?? false,
                          child: StripView(
                            state: s,
                            id: _id,
                            compact: true,
                            onHold: () => showStripEditor(context, s, _id),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: MetalPanel(
                          radius: 5,
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!_low(box)) ...[_tabs(), const SizedBox(height: 8)],
                              Expanded(
                                child: IgnorePointer(ignoring: _follow?.readOnly ?? false, child: _content()),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  // ---------- armazón ----------

  /// Celular acostado: las solapas van en la barra de arriba, en lugar del nombre (que ya está en la tira).
  bool _low(BoxConstraints box) => _follow == null && box.maxHeight < 460 && box.maxWidth > 560;

  Widget _header({bool tabs = false}) {
    Widget key(
      double width,
      Widget child,
      VoidCallback onTap, {
      bool lit = false,
      Color color = Skin.green,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: SizedBox(
        width: width,
        child: ConsoleKey(lit: lit, color: color, onTap: onTap, child: child),
      ),
    );
    return MetalPanel(
      radius: 5,
      padding: const EdgeInsets.all(4),
      child: SizedBox(
        height: 42,
        child: Row(
          children: [
            key(
              46,
              const Icon(Icons.arrow_back, size: 20),
              _follow?.onLeave ?? () => Navigator.of(context).pop(),
            ),
            if (_follow == null) key(42, const Icon(Icons.chevron_left), () => _go(-1)),
            if (tabs)
              Expanded(child: _tabs())
            else
            Expanded(
              child: Text(
                s.stripName(_id),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Skin.label.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Skin.onPanel(Skin.x18Color(s.stripColor(_id))),
                ),
              ),
            ),
            if (_follow == null) key(42, const Icon(Icons.chevron_right), () => _go(1)),
            if (_follow case final f?)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    f.lost ? t('BUSCANDO A ${f.name}…', 'LOOKING FOR ${f.name}…') : t('PANTALLA DE ${f.name}', 'DISPLAY OF ${f.name}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Skin.label.copyWith(fontSize: 14, color: f.lost ? Skin.onPanel(Skin.amber) : Skin.panelDim),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: SizedBox(width: 62, child: FineKey(state: s)),
            ),
            if (!(_follow?.readOnly ?? false))
              key(46, const Icon(Icons.copy, size: 18), _copyMenu),
          ],
        ),
      ),
    );
  }

  Widget _tabs() {
    final tabs = DetailTab.values.where((t) => t.appliesTo(_id)).toList();
    return SizedBox(
      height: 38,
      child: LayoutBuilder(
        builder: (context, box) => ListView(
          scrollDirection: Axis.horizontal,
          itemExtent: math.max(box.maxWidth / tabs.length, 46),
          children: [
            for (final tab in tabs)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: ConsoleKey(
                  lit: tab == _tab,
                  onTap: () {
                    setState(() => _tab = tab);
                    _tellScreens();
                    if (tab == DetailTab.insert) s.askNode('${_base.substring(1)}/insert');
                    _syncRta();
                  },
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasGeq(_id) && (tab == DetailTab.eq || tab == DetailTab.geq)) ...[
                          Led(
                            color: Skin.green,
                            on: s.eqInUse(_id) != null && (s.eqInUse(_id) == 0) == (tab == DetailTab.eq),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          hasGeq(_id) && tab == DetailTab.eq
                              ? t('PARAMÉTRICO', 'PEQ')
                              : (tab == DetailTab.geq ? t('GRÁFICO', 'GEQ') : tab.label),
                          style: const TextStyle(fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content() => switch (_tab) {
    DetailTab.preamp => _dynamics(
      graph: _rta(
        child: MiniGraph(
          points: lowCutPoints(s.params, _id),
          active: _int('preamp/hpon') == 1,
          baseline: 0.8,
          filled: false,
        ),
      ),
      controls: _preamp(),
    ),
    DetailTab.gate => _gate(),
    DetailTab.insert => _insert(),
    DetailTab.eq => _eq(),
    DetailTab.dyn => _dynamics(
      graph: DynScope(state: s, id: _id, gate: false, active: _int('dyn/on') == 1),
      controls: [
        _row([_toggle('dyn/on', t('ACTIVO', 'ON')), ..._choice(kDynMode), _toggle(kDynAuto, 'AUTO')]),
        _row([..._choice(kDynDet), ..._choice(kDynEnv)]),
        _knobs([
          _knob(kDynThr),
          _choiceKnob(kDynRatio),
          _knob(kDynKnee),
          for (final p in kDynParams) _knob(p),
        ]),
      ],
    ),
    DetailTab.geq => _geq(),
    DetailTab.sends => _sends(),
    DetailTab.setup => _scroll(_setup()),
  };

  /// Puerta, con el filtro de la señal que la abre (side chain) y el espectro de esa señal
  /// detrás (pedido de el autor, 2026-12-19: "elegir bien la fundamental de un tom").
  Widget _gate() {
    final key = _gateKey;
    if (_tab == DetailTab.gate && key != _rtaId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncRta();
      });
    }
    final scope = DynScope(state: s, id: _id, gate: true, active: _int('gate/on') == 1);
    final filter = _rta(
      id: key,
      child: MiniGraph(
        points: gateFilterPoints(s.params, _id),
        active: _int('gate/filter/on') == 1,
        filled: false,
      ),
    );
    return _dynamics(
      graph: LayoutBuilder(
        builder: (context, box) => box.maxHeight > box.maxWidth * 0.9
            ? Column(
                children: [
                  Expanded(child: scope),
                  const SizedBox(height: 8),
                  Expanded(child: filter),
                ],
              )
            : Row(
                children: [
                  Expanded(child: scope),
                  const SizedBox(width: 8),
                  Expanded(child: filter),
                ],
              ),
      ),
      controls: [
        _row([_toggle('gate/on', t('PUERTA', 'GATE')), ..._choice(kGateMode)]),
        _knobs([for (final p in kGateParams) _knob(p), _choiceKnob(kGateKey)]),
        _row([_toggle('gate/filter/on', t('FILTRO (SIDE CHAIN)', 'SIDE CHAIN FILTER'))]),
        _knobs([_choiceKnob(kGateFilterType), _knob(kGateFilterFreq)]),
      ],
    );
  }

  Widget _scroll(List<Widget> children) => GripScroll(children: children);

  /// Espectro en vivo con su cartelito y, encima, [child].
  Widget _rta({Widget? child, bool grid = true, String? id}) => Stack(
    fit: StackFit.expand,
    children: [
      RtaBackdrop(state: s, grid: grid, child: child),
      Positioned(
        top: 0,
        right: 0,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (s.rta.on && s.canPickRtaPoint) RtaPointKey(state: s, id: id ?? _id),
            RtaBadge(state: s, id: id ?? _id),
          ],
        ),
      ),
    ],
  );

  /// Dibujo arriba (o al costado, si hay ancho) y controles. El dibujo queda
  /// siempre a la vista: solo se deslizan los controles.
  Widget _dynamics({required Widget graph, required List<Widget> controls}) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth > 560) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: box.maxWidth * 0.54, child: graph),
            const SizedBox(width: 12),
            Expanded(child: _scroll(controls)),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: (box.maxHeight * 0.25).clamp(110.0, 260.0), child: graph),
          const SizedBox(height: 10),
          Expanded(child: _scroll(controls)),
        ],
      );
    },
  );

  // ---------- controles sueltos ----------

  int? _int(String path) => s.params.integer('$_base/$path');

  Widget _row(List<Widget> keys) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        for (final k in keys)
          Expanded(
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1.5), child: k),
          ),
      ],
    ),
  );

  Widget _knobs(List<Widget> knobs, {double minWidth = 88}) => KnobGrid(minWidth: minWidth, children: knobs);

  Widget _key(
    String label,
    bool lit,
    VoidCallback? onTap, {
    Color color = Skin.amber,
    VoidCallback? onHold,
    bool tint = false,
  }) => SizedBox(
    height: 40,
    child: Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: ConsoleKey(
        lit: lit,
        color: color,
        onTap: onTap,
        onLongPress: onHold,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, style: TextStyle(fontSize: 14, color: tint && !lit ? Skin.onKey(color) : null)),
        ),
      ),
    ),
  );

  Widget _toggle(String path, String label, {Color color = Skin.green}) {
    final v = _int(path);
    return _key(
      label,
      v == 1,
      v == null ? null : () => s.params.setInteger('$_base/$path', 1 - v),
      color: color,
    );
  }

  List<Widget> _choice(Choice c) {
    final v = _int(c.path);
    return [
      for (final (i, o) in c.options.indexed)
        _key(o, v == i, v == null ? null : () => s.params.setInteger('$_base/${c.path}', i)),
    ];
  }

  Widget _knob(Param p, {String? address, Color color = Skin.amber}) {
    final a = address ?? '$_base/${p.path}';
    return ParamKnob(key: ValueKey(a), state: s, param: p, address: a, color: color);
  }

  Widget _choiceKnob(Choice c) {
    final a = '$_base/${c.path}';
    return ChoiceKnob(key: ValueKey(a), state: s, choice: c, address: a);
  }

  Future<String?> _askText(String title, String hint, {String initial = ''}) =>
      askText(context, title, hint, initial: initial);

  // ---------- previo ----------

  List<Widget> _preamp() {
    final head = s.headampOf(_id);
    final phantom = head == null ? null : s.params.integer('$head/phantom');
    return [
      _row([
        if (head == null || AppState.hasPhantom(head)) _key('48V', phantom == 1, phantom == null ? null : () => _phantom(head!, phantom), color: Skin.red),
        _toggle('preamp/invert', t('FASE Ø', 'POLARITY Ø'), color: Skin.amber),
        _toggle('preamp/hpon', 'LOW CUT'),
      ]),
      _knobs([
        if (head != null) _knob(kHeadampGain, address: '$head/gain', color: const Color(0xFF6E9DFF)),
        _knob(kLowCut),
      ]),
      const SizedBox(height: 10),
      Text(
        head == null
            ? t('Este canal no está tomando una entrada de micrófono.', 'This channel is not using a mic input.')
            : t('Entrada ${int.parse(head.substring(head.length - 2))}. La ganancia y los 48V son '
                  'de la entrada: si otro canal la usa, también le cambian.', 'Input ${int.parse(head.substring(head.length - 2))}. Gain and 48V belong to '
                  'the input: any other channel using it changes too.'),
        style: Skin.label.copyWith(fontSize: 13, color: Skin.panelDim),
      ),
    ];
  }

  /// De dónde viene el audio del canal (pedido de el autor, 2026-12-20): la ficha de atrás (entrada directa)
  /// o la computadora por USB. Siempre a la vista, como en Mixing Station.
  Widget _source() {
    final usb = _int('preamp/rtnsw');
    final rtn = _int('config/rtnsrc');
    final aux = _id == 'aux';
    final mic = aux ? null : _int('config/insrc');
    final ficha = aux ? 'IN AUX' : (mic == null ? 'IN' : 'IN ${mic + 1}');
    final port = rtn == null ? 'USB' : (aux ? 'USB ${rtn * 2 + 1}-${rtn * 2 + 2}' : 'USB ${rtn + 1}');
    void set(int v) => s.params.setInteger('$_base/preamp/rtnsw', v);
    return _row([
      _key(ficha, usb == 0, usb == null ? null : () => usb == 0 ? null : set(0), color: Skin.green),
      _key(
        port,
        usb == 1,
        usb == null ? null : () => usb == 1 ? null : set(1),
        color: const Color(0xFF6E9DFF),
      ),
    ]);
  }

  Future<void> _phantom(String head, int now) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(now == 1 ? t('¿Apagar los 48V?', 'Turn 48V off?') : t('¿Prender los 48V?', 'Turn 48V on?')),
        content: Text(t('Puede hacer un golpe fuerte. Muteá el canal antes.', 'It can make a loud pop. Mute the channel first.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(t('Cancelar', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(now == 1 ? t('Apagar', 'Turn off') : t('Prender', 'Turn on')),
          ),
        ],
      ),
    );
    if (ok == true) s.params.setInteger('$head/phantom', 1 - now);
  }

  // ---------- insert ----------

  Widget _insert() {
    final sel = _int('insert/sel');
    final options = insertOptions(_id);
    final node = '${_base.substring(1)}/insert';
    final says = s.nodes[node];
    void pick(int i) {
      s.params.setInteger('$_base/insert/sel', i);
      s.askNode(node);
    }

    String label(int i) {
      if (i == 0) return options[0];
      final slot = _id == 'lr' ? i : (i + 1) ~/ 2;
      return '${options[i]}\n${s.fxEffect(slot)?.name ?? '…'}';
    }

    Widget key(int i) => SizedBox(
      height: 62,
      child: ConsoleKey(
        lit: sel == i,
        color: Skin.x18Color(4),
        onTap: sel == null ? null : () => pick(i),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label(i), maxLines: 2, textAlign: TextAlign.center),
        ),
      ),
    );
    final on = _int('insert/on');
    return _scroll([
      _row([
        _key(
          on == null ? '…' : (on == 1 ? t('INSERT PRENDIDO', 'INSERT ON') : t('INSERT APAGADO', 'INSERT OFF')),
          on == 1,
          on == null
              ? null
              : () {
                  s.params.setInteger('$_base/insert/on', 1 - on);
                  s.askNode(node);
                },
          color: Skin.green,
        ),
        _key(
          t('VER EFECTOS', 'OPEN FX'),
          false,
          () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FxScreen(state: s))),
        ),
      ]),
      _row([key(0)]),
      for (var i = 1; i < options.length; i += 4) _row([for (var n = i; n < i + 4; n++) key(n)]),
      Text(says == null ? '' : t('La consola dice: $says', 'Mixer reports: $says'), style: Skin.digits.copyWith(fontSize: 15, color: Skin.style.panelInk)),
      const SizedBox(height: 10),
      Text(
        t('El insert va después de la puerta y antes del EQ. Un efecto insertado pasa a ser solo de '
        'este lugar: deja de servir como efecto general.', 'The insert sits after the gate and before the EQ. An inserted effect works only '
        'here: it stops working as a send effect.'),
        style: Skin.label.copyWith(fontSize: 13, color: Skin.panelDim),
      ),
    ]);
  }

  // ---------- EQ ----------

  /// Buses y LR: cuál de los tres EQ está sonando, arriba de las dos pestañas de EQ.
  Widget _eqInUse() {
    final mode = _int(kGeqMode.path);
    final on = _int('eq/on');
    return _row([
      _key(
        on == null ? '…' : (on == 1 ? t('EQ PRENDIDO', 'EQ ON') : t('EQ APAGADO', 'EQ OFF')),
        on == 1,
        on == null ? null : () => s.params.setInteger('$_base/eq/on', 1 - on),
        color: Skin.green,
      ),
      for (final (i, o) in kGeqMode.options.indexed)
        _key(
          mode == i ? (on == 1 ? t('SUENA: $o', 'ACTIVE: $o') : t('ELEGIDO: $o', 'SELECTED: $o')) : t('USAR $o', 'USE $o'),
          mode == i && on == 1,
          mode == null ? null : () => s.params.setInteger('$_base/${kGeqMode.path}', i),
          color: Skin.green,
        ),
    ]);
  }

  /// Apaga a la vista el EQ que no está sonando.
  Widget _dimUnless(bool sounding, Widget child) => Opacity(opacity: sounding ? 1 : 0.35, child: child);

  Widget _eq() {
    if (!hasGeq(_id)) return _parametric();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _eqInUse(),
        Expanded(child: _dimUnless(s.eqInUse(_id) == 0, _parametric())),
      ],
    );
  }

  Widget _parametric() {
    final off = {
      for (var b = 0; b < eqBands(_id); b++)
        if (s.bandOff(_id, b + 1)) b,
    };
    final n = _band + 1;
    final color = kBandColors[_band];
    final type = _int(eqType(n).path);
    final isCut = type == 0 || type == 5;
    final cut = isMic(_id) ? s.params.number('$_base/${kLowCut.path}') : null;
    final graph = _rta(
      grid: false,
      child: EqGraph(
        bands: eqCurveBands(s.params, _id),
        active: s.eqInUse(_id) == 0,
        off: off,
        selected: _band,
        speed: s.slow,
        onSelect: (b) => setState(() => _band = b),
        cut: cut == null ? null : kLowCut.toReal(cut),
        cutOn: _int('preamp/hpon') == 1,
        onCut: (f) => s.params.setNumber('$_base/${kLowCut.path}', kLowCut.toOsc(f)),
        onQ: (b, q) {
          final t = _int(eqType(b + 1).path);
          if (t == 0 || t == 5) return; // los cortes no tienen Q
          s.params.setNumber('$_base/${eqQ(b + 1).path}', eqQ(b + 1).toOsc(q));
        },
        onMove: (b, f, g) {
          final t = _int(eqType(b + 1).path);
          s.params.setNumber('$_base/${eqFreq(b + 1).path}', eqFreq(b + 1).toOsc(f));
          // Los cortes no tienen ganancia, y una banda apagada sigue apagada: solo se
          // mueven de costado.
          if (t != 0 && t != 5 && !off.contains(b)) {
            s.params.setNumber('$_base/${eqGain(b + 1).path}', eqGain(b + 1).toOsc(g));
          }
        },
      ),
    );
    final bandKeys = [
        if (!hasGeq(_id)) _toggle('eq/on', 'EQ'),
        if (isMic(_id)) _toggle('preamp/hpon', 'LOW CUT', color: kLowCutColor),
        for (var b = 0; b < eqBands(_id); b++)
          _key(
            off.contains(b) ? '${b + 1} OFF' : '${b + 1}',
            b == _band,
            () => setState(() => _band = b),
            color: off.contains(b) ? const Color(0xFF8A8893) : kBandColors[b],
            tint: true,
            onHold: () {
              setState(() => _band = b);
              s.toggleBand(_id, b + 1);
            },
          ),
    ];
    final keys = [_row(bandKeys), _row(_choice(eqType(n)))];
    final list = [
      _knob(eqFreq(n), color: color),
      if (!isCut) _knob(eqGain(n), color: color),
      if (!isCut) _knob(eqQ(n), color: color),
      if (isMic(_id)) _knob(kLowCut, color: kLowCutColor),
    ];
    final knobs = _knobs(list);
    return LayoutBuilder(
      builder: (context, box) {
        // Celular acostado: casi todo para la curva, que se maneja con el dedo (el autor, 2026-12-22: "que sea más
        // toqueteable desde el ecualizador mismo y no tanto de las perillas"). Todo a la vista, sin deslizar.
        if (!widget.embedded && box.maxHeight < 380 && box.maxWidth > 440) {
          final small = [...bandKeys, ..._choice(eqType(n))];
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: graph),
              const SizedBox(width: 8),
              SizedBox(
                width: 208,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < small.length; i += 3)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              for (var k = i; k < i + 3; k++)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                                    child: k < small.length ? small[k] : null,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 2),
                    _knobs(list, minWidth: 50),
                  ],
                ),
              ),
            ],
          );
        }
        // Acostado y bajito: los controles van al costado de la curva. En la PC, siempre: abajo le comían el
        // alto y quedaba 6 a 1, muy aplastado (el autor, 2026-12-22).
        if ((widget.embedded || box.maxHeight < 380) && box.maxWidth > 560) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: graph),
              const SizedBox(width: 10),
              SizedBox(
                width: widget.embedded ? (box.maxWidth * 0.34).clamp(300.0, 620.0) : 300,
                child: _scroll([...keys, knobs]),
              ),
            ],
          );
        }
        final wide = box.maxWidth > 700;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: graph),
            const SizedBox(height: 10),
            if (wide)
              Row(
                children: [
                  Expanded(child: Column(children: keys)),
                  const SizedBox(width: 16),
                  Expanded(child: knobs),
                ],
              )
            else ...[
              ...keys,
              // Celular parado: las cuatro en una fila, así el dibujo queda más alto (el autor, 2026-12-22).
              _knobs(list, minWidth: 54),
            ],
          ],
        );
      },
    );
  }

  Widget _geq() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _eqInUse()),
          const SizedBox(width: 6),
          RtaBadge(state: s, id: _id),
        ],
      ),
      Expanded(
        child: _dimUnless(
          (s.eqInUse(_id) ?? 0) > 0,
          LayoutBuilder(
            builder: (context, box) {
              // Las bandas van de 20 Hz a 20 kHz parejas en escala logarítmica: el
              // espectro queda alineado con cada fader y se desliza junto con ellos.
              final w = math.max(box.maxWidth / kGeqBands.length, 24.0);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: w * kGeqBands.length,
                  child: RtaBackdrop(
                    state: s,
                    pad: w / 2,
                    child: Row(children: [for (final f in kGeqBands) Expanded(child: _geqFader(f))]),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ],
  );

  Widget _geqFader(String f) {
    final p = geqBand(f);
    final a = '$_base/${p.path}';
    final v = s.params.number(a);
    return GeqFader(
      key: ValueKey(a),
      label: f,
      value: v,
      text: v == null ? '…' : cleanFixed(p.toReal(v), 1),
      speed: s.slow,
      onChanged: (x) => s.params.setNumber(a, x),
      onReset: () => s.params.setNumber(a, p.toOsc(0)),
    );
  }

  // ---------- envíos ----------

  Widget _sends() {
    final mixes = s.mixOptions.where((o) => o.mix > 0).toList();
    return LayoutBuilder(
      builder: (context, box) => ListView(
        scrollDirection: Axis.horizontal,
        itemExtent: math.max(box.maxWidth / mixes.length, 58),
        children: [for (final o in mixes) _SendStrip(state: s, id: _id, mix: o.mix)],
      ),
    );
  }

  // ---------- nombre, color y asignación ----------

  List<Widget> _setup() {
    final color = s.params.integer(colorAddress(_id));
    Widget title(String t) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Text(t, style: Skin.label.copyWith(fontSize: 14, color: Skin.panelDim)),
    );
    List<Widget> bits(String path, String prefix, Color c) {
      final v = _int(path);
      return [
        for (var n = 0; n < 4; n++)
          _key(
            '$prefix ${n + 1}',
            v != null && v & (1 << n) != 0,
            v == null ? null : () => s.params.setInteger('$_base/$path', v ^ (1 << n)),
            color: c,
          ),
      ];
    }

    final hasLr = isInput(_id) || _id.startsWith('bus');
    final dca = [title('DCA'), _row(bits('grp/dca', 'DCA', Skin.green))];
    final mute = [title(t('GRUPOS DE MUTE', 'MUTE GROUPS')), _row(bits('grp/mute', 'MUTE', Skin.red))];
    Widget column(List<Widget> c) => Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
    );

    return [
      // De dónde viene el audio (el autor, 2026-12-20): acá, en CANAL, no en el mixer.
      if (ConsoleModel.current.usb && (isMic(_id) || _id == 'aux')) ...[title(t('DE DÓNDE VIENE EL AUDIO', 'CHANNEL SOURCE')), _source()],
      if (isInput(_id)) ...[
        title(s.devices.locked ? t('SUBGRUPO (se cambia en ${s.devices.lockedBy})', 'SUBGROUP (edited on ${s.devices.lockedBy})') : t('SUBGRUPO', 'SUBGROUP')),
        for (var i = 0; i < s.config.groups.length; i += 6)
          _row([
            for (final g in s.config.groups.skip(i).take(6))
              _key(
                g.name,
                g.channels.contains(_id),
                s.devices.locked ? null : () => s.toggleGroupMember(g.id, _id),
                color: Skin.accent,
              ),
          ]),
      ],
      title(hasLr ? t('NOMBRE, COLOR Y SALIDA PRINCIPAL', 'NAME, COLOR & MAIN OUT') : t('NOMBRE Y COLOR', 'NAME & COLOR')),
      _row([
        _key(s.stripName(_id), false, s.params.text(nameAddress(_id)) == null ? null : _rename),
        if (hasLr) _toggle('mix/lr', t('A MAIN LR', 'MAIN LR')),
      ]),
      _row([
        for (var c = 1; c <= 7; c++)
          GestureDetector(
            onTap: color == null ? null : () => s.params.setInteger(colorAddress(_id), c),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Skin.x18Color(c),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: color != null && color & 7 == c ? Colors.white : Colors.black,
                  width: 3,
                ),
              ),
            ),
          ),
      ]),
      if (isInput(_id) &&
          (s.config.busGroups || s.mixOptions.any((o) => s.inSubgroup(_id, o.mix) == true))) ...[
        title(t('BUS DE LA CONSOLA COMO GRUPO', 'MIXER BUS AS SUBGROUP')),
        _row([
          for (final o in s.mixOptions)
            if (o.mix >= 1 && o.mix <= 6)
              _key(
                s.mixName(o.mix),
                s.inSubgroup(_id, o.mix) == true,
                s.inSubgroup(_id, o.mix) == null ? null : () => s.toggleSubgroup(_id, o.mix),
                color: Skin.x18Color(6),
              ),
        ]),
        for (final o in s.mixOptions)
          if (s.inSubgroup(_id, o.mix) == true) ..._subgroupNotes(o.mix),
      ],
      if (MediaQuery.sizeOf(context).width >= 700)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [column(dca), const SizedBox(width: 12), column(mute)],
        )
      else ...[
        ...dca,
        ...mute,
      ],
    ];
  }

  /// Los dos olvidos típicos al armar un subgrupo.
  List<Widget> _subgroupNotes(int mix) {
    final bus = s.mixName(mix);
    final busToLr = s.params.integer('${stripBase('bus$mix')}/mix/lr');
    return [
      for (final text in [
        if (busToLr == 0) t('$bus no sale al LR. Se prende en el detalle de $bus, pestaña CANAL.', '$bus is not sent to LR. Turn it on in $bus, CHANNEL tab.'),
        if (busToLr == 1 && _int('mix/lr') == 1)
          t('Suena doble: va por $bus y también directo. Apagá A MAIN LR en este canal.', 'Doubled signal: it goes through $bus and also direct. Turn MAIN LR off on this channel.'),
      ])
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(text, style: Skin.label.copyWith(fontSize: 13, color: Skin.onPanel(Skin.amber))),
        ),
    ];
  }

  Future<void> _rename() async {
    final name = await _askText(
      t('Nombre del canal', 'Channel name'),
      t('Hasta 12 letras, sin acentos', 'Up to 12 characters, no accents'),
      initial: s.params.text(nameAddress(_id)) ?? '',
    );
    if (name != null) s.renameStrip(_id, name);
  }

  // ---------- copiar, pegar y presets ----------

  void _copyMenu() {
    final parts = {
      for (final x in Section.values)
        if (x != Section.sends && sectionPaths(_id, x).isNotEmpty) x,
    };
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, refresh) {
          void paste(String what, ChannelCopy copy) {
            Navigator.of(sheet).pop();
            final r = s.pasteChannel(_id, copy, parts);
            final done = r.done.map((x) => x.label).join(', ');
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  persist: false,
                  duration: const Duration(seconds: 4),
                  content: Text(r.done.isEmpty ? t('No había nada de "$what" para pegar acá.', 'Nothing from "$what" could be pasted here.') : '$what: $done'),
                  action: r.done.isEmpty
                      ? null
                      : SnackBarAction(label: t('Deshacer', 'Undo'), onPressed: () => s.restore(r.before)),
                ),
              );
          }

          final clip = s.clipboard;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(16),
                children: [
                  Text(t('Qué partes:', 'Paste scope:')),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final x in Section.values)
                        if (sectionPaths(_id, x).isNotEmpty)
                          FilterChip(
                            label: Text(x.label),
                            selected: parts.contains(x),
                            onSelected: (on) => refresh(() => on ? parts.add(x) : parts.remove(x)),
                          ),
                    ],
                  ),
                  ListTile(
                    leading: const Icon(Icons.copy),
                    title: Text(t('Copiar ${s.stripName(_id)}', 'Copy ${s.stripName(_id)}')),
                    onTap: () {
                      s.copyChannel(_id);
                      Navigator.of(sheet).pop();
                    },
                  ),
                  ListTile(
                    enabled: clip != null,
                    leading: const Icon(Icons.paste),
                    title: Text(clip == null ? t('Pegar', 'Paste') : t('Pegar lo de ${clip.name}', 'Paste ${clip.name}')),
                    onTap: clip == null ? null : () => paste(clip.name, clip),
                  ),
                  ListTile(
                    leading: const Icon(Icons.save_outlined),
                    title: Text(t('Guardar como preset', 'Save as preset')),
                    onTap: () async {
                      Navigator.of(sheet).pop();
                      final name = await _askText(
                        t('Guardar preset', 'Save preset'),
                        t('Ej.: Voz principal', 'E.g. Lead vocal'),
                        initial: s.stripName(_id),
                      );
                      if (name != null && name.trim().isNotEmpty) {
                        s.savePreset(name.trim(), _id);
                      }
                    },
                  ),
                  if (s.presets.isNotEmpty) const Divider(),
                  for (final e in s.presets.entries)
                    ListTile(
                      leading: const Icon(Icons.tune),
                      title: Text(e.key),
                      onTap: () => paste(e.key, e.value),
                      trailing: IconButton(
                        tooltip: t('Borrar preset', 'Delete preset'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: sheet,
                            builder: (d) => AlertDialog(
                              title: Text(t('¿Borrar "${e.key}"?', 'Delete "${e.key}"?')),
                              content: Text(t('No se puede deshacer.', 'This can\'t be undone.')),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(d).pop(false),
                                  child: Text(t('Cancelar', 'Cancel')),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.of(d).pop(true),
                                  child: Text(t('Borrar', 'Delete')),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) {
                            s.deletePreset(e.key);
                            if (sheet.mounted) refresh(() {});
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Un envío del canal, con el color y el nombre de la mezcla.
class _SendStrip extends StatelessWidget {
  const _SendStrip({required this.state, required this.id, required this.mix});
  final AppState state;
  final String id;
  final int mix;

  @override
  Widget build(BuildContext context) {
    final color = Skin.x18Color(mix > 6 ? 4 : 6);
    final level = state.params.number(faderAddress(id, mix));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            height: 26,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
            child: FittedBox(
              child: Text(
                state.mixName(mix),
                style: Skin.label.copyWith(fontSize: 14, fontWeight: FontWeight.w700, color: Skin.black),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            state.inSubgroup(id, mix) == true ? 'SUB' : (level == null ? '…' : formatDb(levelToDb(level))),
            style: Skin.digits.copyWith(fontSize: 15, color: Skin.onPanel(color)),
          ),
          Expanded(
            child: ConsoleFader(
              level: level,
              color: color,
              meters: state.meters,
              meterChannels: [AppState.mixStrip(mix)],
              speed: state.slow,
              onChanged: (v) => state.setSend(id, mix, v),
              // Sin doble toque a 0 dB: ver strip_view (susto de el autor, 2026-12-19).
            ),
          ),
        ],
      ),
    );
  }
}

/// Fader angosto del EQ gráfico. Doble toque = 0 dB.
class GeqFader extends StatefulWidget {
  const GeqFader({
    super.key,
    required this.label,
    required this.value,
    required this.text,
    required this.speed,
    required this.onChanged,
    required this.onReset,
    this.color = Skin.amber,
  });
  final Color color;
  final String label;
  final double? value;
  final String text;
  final double speed;
  final ValueChanged<double> onChanged;
  final VoidCallback onReset;

  @override
  State<GeqFader> createState() => _GeqFaderState();
}

class _GeqFaderState extends State<GeqFader> {
  double _drag = 0.5;

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    Widget text(String t, Color c) => Container(
      height: 15,
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(t, style: Skin.digits.copyWith(fontSize: 11, color: c)),
      ),
    );
    return Column(
      children: [
        text(widget.text, v == null || (v - 0.5).abs() < 0.001 ? Skin.dim : widget.color),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => WheelTurn(
              onTurn: v == null
                  ? null
                  : (n) => widget.onChanged((v + n * 0.02 * widget.speed).clamp(0.0, 1.0).toDouble()),
              child: UprightDrag(
                enabled: v != null,
                onDoubleTap: widget.onReset,
                onStart: () => _drag = v!,
                onMove: (dy) {
                  _drag = (_drag - dy / (box.maxHeight - 26) * widget.speed).clamp(0.0, 1.0).toDouble();
                  widget.onChanged(_drag);
                },
                onEnd: () {},
                child: Baked(
                  child: CustomPaint(size: Size.infinite, painter: _GeqPainter(v, widget.color)),
                ),
              ),
            ),
          ),
        ),
        text(widget.label, Skin.ink),
      ],
    );
  }
}

class _GeqPainter extends CustomPainter {
  const _GeqPainter(this.value, this.color);
  final double? value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    double y(double v) => 13 + (1 - v) * (size.height - 26);
    canvas.drawLine(
      Offset(0, y(0.5)),
      Offset(size.width, y(0.5)),
      Paint()..color = Colors.white.withValues(alpha: 0.25),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(cx - 2, 6, cx + 2, size.height - 6), const Radius.circular(2)),
      Paint()..color = const Color(0xFF4A4852),
    );
    final v = value;
    if (v == null) return;
    canvas.drawRect(
      Rect.fromLTRB(cx - 1.5, math.min(y(v), y(0.5)), cx + 1.5, math.max(y(v), y(0.5))),
      Paint()..color = color,
    );
    final cap = Rect.fromCenter(center: Offset(cx, y(v)), width: math.min(size.width - 6, 26), height: 22);
    final rr = RRect.fromRectAndRadius(cap, const Radius.circular(3));
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFD5D2DC), Color(0xFF77747F), Color(0xFFB9B6C2)],
        ).createShader(cap),
    );
    canvas.drawRect(
      Rect.fromCenter(center: cap.center, width: cap.width, height: 2.5),
      Paint()..color = Skin.red,
    );
  }

  @override
  bool shouldRepaint(_GeqPainter old) => old.value != value || old.color != color;
}
