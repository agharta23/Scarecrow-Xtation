import '../logic/lang.dart';
import 'package:flutter/material.dart';

import 'recorder_page.dart';
import 'package:flutter/services.dart';

import '../logic/app_state.dart';
import '../logic/scenes.dart';
import '../skin/skin.dart';
import '../x18/mixing_station.dart';
import '../x18/scene.dart';
import '../x18/strip_ids.dart';
import 'outside_key.dart';
import 'param_controls.dart';

enum ConsoleTab {
  scenes('ESCENAS'),
  snapshots('SNAPSHOTS'),
  links('LINKS'),
  routing('RUTEO'),
  automix('AUTOMIX'),

  /// Solo las que graban en un pendrive (XR16 y XR12).
  recorder('GRABAR');

  const ConsoleTab(this._label);
  final String _label;
  String get label => term(_label);

  static List<ConsoleTab> get shown => [
    for (final x in values)
      if (x != recorder || !ConsoleModel.current.usb) x,
  ];
}

/// Lo que es de toda la consola: escenas, memorias, links, ruteo y automix.
class ConsoleScreen extends StatefulWidget {
  const ConsoleScreen({super.key, required this.state, this.tab = ConsoleTab.scenes});
  final AppState state;
  final ConsoleTab tab;

  @override
  State<ConsoleScreen> createState() => _ConsoleScreenState();
}

class _ConsoleScreenState extends State<ConsoleScreen> {
  late ConsoleTab _tab = widget.tab;
  String _outputs = 'aux';

  /// Ruteo en matriz (como X AIR Edit) o en lista. Se recuerda mientras la app está abierta.
  static bool _matrix = false;

  /// Lo que se está haciendo, y cuánto va (0..1).
  String? _busy;
  double _progress = 0;

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    s.params.request(_addresses(), first: true);
    _askRouting();
  }

  List<String> _addresses() => [
    '/-snap/index',
    for (var n = 1; n <= 64; n++) snapNameAddress(n),
    for (final p in kChannelPairs) '/config/chlink/$p',
    for (final p in kBusPairs) '/config/buslink/$p',
    for (final p in kLinkParts) '/config/linkcfg/$p',
    for (final g in const ['X', 'Y']) '/config/amixenable/$g',
    '/rtn/aux/config/rtnsrc',
    '/rtn/aux/preamp/rtnsw',
    for (final id in kMicChannels) ...[
      '/ch/$id/automix/group',
      '/ch/$id/automix/weight',
      '/ch/$id/config/insrc',
      '/ch/$id/config/rtnsrc',
      '/ch/$id/preamp/rtnsw',
    ],
    for (final e in kRouteGroups.entries)
      for (var n = 1; n <= e.value; n++) ...[
        '/routing/${e.key}/${_two(n)}/src',
        if (e.key != 'main') '/routing/${e.key}/${_two(n)}/pos',
      ],
  ];

  static String _two(int n) => '$n'.padLeft(2, '0');

  void _askRouting() {
    for (final e in kRouteGroups.entries) {
      for (var n = 1; n <= e.value; n++) {
        s.askNode('routing/${e.key}/${_two(n)}');
      }
    }
  }

  void _say(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(persist: false, content: Text(text), action: action, duration: const Duration(seconds: 6)),
      );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Cargar una escena por la mitad sería lo peor: se espera a que termine.
    canPop: _busy == null,
    child: Scaffold(
      backgroundColor: Skin.black,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: s,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                _header(),
                const SizedBox(height: 3),
                Expanded(
                  child: MetalPanel(
                    radius: 5,
                    padding: const EdgeInsets.all(8),
                    child: _busy != null ? _working() : _page(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header() => MetalPanel(
    radius: 5,
    padding: const EdgeInsets.all(4),
    child: SizedBox(
      height: 48,
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: ConsoleKey(
              lit: false,
              onTap: _busy != null ? null : () => Navigator.of(context).pop(),
              child: const Icon(Icons.arrow_back, size: 20),
            ),
          ),
          for (final t in ConsoleTab.shown)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 3),
                child: _key(
                  t.label,
                  t == _tab,
                  _busy != null ? null : () => setState(() => _tab = t),
                  color: null,
                  height: 48,
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _working() => Center(
    child: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_busy!, textAlign: TextAlign.center, style: Skin.panelLabel.copyWith(fontSize: 20)),
          const SizedBox(height: 16),
          LinearProgressIndicator(value: _progress == 0 ? null : _progress, minHeight: 8, color: Skin.green),
        ],
      ),
    ),
  );

  Widget _key(
    String text,
    bool lit,
    VoidCallback? onTap, {
    Color? color = Skin.green,
    double height = 46,
    double size = 16,
    bool dim = false,
  }) => SizedBox(
    height: height,
    child: ConsoleKey(
      lit: lit,
      color: color,
      dim: dim,
      onTap: onTap,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 2,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: size),
        ),
      ),
    ),
  );

  Widget _page() => switch (_tab) {
    ConsoleTab.scenes => _scenes(),
    ConsoleTab.snapshots => _snapshots(),
    ConsoleTab.links => _links(),
    ConsoleTab.routing => _routing(),
    ConsoleTab.automix => _automix(),
    ConsoleTab.recorder => RecorderPage(
      state: s,
      onRouting: () => setState(() {
        _tab = ConsoleTab.routing;
        _outputs = 'usb';
      }),
    ),
  };

  /// Celdas parejas que llenan el ancho.
  Widget _grid(List<Widget> cells, {double minWidth = 150, double height = 58}) => LayoutBuilder(
    builder: (context, box) {
      final columns = (box.maxWidth / minWidth).floor().clamp(1, 12);
      return GridView(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: height,
          mainAxisSpacing: 5,
          crossAxisSpacing: 5,
        ),
        children: cells,
      );
    },
  );

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(text, style: Skin.panelLabel.copyWith(fontSize: 13, color: Skin.panelDim)),
  );

  // ---------- escenas ----------

  Widget _scenes() {
    final library = s.scenes;
    if (library == null) {
      return Center(
        child: Text(t('En este aparato todavía no se pueden guardar escenas.', 'Scenes can\'t be saved on this device yet.'), style: Skin.panelLabel),
      );
    }
    final names = library.names;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _key(t('GUARDAR CÓMO ESTÁ LA CONSOLA', 'SAVE CURRENT MIX AS SCENE'), true, _saveScene, color: Skin.green)),
            const SizedBox(width: 6),
            Expanded(child: _key(t('IMPORTAR (X AIR O MIXING STATION)', 'IMPORT (X AIR OR MIXING STATION)'), false, _importScene)),
          ],
        ),
        if (AppState.keepsOutside) ...[
          const SizedBox(height: 6),
          OutsideKey(state: s, onChanged: () => mounted ? setState(() {}) : null),
        ],
        const SizedBox(height: 6),
        Expanded(
          child: names.isEmpty
              ? Center(
                  child: Text(
                    t('Todavía no hay escenas guardadas.\n'
                    'Son las mismas de X AIR Edit: se pueden pasar de un programa al otro.', 'No saved scenes yet.\n'
                    'They are the same as in X AIR Edit, so you can move them between both apps.'),
                    textAlign: TextAlign.center,
                    style: Skin.panelLabel.copyWith(fontSize: 16, color: Skin.panelDim),
                  ),
                )
              : ListView(children: [for (final n in names) _sceneRow(library, n)]),
        ),
      ],
    );
  }

  Widget _sceneRow(SceneLibrary library, String name) => LayoutBuilder(
    builder: (context, box) {
      // En vertical no entran nombre y botones en una fila: el nombre va arriba, entero
      // (el autor, 2026-12-19: "ver el nombre es de vital importancia").
      final narrow = box.maxWidth < 760;
      final title = SizedBox(height: 50, child: _sceneName(library, name));
      final keys = _sceneKeys(library, name, narrow);
      return Padding(
        padding: EdgeInsets.only(bottom: narrow ? 12 : 5),
        child: narrow
            ? Column(
                children: [
                  title,
                  const SizedBox(height: 5),
                  SizedBox(height: 50, child: keys),
                ],
              )
            : SizedBox(
                height: 50,
                child: Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 5),
                    keys,
                  ],
                ),
              ),
      );
    },
  );

  Widget _sceneName(SceneLibrary library, String name) {
    final d = library.date(name);
    return ConsoleKey(
      lit: false,
      onTap: () => _loadScene(name, library.read(name)),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18),
            ),
          ),
          Text(
            '${d.day}/${d.month}  ${_two(d.hour)}:${_two(d.minute)}',
            style: Skin.digits.copyWith(fontSize: 14, color: Skin.onKey(Skin.dim)),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }

  Widget _sceneKeys(SceneLibrary library, String name, bool narrow) {
    Widget wide(Widget child) => narrow ? Expanded(child: child) : SizedBox(width: 100, child: child);
    return Row(
      mainAxisSize: narrow ? MainAxisSize.max : MainAxisSize.min,
      children: [
        wide(_key(t('CARGAR', 'LOAD'), true, () => _loadScene(name, library.read(name)), color: Skin.amber, height: 50)),
        const SizedBox(width: 5),
        wide(_key(t('GUARDAR', 'SAVE'), false, () => _overwrite(name), color: Skin.green, height: 50)),
        const SizedBox(width: 5),
        wide(_key(t('EXPORTAR', 'EXPORT'), false, () => _exportScene(name, library.read(name)), height: 50)),
        const SizedBox(width: 5),
        SizedBox(
          width: 50,
          child: ConsoleKey(
            lit: false,
            onTap: () async {
              if (!await askYes(context, t('Borrar "$name"', 'Delete "$name"'), t('No se puede deshacer.', 'This can\'t be undone.'), t('Borrar', 'Delete'))) {
                return;
              }
              setState(() => library.delete(name));
            },
            child: const Icon(Icons.delete_outline, size: 20),
          ),
        ),
      ],
    );
  }

  Future<T> _work<T>(String what, Future<T> Function(void Function(double)) body) async {
    setState(() {
      _busy = what;
      _progress = 0;
    });
    try {
      return await body((p) {
        if (mounted) setState(() => _progress = p);
      });
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<String?> _readConsole() => _work(t('Leyendo la consola…', 'Reading the mixer…'), (progress) async {
    return SceneTransfer(s).read(await sceneNodes(), onProgress: progress);
  });

  static String get _lost => t('La consola no contestó todo. Fijate el Wi-Fi y probá de nuevo.', 'The mixer didn\'t send everything. Check the Wi-Fi and try again.');

  Future<void> _saveScene() async {
    final library = s.scenes!;
    final name = SceneLibrary.cleanName(
      await askText(context, t('Guardar escena', 'Save scene'), t('Nombre de la escena', 'Scene name')) ?? '',
    );
    if (name.isEmpty || !mounted) return;
    if (library.has(name) &&
        !await askYes(context, t('Ya existe "$name"', '"$name" already exists'), t('Se reemplaza por cómo está ahora.', 'It will be overwritten with the current settings.'), t('Reemplazar', 'Overwrite'))) {
      return;
    }
    await _saveAs(name);
  }

  /// Reemplaza una escena de la lista por cómo está todo ahora (pedido de el autor, 2026-12-19).
  Future<void> _overwrite(String name) async {
    if (!await askYes(
      context,
      t('Guardar en "$name"', 'Save to "$name"'),
      t('Se reemplaza por cómo está ahora la consola, con los subgrupos y el orden de las columnas.', 'It will be overwritten with the current mixer settings, including subgroups and channel order.'),
      t('Guardar', 'Save'),
    )) {
      return;
    }
    await _saveAs(name);
  }

  Future<void> _saveAs(String name) async {
    final text = await _readConsole();
    if (text == null) return _say(_lost);
    // Los subgrupos viven en la app: se guardan al lado, para volver a tenerlos con la escena.
    s.scenes!.save(name, text, groups: s.sceneGroups());
    if (mounted) setState(() {});
    _say(t('Guardada "$name", con sus subgrupos y el orden de las columnas.', 'Saved "$name", including subgroups and channel order.'));
  }

  Future<void> _importScene() async {
    try {
      final file = await SceneLibrary.import();
      if (file == null) return;
      // Las de Mixing Station se pasan al formato de X AIR; lo que no se sabe traducir
      // queda marcado y al cargarla no se toca.
      final fromMs = isMixingStationScene(file.text);
      final text = fromMs ? mixingStationSceneText(file.text, await sceneNodes()) : file.text;
      if (!Scene(text).looksRight) {
        return _say(t('"${file.name}" no es una escena de X AIR Edit ni de Mixing Station.', '"${file.name}" is not an X AIR Edit or Mixing Station scene.'));
      }
      final base = SceneLibrary.cleanName(
        (fromMs ? mixingStationName(file.text) : null) ??
            file.name
                .replaceFirst(RegExp(r'\.(scn|json)$', caseSensitive: false), '')
                .replaceFirst(RegExp(r'^scene-'), ''),
      );
      var name = base;
      for (var n = 2; s.scenes!.has(name); n++) {
        name = '$base ($n)';
      }
      s.scenes!.save(name, text);
      if (mounted) setState(() {});
      _say(
        fromMs
            ? t('Importada "$name" de Mixing Station. Todavía no se cargó en la consola.', 'Imported "$name" from Mixing Station. Not loaded to the mixer yet.')
            : t('Importada "$name". Todavía no se cargó en la consola.', 'Imported "$name". Not loaded to the mixer yet.'),
      );
    } on PlatformException catch (e) {
      _say(t('No se pudo abrir: ${e.message}', 'Couldn\'t open the file: ${term(e.message ?? '')}'));
    }
  }

  Future<void> _exportScene(String name, String text) async {
    try {
      if (await SceneLibrary.export(name, text)) _say(t('Exportada: se abre con X AIR Edit.', 'Exported. You can open it in X AIR Edit.'));
    } on PlatformException catch (e) {
      _say(t('No se pudo guardar: ${e.message}', 'Couldn\'t save the file: ${term(e.message ?? '')}'));
    }
  }

  Future<void> _loadScene(String name, String text) async {
    final target = Scene(text);
    // Solo las escenas guardadas desde la app traen subgrupos. Con las otras, quedan vacíos para armarlos de nuevo.
    final groups = s.scenes!.readGroups(name);
    final groupsBefore = s.sceneGroups();
    final before = await _readConsole();
    if (before == null) return _say(_lost);
    if (!mounted) return;
    final changes = sceneChanges(Scene(before), target);
    final full = s.config.groups.any((g) => g.channels.isNotEmpty);
    if (changes.isEmpty && groups == null && (!full || s.devices.locked)) return _say(t('La consola ya está igual que "$name".', 'The mixer already matches "$name".'));
    final picked = await showDialog<({Set<ScenePart> parts, bool groups})>(
      context: context,
      builder: (_) => _PartsDialog(
        name: name,
        changes: changes,
        groups: !s.devices.locked && (groups != null || full),
        empty: groups == null,
      ),
    );
    if (picked == null || (picked.parts.isEmpty && !picked.groups) || !mounted) return;
    final chosen = {
      for (final e in changes.entries)
        if (picked.parts.contains(ScenePart.of(e.key))) e.key: e.value,
    };
    final backup = s.scenes!.backup(before, DateTime.now(), groups: groupsBefore);
    final wrong = chosen.isEmpty
        ? <String>[]
        : await _work(t('Cargando "$name"…', 'Loading "$name"…'), (progress) => s.applyScene(chosen, onProgress: progress));
    if (wrong == null) {
      _say(
        t('Se cortó la conexión y la escena quedó por la mitad. '
        'Cómo estaba antes: "$backup".', 'Connection lost: the scene was only partly loaded. '
        'Previous settings: "$backup".'),
      );
      return;
    }
    final withGroups = picked.groups;
    if (withGroups) groups == null ? s.emptyGroups() : s.applySceneGroups(groups);
    final also = s.devices.locked
        ? t(' Los subgrupos se cambian en el MAESTRO.', ' Subgroups are edited on the MASTER.')
        : !withGroups
        ? ''
        : groups == null
        ? t(' Los subgrupos quedaron vacíos.', ' Subgroups were cleared.')
        : t(' Subgrupos como en la escena.', ' Subgroups recalled from the scene.');
    _say(
      wrong.isEmpty
          ? t('Cargada "$name": ${chosen.length} cambios, comprobados en la consola.$also', 'Loaded "$name": ${chosen.length} changes, verified on the mixer.$also')
          : t('Cargada "$name", pero ${wrong.length} valores no quedaron: '
                '${wrong.take(3).join(', ')}.$also', 'Loaded "$name", but ${wrong.length} values didn\'t stick: '
                '${wrong.take(3).join(', ')}.$also'),
      action: SnackBarAction(
        label: t('DESHACER', 'UNDO'),
        onPressed: () async {
          if (!mounted) return;
          final now = await _readConsole();
          if (now == null) return _say(_lost);
          final undo = sceneChanges(Scene(now), Scene(before));
          final left = await _work(t('Volviendo atrás…', 'Undoing…'), (p) => s.applyScene(undo, onProgress: p));
          if (withGroups) s.applySceneGroups(groupsBefore);
          _say(
            left == null || left.isNotEmpty
                ? t('No volvió todo. Cómo estaba antes: "$backup".', 'Not everything was restored. Previous settings: "$backup".')
                : t('La consola quedó como estaba.', 'The mixer is back to where it was.'),
          );
        },
      ),
    );
  }

  // ---------- snapshots ----------

  Widget _snapshots() {
    final now = s.params.integer('/-snap/index');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _grid([for (var n = 1; n <= 64; n++) _snapKey(n, n == now)], minWidth: 130, height: 52),
        ),
        _note(
          t('Son las 64 memorias que guarda la propia consola. Tocá una para cargarla o guardar '
          'ahí. La prendida es la última que se usó.', 'The 64 snapshots stored in the mixer itself. Tap one to load it or save '
          'to it. The lit one is the last one used.'),
        ),
      ],
    );
  }

  Widget _snapKey(int n, bool current) {
    final name = s.params.text(snapNameAddress(n));
    return _key(
      name == null ? '$n  …' : (name.isEmpty ? '$n' : '$n  $name'),
      current,
      name == null ? null : () => _snapMenu(n, name),
      color: Skin.amber,
    );
  }

  Future<void> _snapMenu(int n, String name) async {
    final what = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(name.isEmpty ? t('Snapshot $n (sin nombre)', 'Snapshot $n (no name)') : 'Snapshot $n: $name'),
        content: Text(t('CARGAR cambia toda la consola. Antes guardo una escena de respaldo.', 'LOAD changes the whole mixer. A backup scene is saved first.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Cancelar', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, 'save'), child: Text(t('Guardar acá', 'Save here'))),
          FilledButton(onPressed: () => Navigator.pop(context, 'load'), child: Text(t('Cargar', 'Load'))),
        ],
      ),
    );
    if (!mounted || what == null) return;
    if (what == 'save') {
      final text = await askText(context, t('Guardar en el snapshot $n', 'Save to snapshot $n'), t('Nombre', 'Name'), initial: name);
      if (text == null || !mounted) return;
      s.saveSnapshot(n, text.trim());
      return _say(t('Guardado en el snapshot $n.', 'Saved to snapshot $n.'));
    }
    final before = await _readConsole();
    if (before == null) return _say(_lost);
    final backup = s.scenes?.backup(before, DateTime.now());
    s.loadSnapshot(n);
    _say(t('Cargado el snapshot $n.${backup == null ? '' : ' Cómo estaba antes: "$backup" en ESCENAS.'}', 'Snapshot $n loaded.${backup == null ? '' : ' Previous settings: "$backup" in SCENES.'}'));
  }

  // ---------- links ----------

  ConsoleModel get _model => ConsoleModel.current;

  int _outs(String group) => switch (group) {
    'aux' => _model.buses,
    'usb' when !_model.usb => 2,
    _ => kRouteGroups[group]!,
  };

  /// ¿La consola tiene la fuente [i] de [kRouteSources]?
  bool _hasSource(int i) => i < 16 ? i < _model.channels : (i < 26 || i > 31 || i - 26 < _model.buses);

  Widget _links() {
    final parts = {'preamp': t('PREVIO', 'PREAMP'), 'eq': 'EQ', 'dyn': t('PUERTA Y COMP', 'GATE & COMP'), 'fdrmute': t('FADER Y MUTE', 'FADER & MUTE')};
    return ListView(
      children: [
        _title(t('CANALES EN PAR', 'CHANNEL LINK')),
        _pairs([
          for (final (i, p) in kChannelPairs.take(_model.channels ~/ 2).indexed)
            _linkKey('/config/chlink/$p', p, kMicChannels[i * 2], kMicChannels[i * 2 + 1]),
        ]),
        _title(t('MEZCLAS EN ESTÉREO', 'BUS LINK')),
        _pairs([
          for (final (i, p) in kBusPairs.take(_model.buses ~/ 2).indexed)
            _linkKey('/config/buslink/$p', p, kBuses[i * 2], kBuses[i * 2 + 1]),
        ]),
        _title(t('QUÉ SE MUEVE JUNTO', 'LINK PREFERENCES')),
        _pairs([for (final e in parts.entries) _toggle('/config/linkcfg/${e.key}', e.value)]),
        _note(t('Al unir dos, el segundo puede quedar igual que el primero: lo decide la consola.', 'When you link two, the second may take the settings of the first: that\'s up to the mixer.')),
      ],
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 5),
    child: Text(text, style: Skin.panelLabel.copyWith(fontSize: 14)),
  );

  Widget _pairs(List<Widget> keys) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 620 ? 4 : 2;
      final w = (box.maxWidth - 5.0 * (columns - 1)) / columns;
      return Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [for (final k in keys) SizedBox(width: w, child: k)],
      );
    },
  );

  Widget _toggle(String address, String label) {
    final v = s.params.integer(address);
    return _key(
      v == null ? '$label\n…' : t('$label\n${v == 1 ? 'SÍ' : 'NO'}', '$label\n${v == 1 ? 'ON' : 'OFF'}'),
      v == 1,
      v == null ? null : () => s.params.setInteger(address, 1 - v),
      height: 58,
    );
  }

  Widget _linkKey(String address, String pair, String a, String b) {
    final v = s.params.integer(address);
    return _key(
      t('$pair${v == 1 ? '  UNIDOS' : ''}\n${s.stripName(a)} + ${s.stripName(b)}', '$pair${v == 1 ? '  LINKED' : ''}\n${s.stripName(a)} + ${s.stripName(b)}'),
      v == 1,
      v == null
          ? null
          : () async {
              if (v == 0 &&
                  !await askYes(
                    context,
                    t('Unir $pair', 'Link $pair'),
                    t('${s.stripName(b)} puede tomar los ajustes de ${s.stripName(a)}.', '${s.stripName(b)} may take the settings of ${s.stripName(a)}.'),
                    t('Unir', 'Link'),
                  )) {
                return;
              }
              s.setLink(address, 1 - v);
            },
      height: 58,
    );
  }

  // ---------- ruteo ----------

  Widget _routing() {
    final groups = {
      'aux': t('SALIDAS AUX', 'AUX OUTS'),
      'main': t('SALIDA MAIN', 'MAIN OUT'),
      'usb': _model.usb ? t('USB (GRABAR)', 'USB SENDS') : t('PENDRIVE (GRABAR)', 'USB RECORDER'),
      if (_model.usb) ...{
        'p16': 'ULTRANET',
        'in': t('ENTRADAS', 'INPUTS'),
      },
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 110,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _key(
                  _matrix ? t('VER LISTA', 'LIST VIEW') : t('VER MATRIZ', 'MATRIX VIEW'),
                  _matrix,
                  () => setState(() => _matrix = !_matrix),
                  color: Skin.amber,
                  height: 42,
                ),
              ),
            ),
            for (final e in groups.entries)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _key(
                    e.value,
                    e.key == _outputs,
                    () => setState(() => _outputs = e.key),
                    color: Skin.x18Color(4),
                    height: 42,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _matrix
              ? (_outputs == 'in' ? _inputMatrix() : _routeMatrix(_outputs))
              : _grid([
                  if (_outputs == 'in') ...[
                    for (final id in kMicChannels) _inputKey(id),
                    _auxInputKey(),
                  ] else
                    for (var n = 1; n <= _outs(_outputs); n++) _outputKey(_outputs, n),
                ], height: 62),
        ),
        _note(
          _outputs == 'in'
              ? t('De dónde toma el sonido cada canal: IN (la entrada de atrás) o USB (lo que manda la computadora) '
                    'por USB.', 'Channel source: IN (the mixer\'s own inputs) or USB (what the computer sends) '
                    'over USB.')
              : t('Qué sale por cada ficha, y desde qué punto del camino (+M = respeta el mute).', 'Source of each output and its tap point (+M = follows mute).'),
        ),
      ],
    );
  }

  // ---------- ruteo en matriz ----------

  /// Nombre corto de cada fuente para la fila de la matriz.
  String _sourceName(String group, int i) {
    if (group == 'main') return kMainSources[i] == 'LR' ? 'MAIN LR' : 'MONITOR';
    if (i < 16) return '${i + 1} ${s.stripName(_two(i + 1))}';
    if (i < 18) return '${_model.usb ? 'AUX' : 'USB'} ${i == 16 ? 'L' : 'R'}';
    if (i < 26) return 'FX ${(i - 18) ~/ 2 + 1} ${i.isEven ? 'L' : 'R'}';
    if (i < 32) return s.stripName('bus${i - 25}');
    if (i > 35) return i == 36 ? 'MAIN L' : 'MAIN R';
    return 'FX SEND ${i - 31}';
  }

  /// Como la de X AIR Edit: cada columna es una salida, cada fila una fuente, y el punto
  /// marca qué sale por ahí. Tocar un cruce cambia esa salida (con DESHACER).
  Widget _routeMatrix(String group) {
    final outs = _outs(group);
    final sources = group == 'main' ? kMainSources.length : kRouteSources.length;
    String outName(int n) => switch (group) {
      'main' => n == 1 ? 'MAIN' : 'MON',
      'usb' => 'USB $n',
      'aux' => 'AUX $n',
      _ => 'P16 $n',
    };
    final src = [for (var n = 1; n <= outs; n++) s.params.integer('/routing/$group/${_two(n)}/src')];
    final pos = [
      for (var n = 1; n <= outs; n++)
        group == 'main' ? null : s.params.integer('/routing/$group/${_two(n)}/pos'),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        // En vertical (tablet parada) los nombres se achican para que entren las 18 columnas.
        final label = box.maxWidth < 760 ? 84.0 : 118.0;
        const grip = 40.0, row = 34.0;
        final cell = ((box.maxWidth - label - grip) / outs).clamp(14.0, 90.0);
        final short = cell < 44;
        final head = Row(
          children: [
            SizedBox(width: label),
            for (var n = 1; n <= outs; n++)
              SizedBox(
                width: cell,
                height: 54,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: _key(
                    pos[n - 1] == null || cell < 30
                        ? (short && group != 'main' ? '$n' : outName(n))
                        : '${short ? n : outName(n)}\n${kRoutePositions[pos[n - 1]!.clamp(0, kRoutePositions.length - 1)]}',
                    false,
                    src[n - 1] == null ? null : () => _pickRoute(group, n, outName(n)),
                    height: 54,
                    size: 13,
                    color: Skin.x18Color(4),
                  ),
                ),
              ),
          ],
        );
        final body = GripScroll(
          children: [
            for (var i = 0; i < sources; i++)
              if (group == 'main' || _hasSource(i)) SizedBox(
                height: row,
                child: Row(
                  children: [
                    SizedBox(
                      width: label,
                      child: Text(
                        _sourceName(group, i),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Skin.panelLabel.copyWith(fontSize: 13),
                      ),
                    ),
                    for (var n = 1; n <= outs; n++) _cross(group, n, i, src[n - 1], cell, row, outName(n)),
                  ],
                ),
              ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            const SizedBox(height: 4),
            Expanded(child: body),
          ],
        );
      },
    );
  }

  Widget _cross(String group, int n, int i, int? now, double w, double h, String out) {
    final on = now == i;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: now == null || on
          ? null
          : () {
              final a = '/routing/$group/${_two(n)}/src';
              s.params.setInteger(a, i);
              s.askNode('routing/$group/${_two(n)}');
              _say(
                t('Por $out ahora sale ${_sourceName(group, i)}.', '$out source is now ${_sourceName(group, i)}.'),
                action: SnackBarAction(
                  label: t('DESHACER', 'UNDO'),
                  onPressed: () {
                    s.params.setInteger(a, now);
                    s.askNode('routing/$group/${_two(n)}');
                  },
                ),
              );
            },
      child: SizedBox(
        width: w,
        height: h,
        child: CustomPaint(painter: _CrossPainter(on, i.isEven, n.isEven)),
      ),
    );
  }

  Widget _outputKey(String group, int n) {
    final base = '/routing/$group/${_two(n)}';
    final src = s.params.integer('$base/src');
    // Primero, lo que dice la propia consola.
    final says = s.nodes[base.substring(1)];
    final label = switch (group) {
      'main' => n == 1 ? 'MAIN' : 'MONITOR',
      'usb' => 'USB $n',
      _ => '${group == 'aux' ? 'AUX' : 'P16'} $n',
    };
    return _key(
      '$label\n${says ?? '…'}',
      false,
      src == null || says == null ? null : () => _pickRoute(group, n, label),
      height: 62,
    );
  }

  Widget _inputKey(String id) {
    final b = '/ch/$id';
    final usb = s.params.integer('$b/preamp/rtnsw');
    final mic = s.params.integer('$b/config/insrc');
    final rtn = s.params.integer('$b/config/rtnsrc');
    final text = usb == null || mic == null || rtn == null
        ? '…'
        : (usb == 1 ? 'USB ${rtn + 1}' : 'IN ${mic + 1}');
    return _key(
      '${int.parse(id)} ${s.stripName(id)}\n$text',
      usb == 1,
      text == '…' ? null : () => _pickInput(id),
      height: 62,
      color: Skin.amber,
    );
  }

  Future<void> _sheet(String title, List<Widget> Function() body) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Skin.black,
    constraints: const BoxConstraints(maxWidth: 1200),
    builder: (context) => ListenableBuilder(
      listenable: s,
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
            child: ListView(shrinkWrap: true, children: [_title(title), ...body()]),
          ),
        ),
      ),
    ),
  );

  Widget _options(List<String> options, int? now, ValueChanged<int> pick) => Wrap(
    spacing: 5,
    runSpacing: 5,
    children: [
      for (final (i, o) in options.indexed)
        SizedBox(width: 84, child: _key(o, i == now, () => pick(i), height: 42)),
    ],
  );

  void _pickRoute(String group, int n, String label) {
    final base = '/routing/$group/${_two(n)}';
    void set(String field, int v) {
      s.params.setInteger('$base/$field', v);
      s.askNode(base.substring(1));
    }

    _sheet(
      t('QUÉ SALE POR $label', '$label SOURCE'),
      () => [
        _options(
          group == 'main' ? kMainSources : kRouteSources,
          s.params.integer('$base/src'),
          (i) => set('src', i),
        ),
        if (group != 'main') ...[
          _title(t('DESDE DÓNDE', 'TAP POINT')),
          _options(kRoutePositions, s.params.integer('$base/pos'), (i) => set('pos', i)),
        ],
        _note(t('La consola dice: ${s.nodes[base.substring(1)] ?? '…'}', 'Mixer reports: ${s.nodes[base.substring(1)] ?? '…'}')),
      ],
    );
  }

  // ---------- entradas en matriz ----------

  /// Columnas = canales 1-16 y el AUX; filas = fichas de atrás y los 18 USB. El punto verde es de dónde
  /// toma el sonido; el aro tenue, lo que tiene guardado del otro lado (ficha o USB) para cuando se cambie.
  Widget _inputMatrix() {
    final ids = [...kMicChannels, 'aux'];
    const rows = 16 + 1 + 18; // FICHA 1-16, FICHA AUX, USB 1-18
    String rowName(int r) => r < 16 ? 'IN ${r + 1}' : (r == 16 ? 'IN AUX' : 'USB ${r - 16}');
    return LayoutBuilder(
      builder: (context, box) {
        final label = box.maxWidth < 760 ? 84.0 : 118.0;
        const grip = 40.0, row = 34.0;
        final cell = ((box.maxWidth - label - grip) / ids.length).clamp(14.0, 90.0);
        final head = Row(
          children: [
            SizedBox(width: label),
            for (final id in ids)
              SizedBox(
                width: cell,
                height: 54,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: _key(
                    id == 'aux'
                        ? (cell < 44 ? 'AUX' : 'AUX\n${s.stripName('aux')}')
                        : (cell < 30 ? '${int.parse(id)}' : '${int.parse(id)}\n${s.stripName(id)}'),
                    false,
                    () => id == 'aux' ? _pickAuxInput() : _pickInput(id),
                    height: 54,
                    size: 13,
                    color: Skin.amber,
                  ),
                ),
              ),
          ],
        );
        final body = GripScroll(
          children: [
            for (var r = 0; r < rows; r++)
              SizedBox(
                height: row,
                child: Row(
                  children: [
                    SizedBox(
                      width: label,
                      child: Text(rowName(r), maxLines: 1, style: Skin.panelLabel.copyWith(fontSize: 13)),
                    ),
                    for (final (c, id) in ids.indexed) _inputCross(id, r, c, cell, row),
                  ],
                ),
              ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _key(
                    t('TODO DESDE USB (canal 1 = USB 1 … 16 = USB 16)', 'ALL FROM USB (channel 1 = USB 1 … 16 = USB 16)'),
                    false,
                    () => _allInputs(true),
                    color: Skin.amber,
                    height: 40,
                    size: 14,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(child: _key(t('TODO DESDE IN', 'ALL FROM IN'), false, () => _allInputs(false), height: 40, size: 14)),
                const SizedBox(width: 6),
                Expanded(child: _key(t('MICRÓFONOS + PC EN 17-18', 'MICS + PC ON 17-18'), false, _micsAndPc, height: 40, size: 14)),
              ],
            ),
            const SizedBox(height: 6),
            head,
            const SizedBox(height: 4),
            Expanded(child: body),
          ],
        );
      },
    );
  }

  /// Qué hay en la fila [r] para el canal [id]: 2 = de ahí toma el sonido, 1 = guardado del otro lado, 0 = nada.
  int _inputMark(String id, int r) {
    final aux = id == 'aux';
    final b = aux ? '/rtn/aux' : '/ch/$id';
    final usb = s.params.integer('$b/preamp/rtnsw');
    final rtn = s.params.integer('$b/config/rtnsrc');
    if (usb == null || rtn == null) return 0;
    if (r < 17) {
      final here = aux ? r == 16 : (r < 16 && s.params.integer('$b/config/insrc') == r);
      return here ? (usb == 0 ? 2 : 1) : 0;
    }
    final u = r - 17; // USB 1 = 0
    final here = aux ? u ~/ 2 == rtn : u == rtn;
    return here ? (usb == 1 ? 2 : 1) : 0;
  }

  Widget _inputCross(String id, int r, int c, double w, double h) {
    final aux = id == 'aux';
    final b = aux ? '/rtn/aux' : '/ch/$id';
    final mark = _inputMark(id, r);
    final known = s.params.integer('$b/preamp/rtnsw') != null;
    // El AUX solo puede tomar su propia ficha; un canal no puede tomar la ficha AUX.
    final possible = r < 16 ? !aux : (r == 16 ? aux : true);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: !known || !possible || mark == 2 ? null : () => _setInput(id, r),
      child: SizedBox(
        width: w,
        height: h,
        child: CustomPaint(
          painter: _CrossPainter(mark == 2, r.isEven, c.isEven, ghost: mark == 1, off: !possible),
        ),
      ),
    );
  }

  /// Lo que hay que escribir para que [id] tome el sonido de la fila [r].
  Map<String, int> _inputWrites(String id, int r) {
    final b = id == 'aux' ? '/rtn/aux' : '/ch/$id';
    if (r < 17) return {if (r < 16) '$b/config/insrc': r, '$b/preamp/rtnsw': 0};
    final u = r - 17;
    return {'$b/config/rtnsrc': id == 'aux' ? u ~/ 2 : u, '$b/preamp/rtnsw': 1};
  }

  void _write(Map<String, int> values, String text) {
    final before = {for (final a in values.keys) a: s.params.integer(a)};
    if (before.values.any((v) => v == null)) return;
    values.forEach(s.params.setInteger);
    _say(
      text,
      action: SnackBarAction(
        label: t('DESHACER', 'UNDO'),
        onPressed: () => before.forEach((a, v) => s.params.setInteger(a, v!)),
      ),
    );
  }

  void _setInput(String id, int r) {
    final name = id == 'aux' ? t('El AUX', 'AUX') : t('El canal ${int.parse(id)} ${s.stripName(id)}', 'Channel ${int.parse(id)} ${s.stripName(id)}');
    final from = r < 16 ? 'IN ${r + 1}' : (r == 16 ? 'IN AUX' : 'USB ${r - 16}');
    _write(_inputWrites(id, r), t('$name ahora toma $from.', '$name source is now $from.'));
  }

  Future<void> _allInputs(bool usb) async {
    final ok = await askYes(
      context,
      usb ? t('Los 16 canales desde el USB', 'All 16 channels from USB') : t('Los 16 canales desde IN', 'All 16 channels from IN'),
      usb
          ? t('Cada canal toma la pista de la computadora con su número. Los micrófonos dejan de sonar hasta que vuelvas a IN.', 'Each channel takes the computer track with the same number. The mics go silent until you switch back to IN.')
          : t('Cada canal vuelve a tomar su entrada IN (la de atrás de la consola). Lo que viene de la computadora deja de sonar.', 'Each channel goes back to its own IN on the mixer. Audio from the computer goes silent.'),
      usb ? t('Pasar a USB', 'Switch to USB') : t('Volver a IN', 'Back to IN'),
    );
    if (!ok || !mounted) return;
    _write({
      for (var n = 0; n < 16; n++) ..._inputWrites(kMicChannels[n], usb ? 17 + n : n),
    }, usb ? t('Los 16 canales toman el USB.', 'All 16 channels are now on USB.') : t('Los 16 canales toman IN.', 'All 16 channels are now on IN.'));
  }

  /// Los micrófonos de siempre y, en el AUX, lo que suena en la computadora (pedido de el autor, 2026-12-21).
  Future<void> _micsAndPc() async {
    final ok = await askYes(
      context,
      t('Micrófonos + PC en 17-18', 'Mics + PC on 17-18'),
      t('Los canales 1 al 16 toman su entrada IN (la de atrás de la consola) y el AUX 17-18 toma lo que sale '
          'de la computadora por USB 17-18.', 'Channels 1 to 16 take their IN on the mixer, and AUX 17-18 takes what comes '
          'from the computer on USB 17-18.'),
      t('Poner así', 'Apply'),
    );
    if (!ok || !mounted) return;
    _write({
      for (var n = 0; n < 16; n++) ..._inputWrites(kMicChannels[n], n),
      ..._inputWrites('aux', 17 + 16),
    }, t('Canales 1 al 16 por IN, y la PC en 17-18.', 'Channels 1 to 16 on IN, PC on 17-18.'));
  }

  /// El Aux (17-18): la ficha AUX de atrás o un par del USB (lo que manda la computadora).
  Widget _auxInputKey() {
    final usb = s.params.integer('/rtn/aux/preamp/rtnsw');
    final pair = s.params.integer('/rtn/aux/config/rtnsrc');
    final text = usb == null || pair == null
        ? '…'
        : (usb == 1 ? 'USB ${pair * 2 + 1}-${pair * 2 + 2}' : 'IN AUX');
    return _key(
      'AUX 17-18 ${s.stripName('aux')}\n$text',
      usb == 1,
      text == '…' ? null : _pickAuxInput,
      height: 62,
      color: Skin.amber,
    );
  }

  void _pickAuxInput() {
    _sheet(
      t('DE DÓNDE VIENE EL AUX 17-18 ${s.stripName('aux')}', 'AUX 17-18 ${s.stripName('aux')} SOURCE'),
      () => [
        _options(
          const ['IN AUX', 'USB'],
          s.params.integer('/rtn/aux/preamp/rtnsw'),
          (i) => s.params.setInteger('/rtn/aux/preamp/rtnsw', i),
        ),
        _title(t('PAR DE USB', 'USB PAIR')),
        _options(
          [for (var n = 1; n <= 17; n += 2) '$n-${n + 1}'],
          s.params.integer('/rtn/aux/config/rtnsrc'),
          (i) => s.params.setInteger('/rtn/aux/config/rtnsrc', i),
        ),
      ],
    );
  }

  void _pickInput(String id) {
    final b = '/ch/$id';
    _sheet(
      t('DE DÓNDE VIENE EL CANAL ${int.parse(id)} ${s.stripName(id)}', 'CHANNEL ${int.parse(id)} ${s.stripName(id)} SOURCE'),
      () => [
        _options(
          const ['IN', 'USB'],
          s.params.integer('$b/preamp/rtnsw'),
          (i) => s.params.setInteger('$b/preamp/rtnsw', i),
        ),
        _title(t('IN (ENTRADA DE ATRÁS)', 'IN (MIXER INPUT)')),
        _options(
          [for (var n = 1; n <= 16; n++) '$n'],
          s.params.integer('$b/config/insrc'),
          (i) => s.params.setInteger('$b/config/insrc', i),
        ),
        _title(t('CANAL DE USB', 'USB CHANNEL')),
        _options(
          [for (var n = 1; n <= 18; n++) '$n'],
          s.params.integer('$b/config/rtnsrc'),
          (i) => s.params.setInteger('$b/config/rtnsrc', i),
        ),
      ],
    );
  }

  // ---------- automix ----------

  Widget _automix() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          for (final g in const ['X', 'Y'])
            Expanded(
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: _amixKey(g)),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Expanded(child: _grid([for (final id in present(kMicChannels)) _amixCell(id)], minWidth: 104, height: 178)),
      _note(
        t('El automix baja solo los micrófonos donde nadie habla. Sirve para charlas, no para '
        'una banda.', 'Automix turns down the mics nobody is speaking into. It\'s meant for speech, not for '
        'a band.'),
      ),
    ],
  );

  Widget _amixKey(String g) {
    final a = '/config/amixenable/$g';
    final v = s.params.integer(a);
    return _key(
      v == null ? '…' : t('AUTOMIX $g ${v == 1 ? 'PRENDIDO' : 'APAGADO'}', 'AUTOMIX $g ${v == 1 ? 'ON' : 'OFF'}'),
      v == 1,
      v == null ? null : () => s.params.setInteger(a, 1 - v),
    );
  }

  Widget _amixCell(String id) {
    final a = '/ch/$id/automix/group';
    final v = s.params.integer(a);
    return Column(
      children: [
        Text(
          '${int.parse(id)} ${s.stripName(id)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Skin.panelLabel.copyWith(fontSize: 13),
        ),
        const SizedBox(height: 3),
        _key(
          v == null ? '…' : (v == 0 ? t('NO USA', 'OFF') : t('GRUPO ${kAutomixGroups[v.clamp(0, 2)]}', 'GROUP ${kAutomixGroups[v.clamp(0, 2)]}')),
          v != null && v > 0,
          v == null ? null : () => s.params.setInteger(a, (v + 1) % 3),
          height: 36,
          size: 14,
          color: Skin.amber,
        ),
        const SizedBox(height: 4),
        Expanded(
          child: FittedBox(
            child: SizedBox(
              width: 92,
              height: 124,
              child: ParamKnob(state: s, param: kAutomixWeight, address: '/ch/$id/automix/weight'),
            ),
          ),
        ),
      ],
    );
  }
}

/// Qué partes de la escena se cargan, con cuántos cambios tiene cada una.
class _PartsDialog extends StatefulWidget {
  const _PartsDialog({required this.name, required this.changes, this.groups = false, this.empty = false});
  final String name;
  final Map<String, Object> changes;

  /// Hay algo para hacer con los subgrupos: poner los de la escena o, si no trae ([empty]), vaciarlos.
  final bool groups, empty;

  @override
  State<_PartsDialog> createState() => _PartsDialogState();
}

class _PartsDialogState extends State<_PartsDialog> {
  late final Map<ScenePart, int> _count = {
    for (final p in ScenePart.values) p: widget.changes.keys.where((a) => ScenePart.of(a) == p).length,
  };

  /// La ganancia y el 48V arrancan sin marcar: son lo que puede asustar o hacer ruido.
  late final Set<ScenePart> _on = {
    for (final p in ScenePart.values)
      if (_count[p]! > 0 && p != ScenePart.gains) p,
  };

  late bool _groups = widget.groups;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('Cargar "${widget.name}"', 'Load "${widget.name}"')),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t('Qué partes cambio en la consola. Antes guardo un respaldo.', 'Recall scope: what to change on the mixer. A backup is saved first.')),
            for (final p in ScenePart.values)
              CheckboxListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                title: Text(p.label),
                secondary: Text(_count[p] == 0 ? t('igual', 'no changes') : t('${_count[p]} cambios', '${_count[p]} changes')),
                value: _on.contains(p),
                onChanged: _count[p] == 0 ? null : (v) => setState(() => v! ? _on.add(p) : _on.remove(p)),
              ),
            if (widget.groups)
              CheckboxListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                title: Text(widget.empty ? t('VACIAR LOS SUBGRUPOS', 'CLEAR SUBGROUPS') : t('SUBGRUPOS Y ORDEN DE COLUMNAS', 'SUBGROUPS & CHANNEL ORDER')),
                secondary: Text(widget.empty ? t('la escena no trae', 'not in this scene') : t('de la app', 'from this app')),
                value: _groups,
                onChanged: (v) => setState(() => _groups = v!),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Cancelar', 'Cancel'))),
      FilledButton(
        onPressed: _on.isEmpty && !_groups
            ? null
            : () => Navigator.pop(context, (parts: _on, groups: _groups)),
        child: Text(t('Cargar', 'Load')),
      ),
    ],
  );
}

/// Un cruce de la matriz de ruteo: cuadrícula tenue y, si es el elegido, un punto verde.
class _CrossPainter extends CustomPainter {
  const _CrossPainter(this.on, this.evenRow, this.evenColumn, {this.ghost = false, this.off = false});
  final bool on, evenRow, evenColumn;

  /// Aro tenue: lo guardado del otro lado. [off]: cruce imposible, más oscuro.
  final bool ghost, off;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r.deflate(0.5),
      Paint()..color = Colors.white.withValues(alpha: (evenRow ? 0.05 : 0.02) + (evenColumn ? 0.03 : 0)),
    );
    canvas.drawRect(
      r.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white.withValues(alpha: 0.08),
    );
    if (off) canvas.drawRect(r, Paint()..color = Colors.black.withValues(alpha: 0.45));
    if (ghost) {
      canvas.drawCircle(
        r.center,
        size.shortestSide * 0.28,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Skin.green.withValues(alpha: 0.45),
      );
    }
    if (!on) return;
    final c = r.center, radius = size.shortestSide * 0.3;
    canvas.drawCircle(c, radius + 4, Paint()..color = Skin.green.withValues(alpha: 0.25));
    canvas.drawCircle(c, radius, Paint()..color = Skin.green);
  }

  @override
  bool shouldRepaint(_CrossPainter old) =>
      old.on != on ||
      old.evenRow != evenRow ||
      old.evenColumn != evenColumn ||
      old.ghost != ghost ||
      old.off != off;
}
