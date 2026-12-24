import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/look.dart';
import '../logic/shortcuts.dart';
import '../logic/ui_config.dart';
import '../skin/skin.dart';
import 'devices_screen.dart';
import 'layer_editor.dart';
import 'shortcut_bar.dart';
import 'strip_editor.dart';

/// Todo lo personalizable: capas, tira, mezclas, botones y configuraciones guardadas.
class CustomizeScreen extends StatelessWidget {
  const CustomizeScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => DefaultTabController(
      length: 7,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t('Personalizar', 'Customize')),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: t('CAPAS', 'LAYERS')),
              Tab(text: t('TIRA', 'STRIP')),
              Tab(text: t('ASPECTO', 'LOOK')),
              Tab(text: t('TECLAS', 'BUTTONS')),
              Tab(text: t('MEZCLAS', 'MIXES')),
              Tab(text: t('BOTONES', 'SHORTCUTS')),
              Tab(text: t('GUARDADAS', 'PRESETS')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _layers(context),
            _strip(),
            _look(),
            _keys(),
            _mixes(),
            _buttons(context),
            _setups(context),
          ],
        ),
      ),
    ),
  );

  static Widget _handle(int i) =>
      ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle));

  static List<T> _moved<T>(List<T> list, int from, int to) {
    final out = [...list];
    out.insert(to, out.removeAt(from));
    return out;
  }

  Widget _bigButton(String label, VoidCallback onTap) => Padding(
    key: ValueKey(label),
    padding: const EdgeInsets.all(16),
    child: SizedBox(
      height: 50,
      child: ConsoleKey(lit: true, onTap: onTap, child: Text(label)),
    ),
  );

  // ---------- capas ----------

  Widget _layers(BuildContext context) {
    void edit(String id) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LayerEditor(state: state, layerId: id),
      ),
    );
    final layers = state.config.layers;
    return ReorderableListView(
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) {
        state.config.layers = _moved(layers, from, to);
        state.saveConfig();
      },
      header: SwitchListTile(
        title: Text(t('Capa TODOS: todos los faders', 'ALL layer: every fader')),
        subtitle: Text(
          t('Canales, retornos, buses y envíos en una sola fila, deslizando a los costados.', 'Channels, returns, buses and sends in one row; swipe sideways.'),
        ),
        value: state.hasAllLayer,
        onChanged: state.setAllLayer,
      ),
      footer: _bigButton(t('+ CAPA NUEVA', '+ NEW LAYER'), () => edit(state.addLayer().id)),
      children: [
        for (final (i, l) in layers.indexed)
          ListTile(
            key: ValueKey(l.id),
            leading: _handle(i),
            title: Row(
              children: [
                Container(width: 6, height: 24, color: Skin.x18Color(l.color)),
                const SizedBox(width: 10),
                Expanded(child: Text(l.name)),
              ],
            ),
            subtitle: Text(t('${l.strips.length} tiras', '${l.strips.length} strips')),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => edit(l.id),
          ),
      ],
    );
  }

  // ---------- tira ----------

  Widget _strip() {
    final c = state.config;
    return ReorderableListView(
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) {
        c.items = _moved(c.items, from, to);
        state.saveConfig();
      },
      header: Column(
        children: [
          SwitchListTile(
            title: Text(t('Solo faders', 'Faders only')),
            subtitle: Text(
              t('Esconde ganancia, 48V, puerta, EQ y compresor. También con la tirita de arriba del mixer.', 'Hides gain, 48V, gate, EQ and compressor. You can also use the thin bar above the mixer.'),
            ),
            value: c.fadersOnly,
            onChanged: (on) => _change(() => c.fadersOnly = on),
          ),
          SwitchListTile(
            title: Text(t('Botón debajo de cada fader', 'Button below each fader')),
            subtitle: Text(t('Despliega los subgrupos; dejándolo apretado, mueve la columna.', 'Opens subgroups; hold it to move the strip.')),
            value: c.grips,
            onChanged: (on) => _change(() => c.grips = on),
          ),
          SwitchListTile(
            title: Text(t('El fader del subgrupo, después de sus canales', 'Subgroup fader after its channels')),
            subtitle: Text(t('Apagado, va antes. Los canales no cambian de lugar.', 'When off, it goes before them. Channels stay where they are.')),
            value: c.groupLast,
            onChanged: (on) => _change(() => state.setGroupLast(on)),
          ),
          ListTile(
            title: Text(
              c.stripsPerScreen == 0
                  ? t('Tiras a la vista: automático', 'Strips on screen: auto')
                  : t('Tiras a la vista: ${c.stripsPerScreen}', 'Strips on screen: ${c.stripsPerScreen}'),
            ),
            subtitle: Slider(
              max: 22,
              divisions: 22,
              value: c.stripsPerScreen.toDouble(),
              label: c.stripsPerScreen == 0 ? 'Auto' : '${c.stripsPerScreen}',
              onChanged: (v) {
                c.stripsPerScreen = v.round();
                state.saveConfig();
              },
            ),
          ),
          ListTile(
            title: Text(t('Piezas de la tira', 'Strip sections')),
            subtitle: Text(
              t('Arrastrá las dos rayitas para cambiar el orden. Las flechas la ponen arriba o abajo del fader; '
              'S, M y L es el tamaño; la llave la muestra o la esconde.', 'Drag the two lines to reorder. The arrows place it above or below the fader; '
              'S, M and L set the size; the switch shows or hides it.'),
            ),
          ),
        ],
      ),
      children: [
        for (final (i, item) in c.items.indexed)
          ListTile(
            key: ValueKey(item),
            leading: _handle(i),
            title: Text(item.label),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Arriba o abajo del fader (el autor: MUTE y SOLO abajo, o lo que cada uno quiera).
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.vertical_align_top),
                      tooltip: t('Arriba del fader', 'Above the fader'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.vertical_align_bottom),
                      tooltip: t('Abajo del fader', 'Below the fader'),
                    ),
                  ],
                  selected: {c.belowItems.contains(item)},
                  onSelectionChanged: (v) {
                    v.first ? c.belowItems.add(item) : c.belowItems.remove(item);
                    state.saveConfig();
                  },
                ),
                const SizedBox(width: 8),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(value: 0, label: Text('S')),
                    ButtonSegment(value: 1, label: Text('M')),
                    ButtonSegment(value: 2, label: Text('L')),
                  ],
                  selected: {c.itemSizes[item] ?? 1},
                  onSelectionChanged: (v) {
                    c.itemSizes[item] = v.first;
                    state.saveConfig();
                  },
                ),
                const SizedBox(width: 8),
                Switch(
                  value: !c.hiddenItems.contains(item),
                  onChanged: (on) {
                    on ? c.hiddenItems.remove(item) : c.hiddenItems.add(item);
                    state.saveConfig();
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ---------- aspecto ----------

  void _change(VoidCallback change) {
    change();
    state.saveConfig();
  }

  Widget _section(String title, Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(title), const SizedBox(height: 8), child],
    ),
  );

  Widget _pick(List<String> options, int selected, ValueChanged<int> onPick) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (i, o) in options.indexed)
        SizedBox(
          width: 118,
          height: 44,
          child: ConsoleKey(
            lit: i == selected,
            onTap: () => onPick(i),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(o)),
          ),
        ),
    ],
  );

  Widget _look() {
    final c = state.config;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Builder(
          builder: (context) => ListTile(
            title: Text(t('Nombre de este aparato', 'Name of this device')),
            subtitle: Text(state.devices.name),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => DevicesScreen(state: state))),
          ),
        ),
        _section(
          t('Estilo de toda la app (skin)', 'App style (skin)'),
          _pick(Look.styles, c.look.style, (n) => _change(() => c.look = c.look.copyWith(style: n))),
        ),
        _section(
          t('Color de las teclas prendidas', 'Lit button color'),
          ColorRow(
            selected: c.look.accent,
            onPick: (n) => _change(() => c.look = c.look.copyWith(accent: n)),
          ),
        ),
        // Las otras skins traen su propia chapa.
        if (c.look.style == 0)
          _section(
            t('Chapa', 'Panel'),
            _pick(Look.metals, c.look.metal, (n) => _change(() => c.look = c.look.copyWith(metal: n))),
          ),
        _section(
          t('Tapas de los faders', 'Fader caps'),
          _pick(Look.capStyles, c.look.caps, (n) => _change(() => c.look = c.look.copyWith(caps: n))),
        ),
        _section(
          t('Nombre de la tira', 'Strip name'),
          _pick([t('ARRIBA', 'TOP'), t('ABAJO', 'BOTTOM')], c.nameBottom ? 1 : 0, (n) => _change(() => c.nameBottom = n == 1)),
        ),
      ],
    );
  }

  // ---------- teclas del costado ----------

  Widget _keys() {
    final c = state.config;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _section(
          t('Teclas de mezclas y capas (con la pantalla acostada)', 'Mix and layer buttons (landscape)'),
          _pick(
            [t('A LA IZQUIERDA', 'LEFT'), t('A LA DERECHA', 'RIGHT')],
            c.panelLeft ? 0 : 1,
            (n) => _change(() => c.panelLeft = n == 0),
          ),
        ),
        _section(
          t('Ancho de las teclas', 'Button width'),
          _pick([t('ANGOSTAS', 'NARROW'), t('NORMALES', 'NORMAL'), t('ANCHAS', 'WIDE')], c.keySize, (n) => _change(() => c.keySize = n)),
        ),
        const SizedBox(height: 12),
        for (final k in PanelKey.values)
          SwitchListTile(
            title: Text(k.label),
            value: !c.hiddenKeys.contains(k),
            onChanged: (on) => _change(() => on ? c.hiddenKeys.remove(k) : c.hiddenKeys.add(k)),
          ),
        const Divider(),
        SwitchListTile(
          title: Text(t('Permitir usar un bus de la consola como grupo', 'Allow using a mixer bus as a group')),
          subtitle: Text(
            t('Agrega esa opción en la pestaña CANAL. Dejalo apagado si los '
            'buses son mezclas de monitoreo.', 'Adds that option to the CHANNEL tab. Leave it off if your '
            'buses are monitor mixes.'),
          ),
          value: c.busGroups,
          onChanged: (on) => _change(() => c.busGroups = on),
        ),
      ],
    );
  }

  // ---------- mezclas ----------

  Widget _mixes() => ListView(
    children: [
      for (final o in state.mixOptions)
        SwitchListTile(
          title: Text(state.mixName(o.mix)),
          value: !state.config.hiddenMixes.contains(o.mix),
          onChanged: (on) => state.setMixVisible(o.mix, on),
        ),
    ],
  );

  // ---------- botones ----------

  Widget _buttons(BuildContext context) {
    final list = state.config.shortcuts;
    return ReorderableListView(
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) => state.setShortcuts(_moved(list, from, to)),
      footer: _bigButton(t('+ BOTÓN NUEVO', '+ NEW BUTTON'), () => addShortcut(context, state)),
      children: [
        for (final (i, s) in list.indexed)
          ListTile(
            key: ValueKey(s.id),
            leading: _handle(i),
            title: Text(state.shortcutLabel(s)),
            subtitle: Text(switch (s.kind) {
              ShortcutKind.tap => t('Tap delay · ${s.note.label} · tocá para configurar', 'Tap delay · ${s.note.label} · tap to set up'),
              ShortcutKind.mute => 'Mute',
              ShortcutKind.muteGroup => t('Grupo de mute', 'Mute group'),
              ShortcutKind.bus => t('Ir a la mezcla', 'Go to mix'),
              ShortcutKind.layer => t('Ir a la capa', 'Go to layer'),
              ShortcutKind.subgroupMute => t('Mute del subgrupo', 'Subgroup mute'),
              ShortcutKind.effects => t('Abrir el efecto', 'Open effect'),
              ShortcutKind.channel => t('Abrir el canal', 'Open channel'),
              ShortcutKind.soloOff => t('Quitar todos los solos', 'Clear all solos'),
              ShortcutKind.fine => t('Ajuste fino', 'Fine adjust'),
              ShortcutKind.setup => t('Cargar la disposición', 'Load preset'),
            }),
            onTap: () => showShortcutOptions(context, state, s.id),
            trailing: IconButton(
              tooltip: t('Quitar botón', 'Remove button'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () => state.setShortcuts(list.where((x) => x.id != s.id).toList()),
            ),
          ),
      ],
    );
  }

  // ---------- configuraciones guardadas ----------

  Widget _setups(BuildContext context) => ListView(
    children: [
      Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          t('Guardá esta disposición (capas, subgrupos, tiras, botones y aspecto) con un '
          'nombre y cambiá de una a otra. No toca los niveles de la consola.', 'Save this setup (layers, subgroups, strips, buttons and look) with a '
          'name and switch between presets. Mixer levels are not touched.'),
        ),
      ),
      _bigButton(t('GUARDAR LA ACTUAL', 'SAVE CURRENT'), () => _saveSetup(context)),
      for (final n in state.setupNames)
        ListTile(
          title: Text(n),
          leading: const Icon(Icons.dashboard_customize_outlined),
          onTap: () async {
            final ok = await _confirm(context, t('¿Cargar "$n"?', 'Load "$n"?'), t('Reemplaza la disposición actual.', 'It replaces the current setup.'), t('Cargar', 'Load'));
            if (ok) state.loadSetup(n);
          },
          trailing: IconButton(
            tooltip: t('Borrar', 'Delete'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await _confirm(context, t('¿Borrar "$n"?', 'Delete "$n"?'), t('No se puede deshacer.', 'This can\'t be undone.'), t('Borrar', 'Delete'));
              if (ok) state.deleteSetup(n);
            },
          ),
        ),
      ListTile(
        title: Text(t('Volver a la disposición de fábrica', 'Restore factory setup')),
        leading: const Icon(Icons.restart_alt),
        onTap: () async {
          final ok = await _confirm(
            context,
            t('¿Volver a la de fábrica?', 'Restore factory setup?'),
            t('Se pierde la disposición actual si no la guardaste.', 'The current setup is lost unless you saved it.'),
            t('Volver', 'Restore'),
          );
          if (ok) state.resetConfig();
        },
      ),
    ],
  );

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(t('Cancelar', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _saveSetup(BuildContext context) async {
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Nombre', 'Name')),
        content: TextField(
          autofocus: true,
          decoration: InputDecoration(hintText: t('Ej.: Ensayo KMK', 'E.g. Rehearsal')),
          onChanged: (v) => name = v,
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('Cancelar', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(name), child: Text(t('Guardar', 'Save'))),
        ],
      ),
    );
    final clean = result?.trim() ?? '';
    if (clean.isNotEmpty) state.saveSetup(clean);
  }
}
