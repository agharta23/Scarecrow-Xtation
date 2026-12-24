import '../logic/lang.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'recorder_page.dart';
import 'package:flutter/services.dart';

import '../logic/about.dart';
import '../logic/app_state.dart';
import '../logic/frame_stats.dart';
import '../logic/screen_layout.dart';
import '../logic/shortcuts.dart';
import '../logic/ui_config.dart';
import '../skin/pc_helpers.dart';
import '../skin/pixel_scroll.dart';
import '../skin/skin.dart';
import '../x18/channel_params.dart';
import '../x18/strip_ids.dart';
import 'anti_larsen_screen.dart';
import 'console_screen.dart';
import 'customize_screen.dart';
import 'detail_screen.dart';
import 'devices_screen.dart';
import 'fx_screen.dart';
import 'groups_screen.dart';
import 'blocks.dart';
import 'layer_editor.dart';
import 'layout_editor.dart';
import 'param_controls.dart' show FineKey;
import 'pc_meters.dart';
import 'shortcut_bar.dart';
import 'strip_editor.dart';
import 'strip_view.dart';

/// Lo que se ve arriba de los faders en la PC (ver `_pcScreen`).
enum _Top { mixer, channel, fx, meters }

/// Pantalla principal: tiras de la capa elegida, teclas de mezcla y de capa, y
/// la barra de atajos.
class MixScreen extends StatefulWidget {
  const MixScreen({super.key, required this.state});
  final AppState state;

  @override
  State<MixScreen> createState() => _MixScreenState();
}

class _MixScreenState extends State<MixScreen> {
  Timer? _tick;
  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    s.touched.addListener(_touchedElsewhere);
    s.devices.notice.addListener(_newMaster);
    // Refresca el indicador de conexión.
    _tick = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    s.devices.notice.removeListener(_newMaster);
    _tick?.cancel();
    _calmTimer?.cancel();
    _calm.dispose();
    _scroll.dispose();
    s.touched.removeListener(_touchedElsewhere);
    _picked.dispose();
    super.dispose();
  }

  /// Otro aparato se declaró maestro: se avisa, con la vuelta atrás a mano.
  void _newMaster() {
    final text = s.devices.notice.value;
    if (text == null || !mounted) return;
    s.devices.notice.value = null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        persist: false,
        duration: const Duration(seconds: 12),
        content: Text(text),
        action: SnackBarAction(label: t('SEGUIR SIENDO YO', 'KEEP ME AS MASTER'), onPressed: () => s.devices.becomeMaster(own: true)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => UiConfig.pc
      ? ArrowKeys(onStep: _pickNext, onEnter: _enter, child: _page())
      : _page();

  Widget _page() => Scaffold(
    backgroundColor: Skin.black,
    body: SafeArea(
      child: ValueListenableBuilder<bool>(
        valueListenable: _calm,
        builder: (context, calm, child) => IgnorePointer(ignoring: calm, child: child),
        child: LayoutBuilder(
          builder: (context, box) =>
              Padding(padding: const EdgeInsets.all(4), child: _screen(box.maxWidth >= 700, box.maxWidth)),
        ),
      ),
    ),
  );

  Widget _screen(bool wide, double width) {
    // En los modos de monitoreo, siempre la pantalla de fábrica.
    final custom = s.restricted ? null : (wide ? s.config.wideLayout : s.config.narrowLayout);
    _pc = UiConfig.pc && wide && custom == null && !s.restricted;
    if (custom != null) return _blocks(custom, wide);
    if (_pc) return _pcScreen();
    return wide ? _wide(width) : _narrow();
  }

  // ---------- PC, como X AIR Edit (el autor, 2026-12-22) ----------
  // Los faders no se van nunca: abajo quedan siempre, y arriba cambia la solapa del canal elegido.

  bool _pc = false;
  _Top _top = _Top.mixer;
  DetailTab _topTab = DetailTab.eq;
  int _fxSlot = 1;

  /// Adentro de EFECTOS se puede haber pasado a otro: tocar S1 vuelve siempre al 1.
  int _fxAsked = 0;

  void _show(_Top top, [DetailTab? tab]) => setState(() {
    _top = top;
    _topTab = tab ?? _topTab;
  });

  /// Enter: del mixer a la última solapa del canal, y de vuelta. Un subgrupo se abre en su ventana.
  void _enter() {
    if (!_pc || isGroup(_picked.value)) return _opener(_picked.value)?.call();
    _show(_top == _Top.mixer ? _Top.channel : _Top.mixer);
  }

  Widget _pcScreen() => LayoutBuilder(
    builder: (context, box) {
      final others = s.config.shortcuts.any((x) => x.kind != ShortcutKind.tap);
      final full = _top == _Top.mixer;
      final work = Column(
        children: [
          _pcTabs(),
          const SizedBox(height: 3),
          if (!full) ...[
            // En una pantalla alta sobra lugar para los faders: más alto para el EQ.
            SizedBox(
              height: (box.maxHeight * (box.maxHeight > 850 ? 0.56 : 0.47)).clamp(240.0, 760.0),
              child: _pcTop(),
            ),
            const SizedBox(height: 3),
          ],
          Expanded(key: const ValueKey('tiras'), child: _strips()),
        ],
      );
      return Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (s.config.panelLeft) ...[_sidePanel(box.maxWidth), const SizedBox(width: 3)],
                Expanded(child: work),
                if (!s.config.panelLeft) ...[const SizedBox(width: 3), _sidePanel(box.maxWidth)],
              ],
            ),
          ),
          if (others) ...[
            const SizedBox(height: 3),
            MetalPanel(
              radius: 5,
              padding: const EdgeInsets.all(4),
              child: ShortcutBar(state: s, taps: false),
            ),
          ],
        ],
      );
    },
  );

  /// La solapa del canal que se ve: si la elegida no existe en esta tira (un bus no tiene puerta), el EQ.
  DetailTab _tabFor(String id) => _topTab.appliesTo(id) ? _topTab : DetailTab.eq;

  Widget _pcTop() => switch (_top) {
    _Top.fx => FxScreen(key: ValueKey(_fxAsked), state: s, slot: _fxSlot, embedded: true),
    _Top.meters => MetalPanel(
      radius: 5,
      padding: const EdgeInsets.all(8),
      child: PcMeters(state: s, onPick: _pick),
    ),
    _ => ValueListenableBuilder(
      valueListenable: s.touched,
      builder: (_, id, _) => DetailScreen(state: s, id: id, tab: _tabFor(id), embedded: true),
    ),
  };

  Widget _pcTabs() => ValueListenableBuilder(
    valueListenable: s.touched,
    builder: (_, id, _) {
      Widget key(String label, bool lit, VoidCallback? onTap, {Color? color}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1.5),
          child: ConsoleKey(
            lit: lit,
            color: color,
            dim: onTap == null,
            onTap: onTap,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          ),
        ),
      );
      const order = [
        DetailTab.setup, DetailTab.preamp, DetailTab.gate, DetailTab.insert, //
        DetailTab.eq, DetailTab.geq, DetailTab.dyn, DetailTab.sends,
      ];
      return SizedBox(
        height: 34,
        child: Row(
          children: [
            key('MIXER', _top == _Top.mixer, () => _show(_Top.mixer)),
            for (final tab in order)
              if (tab != DetailTab.geq || tab.appliesTo(id))
                key(
                  tab == DetailTab.geq ? t('EQ GRÁFICO', 'GRAPHIC EQ') : tab.label,
                  _top == _Top.channel && _tabFor(id) == tab,
                  tab.appliesTo(id) ? () => _show(_Top.channel, tab) : null,
                ),
            key(t('EFECTOS', 'FX'), _top == _Top.fx, () => _show(_Top.fx), color: Skin.x18Color(4)),
            key(t('MEDIDORES', 'METERS'), _top == _Top.meters, () => _show(_Top.meters), color: Skin.green),
          ],
        ),
      );
    },
  );

  /// La pantalla armada con EDITAR PANTALLA: cada bloque en sus casillas.
  Widget _blocks(ScreenLayout layout, bool wide) => LayoutBuilder(
    builder: (context, box) {
      const gap = 3.0;
      final cw = (box.maxWidth + gap) / layout.cols;
      final ch = (box.maxHeight + gap) / layout.rows;
      return Stack(
        children: [
          for (final b in layout.blocks)
            Positioned(
              key: ValueKey(b.kind),
              left: b.x * cw,
              top: b.y * ch,
              width: b.w * cw - gap,
              height: b.h * ch - gap,
              child: _blockBody(b.kind, wide, b.w * cw - gap, b.h * ch - gap),
            ),
        ],
      );
    },
  );

  Widget _blockBody(BlockKind k, bool wide, double width, double height) => switch (k) {
    BlockKind.mixer => _strips(),
    // Alto y angosto: las dos columnas de teclas. Bajo y ancho: las filas de la pantalla parada.
    BlockKind.keys => height > width ? _sidePanel(width, exact: true) : _topPanel(),
    BlockKind.eq => TouchedBlock(state: s, eq: true),
    BlockKind.rta => TouchedBlock(state: s, eq: false),
    BlockKind.shortcuts => MetalPanel(
      radius: 5,
      padding: const EdgeInsets.all(4),
      child: ShortcutBar(state: s, taps: !wide),
    ),
    BlockKind.mixes => _keyGrid(_mixKeys()),
    BlockKind.layers => _keyGrid(_layerKeys()),
    BlockKind.controls => _keyGrid([
      if (_shows(PanelKey.fine)) _fineKey(),
      if (_shows(PanelKey.mutes)) _mutesKey(),
      if (_shows(PanelKey.count)) _countKey(),
      if (_shows(PanelKey.groups)) _groupsKey(),
      if (_shows(PanelKey.effects)) _effectsKey(),
      if (s.access != AccessMode.personal)
        for (final t in s.config.shortcuts)
          if (t.kind == ShortcutKind.tap)
            ListenableBuilder(
              listenable: s,
              builder: (_, __) => TapButton(key: ValueKey(t.id), state: s, shortcut: t),
            ),
    ]),
    BlockKind.menu => MetalPanel(radius: 5, padding: const EdgeInsets.all(4), child: _statusRow()),
    BlockKind.dyn => DynBlock(state: s),
    BlockKind.tap => MetalPanel(
      radius: 5,
      padding: const EdgeInsets.all(4),
      child: switch (s.config.shortcuts.where((x) => x.kind == ShortcutKind.tap).firstOrNull) {
        final t? => TapButton(key: ValueKey(t.id), state: s, shortcut: t),
        null => Center(child: Text(t('Sin TAP: agregalo en Personalizar → BOTONES.', 'No TAP: add it in Customize → SHORTCUTS.'), style: Skin.label)),
      },
    ),
  };

  // Las teclas de la derecha, armadas: se reusan mientras nada de eso cambie, para que
  // mover un fader no las rearme.
  Widget? _panel;
  Object? _panelFor;
  final Map<String, Object?> _panelLog = {};

  Widget _sidePanel(double width, {bool exact = false}) {
    final now = (s.revision, s.client.isAlive, s.console, width, exact, _pc);
    if (_panel != null && _panelFor == now && s.params.unchanged(_panelLog)) return _panel!;
    _panelFor = now;
    _panelLog.clear();
    final panel = s.params.tracked(_panelLog, () => _buildPanel(width, exact: exact));
    _panel = panel;
    return panel;
  }

  // ---------- tablet o celular acostado ----------

  Widget _wide(double width) {
    // Los botones mudan o cambian cosas para todos: en los modos de monitoreo no van.
    final others = !s.restricted && s.config.shortcuts.any((x) => x.kind != ShortcutKind.tap);
    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (s.config.panelLeft) ...[_sidePanel(width), const SizedBox(width: 3)],
              Expanded(child: _strips()),
              if (!s.config.panelLeft) ...[const SizedBox(width: 3), _sidePanel(width)],
            ],
          ),
        ),
        if (others) ...[
          const SizedBox(height: 3),
          MetalPanel(
            radius: 5,
            padding: const EdgeInsets.all(4),
            child: ShortcutBar(state: s, taps: false),
          ),
        ],
      ],
    );
  }

  Widget _buildPanel(double width, {bool exact = false}) {
    // [exact]: el panel ocupa todo [width] (un bloque de EDITAR PANTALLA).
    final keyWidth = exact
        ? (width - 12) / 2
        : (width * 0.085).clamp(78.0, 110.0) * const [0.75, 1.0, 1.3][s.config.keySize];
    final taps = [
      if (s.access != AccessMode.personal)
        for (final x in s.config.shortcuts)
          if (x.kind == ShortcutKind.tap) x,
    ];
    return MetalPanel(
      radius: 5,
      padding: const EdgeInsets.all(4),
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: keyWidth,
                  child: _column([
                    if (_shows(PanelKey.fine)) _fineKey(),
                    if (_shows(PanelKey.mutes)) _mutesKey(),
                    ..._mixKeys(),
                  ]),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: keyWidth,
                  child: _column(
                    [
                      _statusRow(),
                      if (_shows(PanelKey.count)) _countKey(),
                      if (_shows(PanelKey.groups)) _groupsKey(),
                      ..._layerKeys(),
                    ],
                    pinned: [
                      if (_records) _recordKey(),
                      if (_pc) ...[
                        for (final (label, tab) in [
                          (t('ESCENAS', 'SCENES'), ConsoleTab.scenes),
                          (t('RUTEO', 'ROUTING'), ConsoleTab.routing),
                        ])
                          ConsoleKey(
                            lit: false,
                            onTap: () => _open(ConsoleScreen(state: s, tab: tab)),
                            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                          ),
                      ] else if (_shows(PanelKey.effects))
                        _effectsKey(),
                      for (final t in taps)
                        ListenableBuilder(
                          listenable: s,
                          builder: (_, __) => TapButton(key: ValueKey(t.id), state: s, shortcut: t),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Teclas sueltas de un bloque de EDITAR PANTALLA: en filas y columnas, según la forma del bloque.
  Widget _keyGrid(List<Widget> keys) => MetalPanel(
    radius: 5,
    padding: const EdgeInsets.all(4),
    child: LayoutBuilder(
      builder: (context, box) {
        final n = keys.length;
        if (n == 0) return const SizedBox.shrink();
        var cols = 1, err = double.infinity;
        for (var c = 1; c <= n; c++) {
          final rows = (n / c).ceil();
          // La tecla ideal es unas 2,4 veces más ancha que alta.
          final e = (math.log(box.maxWidth / c / (box.maxHeight / rows) / 2.4)).abs();
          if (e < err) (cols, err) = (c, e);
        }
        final rows = (n / cols).ceil();
        return Column(
          children: [
            for (var r = 0; r < rows; r++)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < cols; c++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(1.5),
                          child: r * cols + c < n ? keys[r * cols + c] : const SizedBox(),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );

  /// Teclas repartidas a lo alto; si son muchas, se achican, y al final se desliza.
  /// Las de [pinned] (el TAP) van abajo y no se van nunca de la pantalla.
  Widget _column(List<Widget> keys, {List<Widget> pinned = const []}) => LayoutBuilder(
    builder: (context, box) {
      final h = (box.maxHeight / (keys.length + pinned.length)).clamp(30.0, 72.0);
      Widget spaced(Widget k) => Padding(padding: const EdgeInsets.symmetric(vertical: 1.5), child: k);
      return Column(
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemExtent: h,
              children: [for (final k in keys) spaced(k)],
            ),
          ),
          for (final k in pinned) SizedBox(height: h, child: spaced(k)),
        ],
      );
    },
  );

  // ---------- celular parado ----------

  Widget _topPanel() => MetalPanel(
    radius: 5,
    padding: const EdgeInsets.all(5),
    child: Column(
      children: [
        SizedBox(
          height: 38,
          child: Row(
            children: [
              Expanded(child: _statusRow()),
              if (_shows(PanelKey.fine)) SizedBox(width: 60, child: _fineKey()),
              const SizedBox(width: 4),
              if (_shows(PanelKey.mutes)) SizedBox(width: 64, child: _mutesKey()),
              const SizedBox(width: 4),
              if (_shows(PanelKey.groups)) SizedBox(width: 70, child: _groupsKey()),
              const SizedBox(width: 4),
              if (_shows(PanelKey.effects)) SizedBox(width: _records ? 64 : 84, child: _effectsKey()),
              if (_records) ...[const SizedBox(width: 4), SizedBox(width: 60, child: _recordKey())],
            ],
          ),
        ),
        const SizedBox(height: 4),
        _row(_mixKeys()),
        const SizedBox(height: 4),
        _row(_layerKeys()),
      ],
    ),
  );

  Widget _narrow() => Column(
    children: [
      _topPanel(),
      const SizedBox(height: 3),
      Expanded(child: _strips()),
      if (!s.restricted) ...[
        const SizedBox(height: 3),
        MetalPanel(
          radius: 5,
          padding: const EdgeInsets.all(5),
          child: ShortcutBar(state: s),
        ),
      ],
    ],
  );

  Widget _row(List<Widget> keys) => SizedBox(
    height: 38,
    child: LayoutBuilder(
      builder: (context, box) => ListView(
        scrollDirection: Axis.horizontal,
        itemExtent: (box.maxWidth / keys.length).clamp(74.0, 160.0),
        children: [
          for (final k in keys) Padding(padding: const EdgeInsets.symmetric(horizontal: 1.5), child: k),
        ],
      ),
    ),
  );

  // ---------- piezas ----------

  Widget _strips() {
    final layer = s.layer;
    if (layer.strips.isEmpty) {
      return Center(
        child: SizedBox(
          width: 220,
          height: 56,
          child: ConsoleKey(
            lit: true,
            onTap: () => _editLayer(layer),
            child: Text(t('AGREGAR TIRAS A ESTA CAPA', 'ADD STRIPS TO THIS LAYER')),
          ),
        ),
      );
    }
    final bare = _pc && _top != _Top.mixer;
    final strips = LayoutBuilder(
      builder: (context, box) {
        final shown = s.shown;
        final ids = [for (final x in shown) x.id];
        final n = shown.length;
        final wanted = s.stripsWanted;
        // Automático: las que entren cómodas, siempre una cantidad entera, para que ninguna quede cortada.
        // No depende de cuántas hay: al cerrar subgrupos se afinaban para entrar todas (el autor, 2026-12-23).
        final auto = (box.maxWidth / (box.maxWidth > 600 ? 38 : 60)).floor();
        final visible = math.min(wanted == 0 ? auto : wanted, n).clamp(1, 40);
        final master = n > 1 && (ids.last == 'lr' || ids.last == AppState.mixStrip(s.mix));
        // El master, un poco más ancho que los demás.
        const extra = 0.3;
        // En píxeles enteros, así todas las tiras caen parejas y no se montan al deslizar.
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final width =
            ((box.maxWidth / (master ? visible + extra : visible)).clamp(32.0, 120.0) * ratio)
                .floorToDouble() /
            ratio;
        // El master queda fijo a la derecha: deslizando los demás, siempre está a mano.
        final moving = master ? n - 1 : n;
        final room = master ? math.max(1, visible - 1) : visible;
        final listWidth = width * math.min(moving, room);
        // Los pocos píxeles que sobran se los queda el master.
        final left = box.maxWidth - listWidth;
        final masterWidth = math.min(left, width * (1 + extra) + n / ratio + 1);
        final foot = s.config.grips && !s.gainMode;
        _stripWidth = width;
        // El último canal tocado lo muestran los bloques EQ GRANDE y ESPECTRO.
        Widget strip(int i, {bool fixed = false}) => Listener(
          onPointerDown: (_) => _pick(ids[i]),
          child: _marked(ids[i], StripView(
            state: s,
            id: ids[i],
            layer: ids,
            foot: foot,
            bare: bare,
            dragIndex: fixed ? null : i,
            group: shown[i].group,
            onMixer: isGroup(ids[i]) && s.layerHasChannels ? () => _takeOut(ids[i]) : null,
            onOpenAt: _openerAt(ids[i]),
            onOpen: _opener(ids[i]),
            onHold: _editor(ids[i]),
          )),
        );
        final row = Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: listWidth,
              child: Listener(
                onPointerDown: (e) {
                  _touch = e.position;
                  _travel = 0;
                },
                onPointerMove: (e) => _travel = math.max(_travel, (e.position - _touch).distance),
                child: ScrollConfiguration(
                  behavior: const PlainScroll(),
                  child: ReorderableListView.builder(
                    scrollController: _scroll..ratio = ratio,
                    // Las tiras de los costados ya están armadas cuando aparecen.
                    scrollCacheExtent: ScrollCacheExtent.pixels(box.maxWidth),
                    key: PageStorageKey((layer.id, s.gainMode)),
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: false,
                    itemExtent: width,
                    itemCount: moving,
                    onReorderStart: (i) {
                      _lifted = i;
                      HapticFeedback.mediumImpact();
                    },
                    onReorderEnd: (_) => _dropped(shown),
                    onReorderItem: s.moveShown,
                    proxyDecorator: (child, _, __) => Material(
                      color: Colors.transparent,
                      shadowColor: Skin.accent,
                      elevation: 12,
                      child: child,
                    ),
                    itemBuilder: (_, i) =>
                        KeyedSubtree(key: ValueKey((ids[i], shown[i].at, shown[i].group)), child: strip(i)),
                  ),
                ),
              ),
            ),
            if (master) SizedBox(width: masterWidth, child: strip(n - 1, fixed: true)),
          ],
        );
        if (!UiConfig.pc || moving <= room) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: row),
            const SizedBox(height: 3),
            SizedBox(
              height: SideGrip.height,
              child: SideGrip(controller: _scroll, view: listWidth, total: width * moving),
            ),
          ],
        );
      },
    );
    final name = s.console?.name ?? '';
    return Column(
      children: [
        _TopBar(
          led: _ledColor,
          name: s.isDemo
              ? 'DEMO'
              : (s.client.isAlive ? (name.isEmpty ? 'X18' : name.toUpperCase()) : t('RECONECTANDO…', 'RECONNECTING…')),
          closed: s.config.fadersOnly,
          onTap: s.restricted || s.gainMode || bare
              ? null
              : () {
                  s.config.fadersOnly = !s.config.fadersOnly;
                  s.saveConfig();
                },
        ),
        const SizedBox(height: 2),
        Expanded(child: strips),
      ],
    );
  }

  /// Lo que cambia algo para todos no está en los modos de monitoreo.
  bool _shows(PanelKey k) =>
      !s.config.hiddenKeys.contains(k) &&
      !(s.restricted && const {PanelKey.gain, PanelKey.effects, PanelKey.mutes}.contains(k));

  /// Las consolas que graban en un pendrive: la tecla va a la vista, y se prende en rojo mientras graba.
  bool get _records => !ConsoleModel.current.usb && !s.restricted;

  Widget _recordKey() => ListenableBuilder(
    listenable: s,
    builder: (_, __) => ConsoleKey(
      lit: isRecording(s),
      color: Skin.red,
      onTap: () => _open(ConsoleScreen(state: s, tab: ConsoleTab.recorder)),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('GRABAR', 'REC'))),
    ),
  );

  Widget _effectsKey() => ConsoleKey(
    lit: false,
    onTap: () => _open(FxScreen(state: s)),
    child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('EFECTOS', 'FX'))),
  );

  /// Tocar: todos los subgrupos a la vista o ninguno. Apretado: elegir cuáles.
  Widget _groupsKey() => s.restricted
      ? _easyKey()
      : ConsoleKey(
          lit: s.config.showGroups && s.config.groups.any((g) => g.inMixer && g.channels.isNotEmpty),
          color: const Color(0xFF8FE3FF),
          // Todos vacíos: no hay nada para mostrar, se abre la ventana donde se arman.
          onTap: s.config.groups.every((g) => g.channels.isEmpty) ? _pickGroups : s.toggleShowGroups,
          onLongPress: _pickGroups,
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('GRUPOS', 'GROUPS'))),
        );

  /// En monitoreo personal o custom: MODO FÁCIL (solo subgrupos) o VER TODO.
  Widget _easyKey() => ConsoleKey(
    lit: s.easy,
    color: const Color(0xFF8FE3FF),
    onTap: s.toggleEasy,
    child: FittedBox(fit: BoxFit.scaleDown, child: Text(s.easy ? t('FÁCIL', 'EASY') : t('VER TODO', 'SHOW ALL'))),
  );

  void _pickGroups() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => ListenableBuilder(
      listenable: s,
      builder: (sheet, _) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t('Subgrupos a la vista en el mixer', 'Subgroups shown in the mixer')),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in s.config.groups)
                    SizedBox(
                      width: 150,
                      height: 52,
                      child: ConsoleKey(
                        lit: s.groupInMixer(groupStrip(g.id)),
                        color: Skin.x18Color(s.stripColor(groupStrip(g.id))),
                        onTap: () => s.toggleInMixer(groupStrip(g.id)),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text(g.name)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(t('El fader del subgrupo va', 'Subgroup fader goes')),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final last in [false, true]) ...[
                    SizedBox(
                      width: 190,
                      height: 48,
                      child: ConsoleKey(
                        lit: s.config.groupLast == last,
                        onTap: () => s.setGroupLast(last),
                        child: Text(last ? t('DESPUÉS DE SUS CANALES', 'AFTER ITS CHANNELS') : t('ANTES DE SUS CANALES', 'BEFORE ITS CHANNELS')),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: s.sortChannels,
                icon: const Icon(Icons.format_list_numbered),
                label: Text(t('Ordenar los canales del 1 al 18', 'Sort channels 1 to 18')),
              ),
              TextButton.icon(
                onPressed: () {
                  Navigator.of(sheet).pop();
                  _open(GroupsScreen(state: s));
                },
                icon: const Icon(Icons.edit_outlined),
                label: Text(t('Editar subgrupos', 'Edit subgroups')),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// Sacar un subgrupo del mixer desde su ojito, con vuelta atrás por si fue sin querer.
  void _takeOut(String id) {
    s.toggleInMixer(id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // Con un botón adentro, Flutter lo deja para siempre si no se le dice que se vaya.
          persist: false,
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          width: 340,
          content: Text(t('${s.stripName(id)} fuera del mixer', '${s.stripName(id)} hidden from the mixer')),
          action: SnackBarAction(
            label: t('Deshacer', 'Undo'),
            onPressed: () {
              if (!s.groupInMixer(id)) s.toggleInMixer(id);
            },
          ),
        ),
      );
  }

  // Un toque lento sobre el botón de un subgrupo ya cuenta como agarrarlo. Si se suelta sin
  // haberlo movido, vale como toque.
  Offset _touch = Offset.zero;
  final _scroll = PixelScrollController(1);

  /// La tira elegida con el mouse o con las flechas del teclado (en la PC se ve marcada).
  final _picked = ValueNotifier<String>('');
  double _stripWidth = 0;

  void _touchedElsewhere() => _picked.value = s.touched.value;

  void _pick(String id) {
    // Los subgrupos no tienen EQ ni espectro: los bloques y las otras pantallas se quedan en el último canal.
    if (hasDetail(id) || id == 'lr') s.touched.value = id;
    _picked.value = id;
  }

  /// Pasa a la tira de al lado y, si no se ve, desliza hasta ella.
  void _pickNext(int step) {
    final ids = [for (final x in s.shown) x.id];
    var i = ids.indexOf(_picked.value);
    do {
      i = i < 0 ? 0 : i + step;
    } while (i >= 0 && i < ids.length && ids[i] == kBlank);
    if (i < 0 || i >= ids.length) return;
    _pick(ids[i]);
    if (_scroll.positions.isEmpty) return;
    final p = _scroll.positions.last;
    final left = i * _stripWidth;
    final right = left + _stripWidth;
    final to = left < p.pixels
        ? left
        : right > p.pixels + p.viewportDimension
        ? right - p.viewportDimension
        : p.pixels;
    if (to != p.pixels) p.jumpTo(to.clamp(0.0, p.maxScrollExtent));
  }

  /// En la PC, además: botón derecho = nombre, color y subgrupo (como X AIR Edit).
  Widget _marked(String id, Widget strip) => !UiConfig.pc
      ? strip
      : GestureDetector(
          onSecondaryTap: _editor(id),
          child: Stack(
          fit: StackFit.expand,
          children: [
            strip,
            IgnorePointer(
              child: ValueListenableBuilder(
                valueListenable: _picked,
                builder: (_, picked, _) => picked != id
                    ? const SizedBox.shrink()
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: Skin.accent, width: 2),
                        ),
                      ),
              ),
            ),
          ],
        ));
  double _travel = 0;
  int _lifted = -1;

  void _dropped(List<Shown> shown) {
    final i = _lifted;
    _lifted = -1;
    if (_travel > 12 || i < 0 || i >= shown.length || !isGroup(shown[i].id)) return;
    s.toggleOpen(shown[i].id);
  }

  Widget _fineKey() => FineKey(state: s);

  /// Cuántas tiras se ven.
  Widget _countKey() {
    final n = s.stripsWanted;
    return ConsoleKey(
      lit: false,
      onTap: _pickCount,
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(n == 0 ? t('VER: AUTO', 'VIEW: AUTO') : t('VER: $n', 'VIEW: $n'))),
    );
  }

  void _pickCount() => showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('Canales a la vista', 'Channels on screen')),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final n in const [0, 4, 6, 8, 10, 12, 14, 16, 18, 20])
                  ChoiceChip(
                    label: Text(n == 0 ? t('Automático', 'Auto') : '$n'),
                    selected: s.stripsWanted == n,
                    onSelected: (_) {
                      s.setStripsWanted(n);
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(t('Si no entran todos, deslizá la consola hacia los costados.', 'If they don\'t all fit, swipe the mixer sideways.')),
          ],
        ),
      ),
    ),
  );

  Widget _mutesKey() => ConsoleKey(
    lit: s.mutesEnabled,
    color: Skin.red,
    onTap: s.toggleMutesEnabled,
    child: const Text('MUTE'),
  );

  List<Widget> _mixKeys() => [
    for (final o in s.visibleMixes)
      _SideKey(
        label: s.mixName(o.mix),
        color: o.mix == 0 ? Skin.red : (o.mix > 6 ? Skin.x18Color(4) : Skin.x18Color(6)),
        lit: o.mix == s.mix && !s.gainMode,
        onTap: () => s.tapMix(o.mix),
        onLongPress: s.restricted ? null : () => showStripEditor(context, s, AppState.mixStrip(o.mix)),
      ),
    if (_shows(PanelKey.gain)) _SideKey(label: 'GAIN', color: Skin.red, lit: s.gainMode, onTap: s.toggleGain),
  ];

  List<Widget> _layerKeys() => [
    for (final l in s.visibleLayers)
      _SideKey(
        label: l.name,
        color: Skin.x18Color(l.color),
        lit: l.id == s.layer.id,
        onTap: () => s.selectLayer(l.id),
        onLongPress: () => _editLayer(l),
      ),
  ];

  Widget _statusRow() => Row(
    children: [
      Expanded(
        child: Skin.style.logoDisc
            // En chapa clara el logo lila se perdía (el autor): va sobre un círculo oscuro.
            ? Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF1B1C20),
                      border: Border.fromBorderSide(BorderSide(color: Color(0xFF6E7076), width: 1.5)),
                      boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 1))],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Image.asset(
                        'assets/logo_header.png',
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                ),
              )
            : Image.asset('assets/logo_header.png', fit: BoxFit.contain, filterQuality: FilterQuality.medium),
      ),
      SizedBox(width: 32, child: _menu()),
    ],
  );

  Color get _ledColor => s.isDemo ? Skin.amber : (s.client.isAlive ? Skin.green : Skin.red);

  /// A qué está conectada, con el detalle para el menú.
  String get _connection {
    final c = s.console;
    if (s.isDemo) return t('DEMO, sin consola', 'DEMO, offline');
    final where = [
      if (c != null && c.name.isNotEmpty) c.name,
      if (c != null && c.model.isNotEmpty) c.model,
      if (c != null) c.ip,
      if (c != null && c.version.isNotEmpty) t('versión ${c.version}', 'firmware ${c.version}'),
    ].join(' · ');
    return s.client.isAlive ? t('Conectada a $where', 'Connected to $where') : t('Reconectando con $where…', 'Reconnecting to $where…');
  }

  Widget _menu() => PopupMenuButton<VoidCallback>(
    tooltip: t('Menú', 'Menu'),
    iconColor: Skin.style.panelInk,
    padding: EdgeInsets.zero,
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      PopupMenuItem(
        enabled: false,
        child: Row(
          children: [
            Led(color: _ledColor, on: true),
            const SizedBox(width: 10),
            Flexible(
              child: Text(_connection, style: const TextStyle(fontSize: 14, color: Skin.ink)),
            ),
          ],
        ),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: () => _open(CustomizeScreen(state: s)),
        child: Text(t('Personalizar', 'Customize')),
      ),
      if (!s.restricted)
        PopupMenuItem(value: _editScreen, child: Text(t('Editar pantalla (mover bloques)', 'Edit layout (move blocks)'))),
      if (!s.restricted) ...[
        PopupMenuItem(
          value: () => _open(FxScreen(state: s)),
          child: Text(t('Efectos', 'Effects')),
        ),
        PopupMenuItem(
          value: () => _open(AntiLarsenScreen(state: s)),
          child: Text(tr('Anti-larsen${s.antiLarsen.running ? ' (ON)' : ''}',
              'Antilarsen${s.antiLarsen.running ? ' (ON)' : ''}', 'Anti-feedback${s.antiLarsen.running ? ' (ON)' : ''}')),
        ),
        PopupMenuItem(
          value: () => _open(ConsoleScreen(state: s)),
          child: Text(t('Escenas, links y ruteo', 'Scenes, links & routing')),
        ),
        if (_records)
          PopupMenuItem(
            value: () => _open(ConsoleScreen(state: s, tab: ConsoleTab.recorder)),
            child: Text(t('Grabar en el pendrive', 'USB recorder')),
          ),
        PopupMenuItem(value: () => addShortcut(context, s), child: Text(t('Agregar un botón', 'Add a button'))),
      ],
      PopupMenuItem(value: _pickCount, child: Text(t('Canales a la vista', 'Channels on screen'))),
      PopupMenuItem(
        value: () => _open(GroupsScreen(state: s)),
        child: Text(t('Editar subgrupos', 'Edit subgroups')),
      ),
      PopupMenuItem(
        value: () => _open(DevicesScreen(state: s)),
        child: Text(t('Aparatos y maestro', 'Devices & master')),
      ),
      if (!s.isDemo) PopupMenuItem(value: _beScreen, child: Text(t('Usar como pantalla de…', 'Use as display of…'))),
      PopupMenuItem(value: s.leaveMode, child: Text(t('Cambiar de modo', 'Change mode'))),
      PopupMenuItem(
        value: () => s.setLanguage(const {'es': 'en', 'en': 'fr', 'fr': 'es'}[Lang.code] ?? 'es'),
        child: Text(t('Idioma: español → English', 'Language: English → français')),
      ),
      PopupMenuItem(value: () => showAbout(context), child: Text(t('Acerca de Scarecrow Xtation', 'About Scarecrow Xtation'))),
      PopupMenuItem(value: s.disconnect, child: Text(t('Desconectar', 'Disconnect'))),
      PopupMenuItem(
        enabled: false,
        child: Text(t('Fluidez: ${FrameStats.summary}', 'Performance: ${FrameStats.summary}'), style: const TextStyle(fontSize: 12)),
      ),
    ],
  );

  void _beScreen() => _open(
    Builder(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(t('Usar como pantalla de…', 'Use as display of…'))),
        body: Padding(
          padding: const EdgeInsets.all(12),
          child: PickPeer(state: s, onPicked: () => Navigator.of(context).pop()),
        ),
      ),
    ),
  );

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)).then((_) => _settle());

  /// Al volver de otra pantalla, el mixer no acepta toques por un momento. el autor (2026-12-20): cambió la skin,
  /// tocó VOLVER y, como tardó, tocó otra vez: ese segundo toque cayó en la tira del Bajo y le abrió el EQ.
  final _calm = ValueNotifier(false);
  Timer? _calmTimer;
  void _settle() {
    if (!mounted) return;
    _calm.value = true;
    _calmTimer?.cancel();
    _calmTimer = Timer(const Duration(milliseconds: 700), () => _calm.value = false);
  }

  Future<void> _editScreen() async {
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final note = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => LayoutEditor(state: s, wide: wide),
      ),
    );
    if (!mounted) return;
    _settle();
    setState(() {});
    if (note != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(note), duration: const Duration(seconds: 3)));
    }
  }

  void _editLayer(Layer l) => _open(LayerEditor(state: s, layerId: l.id));

  /// Qué abre el nombre de la tira: el grupo, el detalle, o nada.
  VoidCallback? _opener(String id) {
    if (id == kBlank) return null;
    if (isGroup(id)) return () => _openGroup(id);
    if (s.restricted) return null;
    if (_pc) {
      // Un clic en el nombre solo elige: lo de arriba pasa a ese canal.
      return id.startsWith('fxs')
          ? () => setState(() {
              _top = _Top.fx;
              _fxSlot = int.parse(id.substring(3));
              _fxAsked++;
            })
          : () => _pick(id);
    }
    if (id.startsWith('fxs')) {
      return () => _open(FxScreen(state: s, slot: int.parse(id.substring(3))));
    }
    return hasDetail(id) ? () => _open(DetailScreen(state: s, id: id)) : null;
  }

  /// Qué abre tocar la puerta, el EQ o el compresor de la tira.
  ValueChanged<DetailTab>? _openerAt(String id) =>
      id == kBlank || isGroup(id) || s.restricted || !hasDetail(id)
      ? null
      : (tab) {
          if (!_pc) return _open(DetailScreen(state: s, id: id, tab: tab));
          _pick(id);
          _show(_Top.channel, tab);
        };

  /// Dejar apretado el nombre: cambiarle nombre, color y subgrupo.
  VoidCallback? _editor(String id) =>
      id == kBlank || (s.restricted && !isGroup(id)) ? null : () => showStripEditor(context, s, id);

  /// Los canales de un grupo, por si hay que retocar uno.
  /// Ventana con los canales de un subgrupo. La cruz de arriba de cada uno lo saca (pedido de el autor, 2026-12-23),
  /// salvo en monitoreo o si los arma otro aparato.
  void _openGroup(String id) {
    List<Group>? before;
    var out = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Skin.black,
      builder: (context) => ListenableBuilder(
        listenable: s,
        builder: (context, _) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.7,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.stripName(id).toUpperCase(),
                          style: Skin.label.copyWith(fontSize: 18),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (before case final old?)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: SizedBox(
                            width: 150,
                            height: 40,
                            child: ConsoleKey(
                              lit: false,
                              onTap: () {
                                before = null;
                                s.setGroups(old);
                              },
                              child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('DEVOLVER $out', 'PUT $out BACK'))),
                            ),
                          ),
                        ),
                      SizedBox(
                        width: 130,
                        height: 40,
                        child: ConsoleKey(
                          lit: false,
                          onTap: () => Navigator.of(context).pop(),
                          child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('CERRAR', 'CLOSE'))),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Center(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        shrinkWrap: true,
                        // Más anchas en el modo fácil: es lo que tocan los músicos.
                        itemExtent:
                            ((MediaQuery.sizeOf(context).width - 12) /
                                    s.meterChannels(id).length.clamp(1, 99))
                                .clamp(64.0, s.easyMode ? 96.0 : 76.0),
                        children: [
                          for (final ch in s.meterChannels(id))
                            Column(
                              key: ValueKey(ch),
                              children: [
                                if (!s.restricted && !s.devices.locked)
                                  Tooltip(
                                    message: t('Sacar ${s.stripName(ch)} del subgrupo', 'Remove ${s.stripName(ch)} from the subgroup'),
                                    child: InkWell(
                                      onTap: () {
                                        before = s.config.groups;
                                        out = s.stripName(ch);
                                        s.toggleGroupMember(groupIdOf(id), ch);
                                      },
                                      child: const SizedBox(
                                        height: 34,
                                        width: double.infinity,
                                        child: Icon(Icons.close, size: 20, color: Skin.red),
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: StripView(
                                    state: s,
                                    id: ch,
                                    layer: s.meterChannels(id),
                                    onOpenAt: _openerAt(ch),
                                    onOpen: _opener(ch),
                                    onHold: _editor(ch),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La tirita de arriba: esconde o muestra lo que va encima de los faders.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.led, required this.name, required this.closed, required this.onTap});
  final Color led;
  final String name;
  final bool closed;

  /// null = no hay nada para plegar.
  final VoidCallback? onTap;

  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      height: 18,
      decoration: BoxDecoration(
        color: const Color(0xFF1B1A20),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFF3A3841)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 6),
          Led(color: led, on: true),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Skin.label.copyWith(fontSize: 13, height: 1, color: led == Skin.green ? Skin.ink : led),
            ),
          ),
          if (onTap != null) ...[
            Icon(closed ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, size: 18, color: Skin.ink),
            const SizedBox(width: 4),
            Text(
              closed ? t('VER GANANCIA, PUERTA, EQ Y COMPRESOR', 'SHOW GAIN, GATE, EQ & COMP') : t('SOLO FADERS', 'FADERS ONLY'),
              style: Skin.label.copyWith(fontSize: 11, height: 1, color: Skin.dim),
            ),
          ],
          const Spacer(),
        ],
      ),
    ),
  );
}

/// Tecla lateral con su franja de color; encendida cuando está elegida.
class _SideKey extends StatelessWidget {
  const _SideKey({
    required this.label,
    required this.color,
    required this.lit,
    required this.onTap,
    this.onLongPress,
  });
  final String label;
  final Color color;
  final bool lit;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: ConsoleKey(
          lit: lit,
          color: color,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: const TextStyle(fontSize: 14)),
            ),
          ),
        ),
      ),
      if (!lit)
        Positioned(
          left: 5,
          top: 6,
          bottom: 6,
          child: IgnorePointer(
            child: Container(
              width: 5,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
            ),
          ),
        ),
    ],
  );
}
