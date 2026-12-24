import 'lang.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../x18/channel_params.dart';
import '../x18/fx.dart';
import '../x18/fx_types.dart';
import '../x18/param_store.dart';
import '../x18/strip_ids.dart';
import '../x18/demo_console.dart';
import '../x18/x18_client.dart';
import 'anti_larsen.dart';
import 'db_scale.dart';
import 'devices.dart';
import 'frame_stats.dart';
import 'look.dart';
import 'meters.dart';
import 'outside.dart';
import 'scenes.dart';
import 'shortcuts.dart';
import 'spectrum.dart';
import 'tap_tempo.dart';
import 'ui_config.dart';

/// Estado de un grupo dentro de UNA mezcla: posición del fader (dB) y
/// el "trim" de cada canal (cuánto está por encima o por debajo del fader).
class GroupBusState {
  double g = 0;
  final Map<String, double> trims = {};

  /// Dónde estaba el fader antes del mute en esta mezcla; null = sin mute.
  double? before;

  static double? _enc(double v) => isOff(v) ? null : v;
  static double _dec(Object? v) => v == null ? double.negativeInfinity : (v as num).toDouble();

  Map<String, dynamic> toJson() => {
    'g': _enc(g),
    'trims': trims.map((k, v) => MapEntry(k, _enc(v))),
    if (before != null) 'before': _enc(before!),
  };

  static GroupBusState fromJson(Map<String, dynamic> j) {
    final s = GroupBusState()..g = _dec(j['g']);
    final t = (j['trims'] as Map?) ?? {};
    t.forEach((k, v) => s.trims[k as String] = _dec(v));
    if (j.containsKey('before')) s.before = _dec(j['before']);
    return s;
  }
}

/// Mezcla seleccionable: 0 = LR, 1..6 = buses, 7..10 = envíos a FX.
class MixOption {
  const MixOption(this.mix, {this.stereo = false});
  final int mix;
  final bool stereo;
}

/// Procesamiento copiado de una tira: dirección relativa -> valor.
class ChannelCopy {
  const ChannelCopy(this.name, this.values);
  final String name;
  final Map<String, Object> values;
}

/// Cómo se entra a la app: la consola entera, la mezcla de un músico, o algunas mezclas.
enum AccessMode { full, personal, custom }

/// Una columna del mixer: qué tira es, en qué lugar de la capa está, y de qué subgrupo
/// desplegado sale (null = está puesta directamente en la capa).
class Shown {
  const Shown(this.id, this.at, [this.group]);
  final String id;
  final int at;
  final String? group;
}

class AppState extends ChangeNotifier {
  AppState(this.client) : params = ParamStore(client) {
    params.addListener(_paramsChanged);
    client.onBack = _consoleBack;
    touched.addListener(() => devices.look(touched.value, ''));
    // Red de seguridad: si la consola cambió algo sin avisar (una escena cargada desde otra app),
    // un fader arrastrado arrancaría desde un valor viejo y saltaría. el autor se llevó un susto así
    // con la XR18 el 2026-12-19. Solo lee: los faders y mutes de la mezcla que se ve.
  }

  Timer? _refresh;

  void _startRefresh() {
    _refresh?.cancel();
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) {
      if (console != null && !client.isDemo) params.request(_mixAddresses());
    });
  }

  void _consoleBack(ConsoleInfo info) {
    if (console == null) return;
    console = info;
    if (info.ip != lastIp) {
      lastIp = info.ip;
      _prefs?.setString('lastIp', lastIp);
    }
    params.stop(); // lo que quedó pidiéndose sin respuesta no tiene que ir adelante
    requestAll();
    if (_rtaStrip != null) params.request([kRtaSource]);
    notifyListeners();
  }

  /// Sube con cada cambio que NO es un valor de la consola (capa, mezcla, grupos,
  /// opciones). Si no subió y sus valores siguen igual, una tira no se rearma.
  int revision = 0;

  @override
  void notifyListeners() {
    revision++;
    super.notifyListeners();
  }

  void _paramsChanged() => super.notifyListeners();

  final X18Client client;
  final ParamStore params;
  final Meters meters = Meters();
  final Spectrum spectrum = Spectrum();

  /// Anti-larsen des Aux 1 à 4 (31 bandes en insertion) et du Main (EQ de la tranche).
  late final AntiLarsen antiLarsen = AntiLarsen(this);

  /// Los otros aparatos con la app en esta consola: de ahí vienen (o hacia ahí van) los subgrupos.
  late final Devices devices = Devices(this);

  /// Este aparato es la PANTALLA de otro: su id ('' = no).
  String watching = '';
  String watchingName = '';

  /// Qué canal y qué pestaña hay que mostrar ('' = la que esté).
  final ValueNotifier<(String, String)> followed = ValueNotifier(('01', ''));

  void watch(Peer peer) {
    watching = peer.id;
    watchingName = peer.name;
    devices.changed();
    notifyListeners();
  }

  void stopWatching() {
    watching = watchingName = '';
    if (console != null) devices.changed();
    notifyListeners();
  }

  /// El fader que se ve al lado es el de la mezcla elegida allá.
  void lookAt(String strip, String tab, [int? inMix]) {
    if (inMix != null && inMix != mix) selectMix(inMix);
    followed.value = (strip, tab);
  }

  /// Redibuja: cambió algo que no está en la configuración.
  void refresh() => notifyListeners();

  /// El último canal que se tocó en el mixer: lo muestran los bloques EQ GRANDE y ESPECTRO.
  /// Va aparte de [revision] para no rearmar las tiras al tocar una.
  final ValueNotifier<String> touched = ValueNotifier('01');

  /// La tira cuyo espectro pide el bloque ESPECTRO o EQ GRANDE (null = ninguno en pantalla).
  /// Al cerrar el detalle del canal, el espectro vuelve a ella.
  String? rtaPinned;

  void pinRta(String? id) {
    if (id == rtaPinned) return;
    rtaPinned = id;
    id == null ? closeRta() : openRta(id);
  }

  RtaPrefs rta = RtaPrefs();

  SharedPreferences? _prefs;
  StreamSubscription<Incoming>? _sub;
  Timer? _saveTimer;

  ConsoleInfo? console;
  String lastIp = '';
  UiConfig config = UiConfig.defaults();

  /// Mezcla que siguen los faders de las entradas.
  int mix = 1;
  String layerId = '';

  /// Faders 5 veces más lentos, para ajustes finos.
  /// 0 = normal, 1 = FINO (mitad de velocidad), 2 = MÁS FINO (el autor, 2026-12-19: "que el fino no
  /// sea tan fino").
  int fineLevel = 0;

  /// MODO FÁCIL (el autor, 2026-12-20): en monitoreo personal o custom se ven solo los subgrupos, los canales
  /// sueltos y el master; un subgrupo nunca se despliega: sus canales se abren en una ventanita encima.
  bool easy = true;
  bool get easyMode => restricted && easy;

  void toggleEasy() {
    easy = !easy;
    _prefs?.setBool('easy', easy);
    notifyListeners();
  }

  bool get fine => fineLevel > 0;

  /// Cuánto se mueven faders y perillas por cada píxel de dedo.
  double get slow => const [1.0, 0.5, 0.2][fineLevel];

  /// Con esto apagado, los MUTE de las tiras no hacen nada (evita accidentes).
  bool mutesEnabled = true;

  final Map<String, GroupBusState> _gs = {};
  final Map<String, TapTempo> _taps = {};
  final Stopwatch _clock = Stopwatch()..start();

  /// Dirección del fader -> canal, para la mezcla actual.
  Map<String, String> _faderToChannel = {};

  /// null = nunca se eligió: va el idioma del aparato.
  bool? savedEnglish;

  /// Cambia el idioma de toda la app, y los nombres de fábrica que nadie renombró.
  void setEnglish(bool on) => setLanguage(on ? 'en' : 'es');

  /// 'es', 'en' o 'fr'.
  void setLanguage(String code) {
    savedEnglish = code == 'en';
    _prefs?.setString('lang', code);
    Lang.code = code;
    config.layers = [for (final l in config.layers) l.copyWith(name: factoryName(l.name))];
    if (!devices.locked) {
      config.groups = [for (final g in config.groups) g.copyWith(name: factoryName(g.name))];
    }
    saveConfig();
  }

  Future<void> load() async {
    final p = _prefs = await SharedPreferences.getInstance();
    final lang = p.getString('lang');
    if (lang != null) {
      Lang.code = lang;
      savedEnglish = lang == 'en';
    }
    lastIp = p.getString('lastIp') ?? '';
    mix = p.getInt('mix') ?? 1;
    lastAccess = AccessMode.values.asNameMap()[p.getString('access')];
    myMixes = {for (final m in p.getStringList('myMixes') ?? const []) int.parse(m)};
    layerId = p.getString('layer') ?? '';
    easy = p.getBool('easy') ?? true;
    final raw = p.getString('config');
    if (raw != null) {
      try {
        config = UiConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        config = UiConfig.defaults();
      }
    }
    Look.current.value = config.look;
    final rawRta = p.getString('rta');
    if (rawRta != null) {
      try {
        rta = RtaPrefs.fromJson(jsonDecode(rawRta) as Map<String, dynamic>);
      } catch (_) {}
    }
    devices.load(p);
    unawaited(_openScenes());
    _indexFaders();
    _loadGroupStates();
    await _sub?.cancel();
    _sub = client.incoming.listen(_onIncoming);
  }

  // ---------- carpeta fuera de la app (iPhone) ----------

  Outside? outside;

  Future<void> _openScenes() async {
    final library = await SceneLibrary.open();
    scenes ??= library;
    if (!keepsOutside || scenes == null || outside != null) return;
    try {
      final o = await Outside.reopen();
      if (o != null) await useOutside(o);
    } catch (_) {
      // Sin esa carpeta (iCloud apagado, la borraron): se sigue con la de adentro.
    }
  }

  /// Solo donde borrar la app se lleva todo y es fácil que pase: iPhone y iPad.
  static bool keepsOutside = Platform.isIOS;

  /// Empieza a usar [o] y deja las dos copias iguales. Devuelve cuántas escenas volvieron.
  Future<int> useOutside(Outside o, {Map<String, dynamic>? settings}) async {
    final library = scenes!;
    final arrived = await o.sync(library.folder);
    if (settings != null) {
      _saveTimer?.cancel();
      _groupsToTell.clear();
      await Outside.restore(_prefs!, settings);
      outside = o;
      await load();
      if (console != null) requestAll();
    }
    outside = o;
    library.onChange = (f) => unawaited(o.mirror(f).catchError((Object _) {}));
    saveOutside();
    notifyListeners();
    return arrived;
  }

  /// Los ajustes, a la carpeta de afuera. Al irse de la app y un rato después de cada cambio.
  void saveOutside() {
    if (outside case final o?) {
      unawaited(o.saveSettings(_prefs!, devices.model).catchError((Object _) {}));
    }
  }

  Timer? _outsideTimer;
  void _outsideSoon() {
    if (outside == null) return;
    _outsideTimer?.cancel();
    _outsideTimer = Timer(const Duration(seconds: 5), saveOutside);
  }

  // ---------- conexión ----------

  Future<bool> connect(String ip) async {
    antiLarsen.stop();
    final info = await client.connect(ip);
    if (info == null) return false;
    // Puede ser otra consola: no arrastrar valores de la anterior.
    params.clear();
    access = null;
    _setModel(info);
    _loadGroupStates();
    console = info;
    unawaited(devices.start(info.name.isEmpty ? info.model : info.name));
    lastIp = ip.trim();
    await _prefs?.setString('lastIp', lastIp);
    requestAll();
    _startRefresh();
    notifyListeners();
    return true;
  }

  /// Una XR16 o XR12 tiene menos canales y salidas: lo guardado de la más grande no se borra, no se muestra.
  void _setModel(ConsoleInfo info) {
    final model = ConsoleModel.current = ConsoleModel.of(info.model);
    myMixes = {...myMixes.where(model.hasMix)};
    if (!model.hasMix(mix)) {
      mix = 0;
      _indexFaders();
    }
  }

  bool get isDemo => client.isDemo;

  /// Entra con una consola de mentira, para probar la app sin la X18.
  Future<void> connectDemo() async {
    antiLarsen.stop();
    devices.stop();
    final info = client.connectDemo(await DemoConsole.load());
    params.clear();
    access = null;
    _setModel(info);
    _loadGroupStates();
    console = info;
    requestAll();
    notifyListeners();
  }

  // ---------- modo de uso ----------

  /// null = todavía no se eligió (recién conectada).
  AccessMode? access;
  AccessMode? lastAccess;

  /// Las mezclas que se pueden tocar en los modos de monitoreo.
  Set<int> myMixes = {};

  /// Solo mezclas de monitoreo: nada que cambie lo que escuchan los demás.
  bool get restricted => access == AccessMode.personal || access == AccessMode.custom;
  bool allows(int m) => !restricted || myMixes.contains(m);

  void enter(AccessMode mode, [Set<int> mixes = const {}]) {
    if (mode != AccessMode.full && mixes.isEmpty) return;
    access = lastAccess = mode;
    if (mode != AccessMode.full) myMixes = {...mixes};
    _prefs?.setString('access', mode.name);
    _prefs?.setStringList('myMixes', [for (final m in myMixes) '$m']);
    gainMode = false;
    fineLevel = 0;
    // El mixer completo abre siempre en LR, no en el monitor que quedó elegido la vez anterior (el autor, 2026-12-22).
    if (mode == AccessMode.full) {
      selectMix(0);
      unawaited(antiLarsen.autoStart());
    } else {
      allows(mix) ? notifyListeners() : selectMix((myMixes.toList()..sort()).first);
    }
    devices.changed();
  }

  void leaveMode() {
    access = null;
    watching = watchingName = '';
    devices.changed();
    notifyListeners();
  }

  void disconnect() {
    antiLarsen.stop();
    _refresh?.cancel();
    closeRta();
    _saveNow();
    devices.stop();
    watching = watchingName = '';
    params.stop();
    client.disconnect();
    meters.clear();
    spectrum.clear();
    console = null;
    access = null;
    notifyListeners();
  }

  /// Al volver a la app (el teléfono se bloqueó, etc.).
  Future<void> resume() async {
    if (console == null) return;
    await client.resume();
    await devices.resume();
    if (console != null) requestAll();
  }

  /// Lee la consola entera. Primero lo que más urge: niveles, efectos y mutes.
  void requestAll() {
    params.request([
      ..._mixAddresses(),
      for (var n = 1; n <= kFxSlots; n++) ...[fxTypeAddress(n), ..._fxParams(n)],
      for (var n = 1; n <= 4; n++) '/config/mute/$n',
      '/-snap/index',
      if (!ConsoleModel.current.usb) ...['/-stat/tape/state', '/-stat/usbmounted'],
      for (final pair in const ['1-2', '3-4', '5-6']) '/config/buslink/$pair',
      for (final id in kConsoleStrips) ...[
        nameAddress(id),
        colorAddress(id),
        onAddress(id),
        faderAddress(id, 0),
        ?panAddress(id, 0, stereoMix: true),
        ?soloAddress(id),
      ],
      for (final id in kConsoleStrips) ...processingAddresses(id),
    ]);
    // Las demás mezclas, de fondo: al elegir una ya se sabe todo y aparece al instante.
    params.requestLater([
      for (var m = 1; m <= kMixCount; m++)
        if (m != mix) ..._mixAddresses(m),
    ]);
  }

  List<String> _mixAddresses([int? other]) {
    final m = other ?? mix;
    return [
      for (final ch in kInputs) ...[
        faderAddress(ch, m),
        ?subgroupAddress(ch, m),
        ?panAddress(ch, m, stereoMix: isStereo(m)),
      ],
    ];
  }

  /// true = el canal entra a ese bus como subgrupo; null = no se sabe o no corresponde.
  bool? inSubgroup(String id, int mix) {
    final a = isGroup(id) || id == kBlank ? null : subgroupAddress(id, mix);
    final v = a == null ? null : params.integer(a);
    return v == null ? null : v != 0;
  }

  void toggleSubgroup(String id, int mix) {
    final now = inSubgroup(id, mix);
    if (now == null) return;
    // Con los buses en estéreo van juntos los dos del par.
    for (final m in [mix, if (isStereo(mix)) mix + 1]) {
      if (inSubgroup(id, m) != null) params.setInteger(subgroupAddress(id, m)!, now ? 0 : 1);
    }
    notifyListeners();
  }

  /// Las tiras de la capa tal como se ven. Junto a los canales, el LR es 'el master': con
  /// Mix 1 elegido es el master de Mix 1. En una capa de salidas, el LR es siempre el LR.
  List<String> get shownStrips => [for (final x in shown) x.id];

  /// Un subgrupo que está en la capa se lleva sus canales: desplegado, se ven a su lado;
  /// plegado, no se ven.
  List<Shown> get shown {
    final has = ConsoleModel.current.has;
    return _allShown.where((x) => isGroup(x.id) || x.id == kBlank || has(x.id)).toList();
  }

  List<Shown> get _allShown {
    final strips = layer.strips;
    if (gainMode) {
      // Solo lo que tiene ganancia; si la capa no tiene nada de eso, todas las entradas.
      final own = strips.where((id) => isMic(id) || id == 'aux').toList();
      return [
        for (final (i, id) in (own.isEmpty ? [...kMicChannels, 'aux'] : own).indexed) Shown(id, i),
      ];
    }
    if (easyMode) return _easyShown();
    final follows = mix != 0 && strips.any((id) => isInput(id) || isGroup(id));
    // En la capa Subgrupos están siempre: desde ahí se prenden y apagan.
    final mixer = layerHasChannels;
    // Uno vacío no aparece en el mixer: quien no sabe que hay subgrupos no se topa con ellos (el autor, 2026-12-22).
    bool off(String id) =>
        mixer && isGroup(id) && (!groupInMixer(id) || (groupOf(id)?.channels.isEmpty ?? true));
    // Estar en un subgrupo NO cambia un canal de lugar (el autor, 2026-12-22: "no se pueden entreverar los
    // canales por eso"): plegado se esconde, desplegado está en su lugar de la capa.
    final folded = {
      for (final id in strips)
        if (isGroup(id) && !off(id) && !layer.open.contains(id)) ...?groupOf(id)?.channels,
    };
    final last = config.groupLast;
    return [
      for (final (i, id) in strips.indexed)
        if (!folded.contains(id) && !off(id) && (!restricted || _isMine(id))) ...[
          if (last) ..._members(id, i),
          Shown(follows && id == 'lr' ? mixStrip(mix) : id, i),
          if (!last) ..._members(id, i),
        ],
    ];
  }

  /// Modo fácil: primero los subgrupos que tienen canales, después los canales que no están en ninguno
  /// (en el orden de la capa) y al final el master de la mezcla.
  List<Shown> _easyShown() {
    final groups = [
      for (final g in config.groups)
        if (g.channels.isNotEmpty) g,
    ];
    final grouped = {for (final g in groups) ...g.channels};
    final loose = [
      for (final id in [...layer.strips, ...kMicChannels, 'aux'])
        if (isInput(id) && !grouped.contains(id)) id,
    ].toSet();
    final ids = [for (final g in groups) groupStrip(g.id), ...loose, mix == 0 ? 'lr' : mixStrip(mix)];
    return [for (final (i, id) in ids.indexed) Shown(id, i)];
  }

  /// Los canales de un subgrupo desplegado que no están en la capa (como en Subgrupos): van a su lado.
  Iterable<Shown> _members(String id, int at) => isGroup(id) && layer.open.contains(id)
      ? (groupOf(id)?.channels ?? const <String>[])
            .where((ch) => !layer.strips.contains(ch))
            .map((ch) => Shown(ch, at, id))
      : const [];

  /// Elige de qué lado de sus canales va el fader de cada subgrupo, y lo pone ahí. Los canales no se mueven.
  void setGroupLast(bool last) {
    config.groupLast = last;
    var strips = layer.strips;
    for (final id in layer.strips.where(isGroup)) {
      final own = groupOf(id)?.channels ?? const <String>[];
      strips = _beside(strips, id, own);
    }
    updateLayer(layer.copyWith(strips: strips));
  }

  /// Los canales de la capa del 1 al 16 (y el 17-18), por si quedaron salteados.
  void sortChannels() => updateLayer(layer.inOrder(config.groups, last: config.groupLast));

  bool get layerHasChannels => layer.strips.any(isInput);

  bool groupInMixer(String id) => config.showGroups && (groupOf(id)?.inMixer ?? false);

  /// Pone o saca un subgrupo del mixer. No cambia nada en la consola.
  void toggleInMixer(String id) {
    final g = groupOf(id);
    if (g == null) return;
    if (!config.showGroups) {
      // Estaban todos ocultos: aparece solo este.
      config.showGroups = true;
      for (final x in config.groups) {
        x.inMixer = x == g;
      }
    } else {
      g.inMixer = !g.inMixer;
    }
    saveConfig();
  }

  /// Todos los subgrupos elegidos, de una vez.
  void toggleShowGroups() {
    config.showGroups = !config.showGroups;
    if (config.showGroups && !config.groups.any((g) => g.inMixer)) {
      for (final g in config.groups) {
        g.inMixer = true;
      }
    }
    saveConfig();
  }

  static bool _isMine(String id) => isInput(id) || isGroup(id) || id == 'lr' || id == kBlank;

  bool isOpen(String group) => layer.open.contains(group);

  void toggleOpen(String group) {
    final open = {...layer.open};
    if (!open.remove(group)) open.add(group);
    updateLayer(layer.copyWith(open: open));
  }

  /// Mueve una columna de lugar, contando como se ven en [shown]. Un subgrupo plegado se lleva sus canales;
  /// desplegado se mueve solo el fader (así lo pidió el autor, 2026-12-22).
  void moveShown(int from, int to) {
    // En el modo fácil las columnas son fijas (no hay capa que reordenar).
    if (gainMode || easyMode || from == to) return;
    final list = shown;
    final item = list.removeAt(from);
    list.insert(to, item);
    final group = item.group;
    if (group != null) {
      // Un canal de un subgrupo se ordena adentro del subgrupo.
      if (devices.locked) return;
      final order = [
        for (final x in list)
          if (x.group == group) x.id,
      ];
      config.groups = [
        for (final g in config.groups) g.id == groupIdOf(group) ? g.copyWith(channels: order) : g,
      ];
      return saveConfig();
    }
    final next = list.skip(to + 1).where((x) => x.group == null && x.at != item.at).firstOrNull;
    final strips = layer.strips;
    final id = strips[item.at];
    final own = isGroup(id) && !isOpen(id) ? groupOf(id)?.channels ?? const <String>[] : const <String>[];
    final along = strips.where(own.contains).toList();
    final moved = config.groupLast ? [...along, id] : [id, ...along];
    updateLayer(
      layer.copyWith(
        strips: [
          for (final (i, id) in strips.indexed) ...[if (i == next?.at) ...moved, if (!moved.contains(id)) id],
          if (next == null) ...moved,
        ],
      ),
    );
  }

  // ---------- tiras ----------

  String stripName(String id) {
    if (id == kBlank) return '';
    if (isGroup(id)) return groupOf(id)?.name ?? '';
    final name = params.text(nameAddress(id)) ?? '';
    return name.isNotEmpty ? name : defaultStripName(id);
  }

  static String defaultStripName(String id) {
    final n = id.substring(id.length - 1);
    if (isMic(id)) return 'Ch ${int.parse(id)}';
    if (id == 'aux') return ConsoleModel.current.usb ? 'Aux' : 'USB';
    if (id == 'lr') return 'Main LR';
    if (id.startsWith('rtn')) return 'FX Ret $n';
    if (id.startsWith('fxs')) return 'FX Send $n';
    if (isDca(id)) return 'DCA $n';
    return 'Mix $n';
  }

  Group? groupOf(String stripId) {
    for (final g in config.groups) {
      if (g.id == groupIdOf(stripId)) return g;
    }
    return null;
  }

  /// Color de cinta 1..7. Un grupo toma el de su primer canal con color.
  int stripColor(String id) {
    int own(String s) => (params.integer(colorAddress(s)) ?? 0) & 7;
    if (id == kBlank) return 7;
    if (!isGroup(id)) return own(id) == 0 ? 7 : own(id);
    final g = groupOf(id);
    if (g == null) return 7;
    if (g.color != 0) return g.color;
    for (final ch in g.channels) {
      if (own(ch) != 0) return own(ch);
    }
    return const [1, 6, 3, 2, 5, 4, 7][config.groups.indexOf(g) % 7];
  }

  /// Posición del fader (0..1), o null si todavía no se sabe.
  double? faderLevel(String id) =>
      isGroup(id) ? _glide[groupIdOf(id)] ?? dbToLevel(groupState(groupIdOf(id)).g) : params.number(faderAddress(id, mix));

  void setFader(String id, double level) {
    if (isGroup(id)) {
      setGroup(groupIdOf(id), levelToDb(level));
    } else if (isInput(id)) {
      _writeChannel(id, level);
      _scheduleSave();
    } else {
      params.setNumber(faderAddress(id, mix), level);
    }
  }

  /// true = silenciado, null = no se sabe. El mute de un subgrupo en una mezcla de
  /// monitoreo es solo de esa mezcla; en LR son los mutes de sus canales.
  bool? stripMuted(String id) {
    if (isGroup(id)) {
      return mix == 0 ? groupMuted(id) : groupState(groupIdOf(id)).before != null;
    }
    final on = params.integer(onAddress(id));
    return on == null ? null : on == 0;
  }

  /// true = todos los canales del subgrupo silenciados en la consola.
  bool? groupMuted(String id) {
    final channels = groupOf(id)?.channels ?? const <String>[];
    if (channels.isEmpty) return null;
    final all = channels.map(stripMuted).toSet();
    return all.contains(null) ? null : !all.contains(false);
  }

  void toggleStripMute(String id) {
    if (!mutesEnabled) return;
    if (isGroup(id)) {
      if (mix == 0) return toggleGroupMute(id);
      final st = groupState(groupIdOf(id));
      final before = st.before;
      final now = st.g;
      setGroup(groupIdOf(id), before ?? double.negativeInfinity);
      if (before == null) st.before = now;
      notifyListeners();
      return;
    }
    final now = stripMuted(id);
    // El mute de un canal lo silencia para todos.
    if (now == null || restricted) return;
    params.setInteger(onAddress(id), now ? 1 : 0);
    notifyListeners();
  }

  /// Silencia en la consola todos los canales del subgrupo (en todas las mezclas).
  void toggleGroupMute(String id) {
    final now = groupMuted(id);
    if (!mutesEnabled || now == null || restricted) return;
    for (final ch in groupOf(id)!.channels) {
      params.setInteger(onAddress(ch), now ? 1 : 0);
    }
    notifyListeners();
  }

  /// Un subgrupo está en solo si lo están todos sus canales.
  bool? stripSolo(String id) {
    if (isGroup(id)) {
      final all = [for (final ch in groupOf(id)?.channels ?? const <String>[]) stripSolo(ch)];
      return all.isEmpty || all.contains(null) ? null : all.every((x) => x!);
    }
    final a = soloAddress(id);
    final v = a == null ? null : params.integer(a);
    return v == null ? null : v != 0;
  }

  void toggleSolo(String id) {
    final now = stripSolo(id);
    if (now == null || restricted) return;
    for (final ch in isGroup(id) ? groupOf(id)!.channels : [id]) {
      if (stripSolo(ch) == now) params.setInteger(soloAddress(ch)!, now ? 0 : 1);
    }
    notifyListeners();
  }

  String? stripPanAddress(String id) => isGroup(id) ? null : panAddress(id, mix, stereoMix: isStereo(mix));

  void setPan(String id, double value) {
    final a = stripPanAddress(id);
    if (a == null || params.number(a) == null) return;
    params.setNumber(a, value);
    notifyListeners();
  }

  /// Los faders de la pantalla principal manejan la ganancia de entrada.
  bool gainMode = false;

  void toggleGain() {
    if (restricted) return;
    gainMode = !gainMode;
    notifyListeners();
  }

  Param gainParam(String id) => id == 'aux' ? kLineGain : kHeadampGain;

  String? gainAddress(String id) {
    if (id == 'aux') return ConsoleModel.current.usb ? kAuxGains.first : null;
    final head = headampOf(id);
    return head == null ? null : '$head/gain';
  }

  double? gainLevel(String id) {
    final a = gainAddress(id);
    return a == null ? null : params.number(a);
  }

  void setGain(String id, double value) {
    final now = gainLevel(id);
    if (now == null) return;
    params.setNumber(gainAddress(id)!, value);
    // 17 y 18 son un par: se mueven juntas, sin perder la diferencia que tengan.
    final right = id == 'aux' ? params.number(kAuxGains.last) : null;
    if (right != null) {
      params.setNumber(kAuxGains.last, (right + value - now).clamp(0.0, 1.0).toDouble());
    }
  }

  /// Dirección del previo de la entrada a la que está conectado el canal.
  String? headampOf(String id) {
    if (!isMic(id)) return null;
    final source = params.integer('/ch/$id/config/insrc');
    if (source == null || source < 0 || source > 15) return null;
    return '/headamp/${'${source + 1}'.padLeft(2, '0')}';
  }

  /// Las entradas de línea de las consolas chicas no tienen 48V.
  static bool hasPhantom(String head) =>
      int.parse(head.substring(head.length - 2)) <= ConsoleModel.current.mics;

  ({double db, bool phantom})? preamp(String id) {
    final head = headampOf(id);
    final g = head == null ? null : params.number('$head/gain');
    if (g == null) return null;
    return (db: kHeadampGain.toReal(g), phantom: hasPhantom(head!) && params.integer('$head/phantom') == 1);
  }

  // ---------- espectro (RTA) ----------

  /// Tira que se está mirando, o null.
  String? _rtaStrip;

  /// Otro canal cuyo espectro se mira mientras se ecualiza [_rtaStrip], o null.
  String? rtaOther;

  /// Fuente que tenía la consola antes, para dejarla como estaba.
  int? _rtaOriginal;
  int? _rtaPosOriginal;

  /// La consola informó desde dónde mide: se puede elegir entrada o salida.
  bool get canPickRtaPoint => params.integer(kRtaPos) != null;

  /// Lo que la consola dice que está midiendo, por ejemplo 'Ch14 PRE'.
  String? rtaSourceName;

  /// Número de fuente de la tira. Canales y Aux están verificados por terceros en
  /// una XR18; el resto sigue ese mismo orden y se puede corregir a mano.
  int rtaSourceOf(String id) {
    final fixed = rta.sources[id];
    if (fixed != null) return fixed;
    if (isMic(id)) return int.parse(id) - 1;
    final n = int.tryParse(id.substring(id.length - 1)) ?? 0;
    return switch (id.substring(0, 2)) {
      'au' => 16,
      'rt' => 16 + n,
      'bu' => 20 + n,
      'fx' => 26 + n,
      _ => 31,
    };
  }

  /// Empieza a mirar el espectro de una tira. La consola mide UNA sola fuente a
  /// la vez y es la misma para todas las apps conectadas.
  void openRta(String id) {
    if (id != _rtaStrip) {
      rtaOther = null;
      spectrum.unfreeze();
    }
    _rtaStrip = id;
    client.watchRta(rta.on);
    if (!rta.on || antiLarsen.running) return;
    final pos = params.integer(kRtaPos);
    if (pos == null) {
      params.request([kRtaPos], first: true);
    } else {
      _rtaPosOriginal ??= pos;
      if ((pos != 0) != rta.post) {
        params.setInteger(kRtaPos, rta.post ? 1 : 0);
        spectrum.sourceChanged();
      }
    }
    final now = params.integer(kRtaSource);
    if (now == null) {
      params.request([kRtaSource], first: true); // sigue en _onIncoming
      return;
    }
    _rtaOriginal ??= now;
    final wanted = rtaSourceOf(rtaOther ?? id);
    if (now != wanted) {
      params.setInteger(kRtaSource, wanted);
      spectrum.sourceChanged();
    }
    rtaSourceName = null;
    client.queryNode('-stat/rta');
  }

  /// Mira el espectro de [other] sin salir del canal abierto (null = el propio).
  /// Del canal que se deja queda una foto, para comparar.
  void listenRta(String? other) {
    final id = _rtaStrip;
    if (id == null || other == rtaOther) return;
    if (other == id) return listenRta(null);
    spectrum.freeze(stripName(rtaOther ?? id));
    rtaOther = other;
    openRta(id);
    notifyListeners();
  }

  void closeRta() {
    final pin = rtaPinned;
    if (pin != null) {
      // Un bloque del mixer sigue mirando el espectro: vuelve a esa tira.
      if (_rtaStrip != pin) {
        rtaOther = null;
        spectrum.unfreeze();
        openRta(pin);
      }
      return;
    }
    if (!antiLarsen.running) {
      final before = _rtaOriginal;
      if (before != null && params.integer(kRtaSource) != before) {
        params.setInteger(kRtaSource, before);
      }
      final point = _rtaPosOriginal;
      if (point != null && params.integer(kRtaPos) != point) params.setInteger(kRtaPos, point);
    }
    _rtaStrip = null;
    rtaOther = null;
    _rtaOriginal = _rtaPosOriginal = null;
    rtaSourceName = null;
    client.watchRta(false);
    spectrum.clear();
  }

  /// Cambia una opción del RTA, la guarda y la aplica.
  void updateRta(String id, VoidCallback change) {
    change();
    _prefs?.setString('rta', jsonEncode(rta.toJson()));
    if (!rta.on) spectrum.clear();
    openRta(id);
    notifyListeners();
  }

  // ---------- detalle del canal ----------

  void requestDetail(String id) => params.request(detailAddresses(id), first: true);

  /// Nivel de envío a cualquier mezcla, sea o no la elegida.
  void setSend(String id, int toMix, double level) {
    if (toMix == mix) {
      setFader(id, level); // así los grupos se enteran
    } else {
      params.setNumber(faderAddress(id, toMix), level);
    }
  }

  /// La consola acepta 12 letras sin acentos.
  void renameStrip(String id, String name) {
    const from = 'áéíóúüñÁÉÍÓÚÜÑ', to = 'aeiouunAEIOUUN';
    final plain = [
      for (final c in name.trim().split('')) from.contains(c) ? to[from.indexOf(c)] : c,
    ].join().replaceAll(RegExp(r'[^ -~]'), '');
    params.setText(nameAddress(id), plain.length > 12 ? plain.substring(0, 12) : plain);
  }

  /// Nombre y color de una tira, sea de la consola o un subgrupo. Lo que la consola
  /// todavía no informó no se toca. [color] null = dejarlo como está.
  void editStrip(String id, {required String name, int? color}) {
    final clean = name.trim();
    if (isGroup(id)) {
      if (devices.locked) return;
      setGroups([
        for (final g in config.groups)
          g.id == groupIdOf(id) ? g.copyWith(name: clean.isEmpty ? g.name : clean, color: color) : g,
      ]);
      return;
    }
    final now = params.text(nameAddress(id));
    if (now != null && now != clean) renameStrip(id, clean);
    if (color != null && params.integer(colorAddress(id)) != null) {
      params.setInteger(colorAddress(id), color);
    }
    notifyListeners();
  }

  // ---------- bandas del EQ apagadas ----------

  /// La X18 no tiene encendido por banda. Apagarla es dejarla plana (0 dB, y si era un
  /// corte, campana) y recordar cómo estaba: dirección de la banda -> [tipo, ganancia].
  late final Map<String, List<num>> _bandsOff = _readBandsOff();

  Map<String, List<num>> _readBandsOff() {
    final raw = _prefs?.getString('bandsOff');
    if (raw == null) return {};
    return (jsonDecode(raw) as Map<String, dynamic>).map((k, v) => MapEntry(k, (v as List).cast<num>()));
  }

  static bool _isCut(int type) => type == 0 || type == 5;

  /// Si alguien le volvió a dar ganancia (acá o en otra app), dejó de estar apagada.
  bool bandOff(String id, int band) {
    final b = '${stripBase(id)}/eq/$band';
    final type = params.integer('$b/type');
    final g = params.number('$b/g');
    return _bandsOff.containsKey(b) && type != null && !_isCut(type) && g != null && (g - 0.5).abs() < 0.01;
  }

  void toggleBand(String id, int band) {
    final b = '${stripBase(id)}/eq/$band';
    final type = params.integer('$b/type');
    final g = params.number('$b/g');
    if (type == null || g == null) return;
    if (bandOff(id, band)) {
      final before = _bandsOff.remove(b)!;
      params.setInteger('$b/type', before[0].toInt());
      params.setNumber('$b/g', before[1].toDouble());
    } else {
      _bandsOff[b] = [type, g];
      if (_isCut(type)) params.setInteger('$b/type', 2);
      params.setNumber('$b/g', 0.5);
    }
    _prefs?.setString('bandsOff', jsonEncode(_bandsOff));
    notifyListeners();
  }

  /// En buses y LR hay tres EQ y suena uno solo: 0 paramétrico, 1 gráfico, 2 true EQ.
  /// null = apagado, o todavía no se sabe.
  int? eqInUse(String id) {
    final b = stripBase(id);
    if (params.integer('$b/eq/on') != 1) return null;
    return hasGeq(id) ? params.integer('$b/eq/mode') : 0;
  }

  ChannelCopy? clipboard;

  ChannelCopy _copyOf(String id) {
    final b = stripBase(id);
    return ChannelCopy(stripName(id), {
      for (final s in Section.values)
        for (final p in sectionPaths(id, s)) p: ?params.raw('$b/$p'),
    });
  }

  void copyChannel(String id) => clipboard = _copyOf(id);

  /// Pega las partes pedidas. Una parte se pega entera o no se pega: tiene que
  /// existir igual en las dos tiras y estar leída en las dos.
  /// Devuelve lo que se pegó y los valores de antes, para poder deshacer.
  ({List<Section> done, Map<String, Object> before}) pasteChannel(
    String id,
    ChannelCopy copy,
    Set<Section> parts,
  ) {
    final b = stripBase(id);
    final done = <Section>[];
    final before = <String, Object>{};
    for (final s in Section.values) {
      final paths = sectionPaths(id, s);
      if (!parts.contains(s) || paths.isEmpty) continue;
      if (s == Section.eq && copy.values.containsKey('eq/5/f') != (eqBands(id) > 4)) continue;
      final ready = paths.every((p) {
        final v = copy.values[p];
        return v != null && params.raw('$b/$p')?.runtimeType == v.runtimeType;
      });
      if (!ready) continue;
      for (final p in paths) {
        before['$b/$p'] = params.raw('$b/$p')!;
      }
      restore({for (final p in paths) '$b/$p': copy.values[p]!});
      done.add(s);
    }
    return (done: done, before: before);
  }

  /// Escribe un conjunto de valores (pegar y deshacer).
  void restore(Map<String, Object> values) {
    values.forEach((a, v) {
      params.set(a, v);
      final ch = _faderToChannel[a];
      if (ch != null && v is double) _recomputeTrims(ch, v);
    });
    _scheduleSave();
    notifyListeners();
  }

  Map<String, ChannelCopy> get presets {
    final raw = _prefs?.getString('presets');
    if (raw == null) return const {};
    final all = jsonDecode(raw) as Map<String, dynamic>;
    return {
      for (final k in all.keys.toList()..sort())
        k: ChannelCopy(k, (all[k] as Map<String, dynamic>).cast<String, Object>()),
    };
  }

  void _savePresets(Map<String, ChannelCopy> all) {
    _prefs?.setString('presets', jsonEncode(all.map((k, v) => MapEntry(k, v.values))));
    notifyListeners();
  }

  void savePreset(String name, String id) => _savePresets({...presets, name: _copyOf(id)});
  void deletePreset(String name) => _savePresets({...presets}..remove(name));

  /// Canales cuyo nivel muestra el vúmetro de la tira.
  List<String> meterChannels(String id) => isGroup(id) ? (groupOf(id)?.channels ?? const []) : [id];

  // ---------- mezclas ----------

  bool isStereo(int m) {
    if (m < 1 || m > 6) return false;
    final first = m.isOdd ? m : m - 1;
    return params.integer('/config/buslink/$first-${first + 1}') == 1;
  }

  List<MixOption> get mixOptions => [
    const MixOption(0),
    for (var b = 1; b <= ConsoleModel.current.buses; b++)
      if (!(isStereo(b) && b.isEven)) MixOption(b, stereo: isStereo(b)),
    for (var f = 7; f <= kMixCount; f++) MixOption(f),
  ];

  /// Mezclas a mostrar. La que está en uso aparece siempre.
  List<MixOption> get visibleMixes => [
    for (final o in mixOptions)
      if (restricted ? allows(o.mix) : o.mix == mix || !config.hiddenMixes.contains(o.mix)) o,
  ];

  static String mixStrip(int m) => m == 0 ? 'lr' : (m <= 6 ? 'bus$m' : 'fxs${m - 6}');

  String mixName(int m) {
    final name = params.text(nameAddress(mixStrip(m))) ?? '';
    if (name.isNotEmpty) return name;
    if (m == 0) return 'LR';
    if (m > 6) return 'FX ${m - 6}';
    return isStereo(m) ? 'Mix $m-${m + 1}' : 'Mix $m';
  }

  void setMixVisible(int m, bool visible) {
    visible ? config.hiddenMixes.remove(m) : config.hiddenMixes.add(m);
    Iterable<MixOption> shown() => mixOptions.where((o) => !config.hiddenMixes.contains(o.mix));
    // Siempre tiene que quedar alguna a la vista.
    if (shown().isEmpty) config.hiddenMixes.remove(m);
    if (config.hiddenMixes.contains(mix)) selectMix(shown().first.mix);
    saveConfig();
  }

  /// La tecla de una mezcla: si ya está elegida, vuelve a LR.
  void tapMix(int m) => selectMix(m == mix && !gainMode && allows(0) ? 0 : m);

  void selectMix(int m) {
    if (!allows(m)) return;
    FrameStats.mark('mezcla $mix a $m');
    _saveNow();
    _glide.clear();
    gainMode = false;
    mix = m;
    _indexFaders();
    _loadGroupStates();
    _recomputeAllTrims();
    _prefs?.setInt('mix', m);
    if (console != null) params.request(_mixAddresses(), first: true);
    devices.sendLook();
    notifyListeners();
  }

  void _indexFaders() => _faderToChannel = {for (final ch in kInputs) faderAddress(ch, mix): ch};

  void toggleFine() {
    fineLevel = (fineLevel + 1) % 3;
    notifyListeners();
  }

  void toggleMutesEnabled() {
    mutesEnabled = !mutesEnabled;
    notifyListeners();
  }

  // ---------- personalización ----------

  /// Guarda la configuración y redibuja.
  void saveConfig() {
    _prefs?.setString('config', jsonEncode(config.toJson()));
    Look.current.value = config.look;
    _outsideSoon();
    devices.groupsMaybeChanged();
    notifyListeners();
  }

  /// En los modos de monitoreo, solo las capas que tienen canales o subgrupos.
  List<Layer> get visibleLayers {
    if (!restricted) return config.layers;
    final own = config.layers.where((l) => l.strips.any((id) => isInput(id) || isGroup(id))).toList();
    return own.isEmpty ? [UiConfig.allLayer] : own;
  }

  Layer get layer {
    final all = visibleLayers;
    return all.firstWhere((l) => l.id == layerId, orElse: () => all.first);
  }

  bool get hasAllLayer => config.layers.any((l) => l.id == UiConfig.allId);

  /// Pone o saca la capa con todos los faders.
  void setAllLayer(bool on) {
    if (!on) return removeLayer(UiConfig.allId);
    if (hasAllLayer) return;
    config.layers = [...config.layers, UiConfig.allLayer.withGroups(config.groups)];
    saveConfig();
  }

  void selectLayer(String id) {
    layerId = id;
    _prefs?.setString('layer', id);
    final own = layer.mix;
    if (own >= 0 && own != mix) return selectMix(own);
    notifyListeners();
  }

  /// Cuántas tiras se ven en la capa actual (0 = automático).
  int get stripsWanted => layer.count != 0 ? layer.count : config.stripsPerScreen;

  void setStripsWanted(int n) {
    if (layer.count != 0) return updateLayer(layer.copyWith(count: n));
    config.stripsPerScreen = n;
    saveConfig();
  }

  void updateLayer(Layer l) {
    config.layers = [for (final x in config.layers) x.id == l.id ? l : x];
    saveConfig();
  }

  Layer addLayer() {
    var n = 1;
    while (config.layers.any((l) => l.id == 'l$n')) {
      n++;
    }
    final l = Layer(id: 'l$n', name: t('Capa $n', 'Layer $n'), color: 1 + n % 7, strips: const []);
    config.layers = [...config.layers, l];
    saveConfig();
    return l;
  }

  void removeLayer(String id) {
    if (config.layers.length <= 1) return;
    config.layers = config.layers.where((l) => l.id != id).toList();
    saveConfig();
  }

  /// Pone o saca un canal de un grupo de faders. Está en uno solo: al ponerlo en otro,
  /// sale del que estaba.
  void toggleGroupMember(String groupId, String channel) => setGroups([
    for (final g in config.groups)
      g.id == groupId && !g.channels.contains(channel)
          ? g.copyWith(channels: withChannel(g.channels, channel))
          : g.copyWith(
              channels: [
                for (final c in g.channels)
                  if (c != channel) c,
              ],
            ),
  ]);

  /// Lo pone en su lugar por número, sin desarmar el orden que tenga el subgrupo.
  static List<String> withChannel(List<String> channels, String ch) {
    final n = kInputs.indexOf(ch);
    final at = channels.indexWhere((c) => kInputs.indexOf(c) > n);
    return [...channels]..insert(at < 0 ? channels.length : at, ch);
  }

  /// Con un MAESTRO en otro aparato no hace nada: los subgrupos se arman allá.
  void setGroups(List<Group> newGroups) {
    if (!devices.locked) _putGroups(newGroups);
  }

  /// Un subgrupo que recibe sus primeros canales aparece desplegado y al lado de ellos, sin moverlos.
  void _showFilled(Set<String> wereEmpty) {
    for (final g in config.groups) {
      if (g.channels.isEmpty || !wereEmpty.contains(g.id)) continue;
      final id = groupStrip(g.id);
      config.layers = [
        for (final l in config.layers)
          if (l.strips.contains(id) && l.strips.any(g.channels.contains))
            l.copyWith(strips: _beside(l.strips, id, g.channels), open: {...l.open, id})
          else
            l,
      ];
    }
  }

  List<String> _beside(List<String> strips, String id, List<String> own) =>
      Layer.beside(strips, id, own, last: config.groupLast);

  void _putGroups(List<Group> newGroups) {
    _saveNow();
    final before = {for (final g in config.groups) g.id};
    final empty = {for (final g in config.groups) if (g.channels.isEmpty) g.id};
    final after = {for (final g in newGroups) g.id};
    config.groups = UiConfig.oneGroupEach(newGroups);
    // Los grupos borrados salen de las capas; los nuevos entran en las que ya tengan grupos.
    final added = config.groups.where((g) => !before.contains(g.id)).toList();
    final layers = <Layer>[];
    for (final l in config.layers) {
      final strips = l.strips.where((s) => !isGroup(s) || after.contains(groupIdOf(s))).toList();
      final rest = l.copyWith(strips: strips);
      layers.add(l.strips.any(isGroup) ? rest.withGroups(added) : rest);
    }
    config.layers = layers;
    _showFilled({...empty, for (final g in added) g.id});
    _loadGroupStates();
    _recomputeAllTrims();
    saveConfig();
  }

  /// Pone los subgrupos que mandó el MAESTRO. No toca la consola: cada canal queda donde está.
  void useSharedGroups(List<Group> groups) {
    final old = {for (final g in config.groups) g.id: g};
    // Los que acá estaban vacíos o no estaban: van al lado de sus canales, desplegados.
    final fresh = [
      for (final g in groups)
        if (g.channels.isNotEmpty && (old[g.id]?.channels.isEmpty ?? true)) g,
    ];
    _putGroups([for (final g in groups) g.copyWith(inMixer: old[g.id]?.inMixer ?? true)]);
    if (fresh.isEmpty) return;
    final ids = {for (final g in fresh) groupStrip(g.id)};
    config.layers = [
      for (final l in config.layers)
        l.strips.any(isInput) && l.strips.any(ids.contains)
            ? l.copyWith(strips: l.strips.where((x) => !ids.contains(x)).toList()).withGroups(fresh)
            : l,
    ];
    saveConfig();
  }

  /// Dónde está el fader de cada subgrupo en cada mezcla: (mezcla, subgrupo, estado).
  List<(int, String, Map<String, dynamic>)> groupStates() {
    _saveNow();
    return [
      for (final g in config.groups)
        for (var m = 0; m <= kMixCount; m++)
          if (_prefs?.getString(_groupKey(g.id, m)) case final raw?)
            (m, g.id, jsonDecode(raw) as Map<String, dynamic>),
    ];
  }

  /// Movieron el fader de un subgrupo en otro aparato. Los canales ya los avisó la consola: acá solo
  /// se acomoda el fader del subgrupo. [live] = todavía lo están moviendo: no se guarda, el último aviso sí.
  void useGroupState(int inMix, String id, Map<String, dynamic> state, {bool live = false}) {
    if (live && inMix != mix) return;
    final mine = _groupMoved[id];
    if (inMix == mix &&
        mine != null &&
        DateTime.now().difference(mine) < const Duration(milliseconds: 1500)) {
      return; // lo están moviendo acá
    }
    final st = GroupBusState.fromJson(state);
    if (!live) _prefs?.setString(_groupKey(id, inMix), jsonEncode(st.toJson()));
    if (inMix != mix) return;
    _glide[id] = faderLevel(groupStrip(id))!;
    _gs[id] = st;
    _recomputeAllTrims();
    _gliding ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _glideStep());
    if (!live) notifyListeners();
  }

  /// Faders de subgrupo que mueven en otro aparato: dónde se ven mientras van hacia el último aviso, para que se deslicen
  /// parejo y no a saltitos (el autor, 2026-12-23).
  final Map<String, double> _glide = {};
  Timer? _gliding;

  void _glideStep() {
    for (final id in [..._glide.keys]) {
      final to = dbToLevel(groupState(id).g);
      final left = to - _glide[id]!;
      left.abs() < 0.001 ? _glide.remove(id) : _glide[id] = _glide[id]! + left * 0.3;
    }
    if (_glide.isEmpty) {
      _gliding?.cancel();
      _gliding = null;
    }
    _paramsChanged(); // solo se rearma la tira del subgrupo
  }

  void setShortcuts(List<Shortcut> list) {
    config.shortcuts = list;
    saveConfig();
  }

  void updateShortcut(Shortcut s) => setShortcuts([for (final x in config.shortcuts) x.id == s.id ? s : x]);

  void _applyConfig(UiConfig c) {
    _saveNow();
    config = c;
    _loadGroupStates();
    _recomputeAllTrims();
    saveConfig();
    if (devices.locked) useSharedGroups(devices.copy!.groups);
  }

  void resetConfig() => _applyConfig(UiConfig.defaults());

  /// Configuraciones guardadas con nombre.
  Map<String, dynamic> get _setups {
    final raw = _prefs?.getString('setups');
    return raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
  }

  List<String> get setupNames => _setups.keys.toList()..sort();

  void saveSetup(String name) {
    _prefs?.setString('setups', jsonEncode(_setups..[name] = config.toJson()));
    notifyListeners();
  }

  void deleteSetup(String name) {
    _prefs?.setString('setups', jsonEncode(_setups..remove(name)));
    notifyListeners();
  }

  void loadSetup(String name) {
    final j = _setups[name];
    if (j != null) _applyConfig(UiConfig.fromJson(j as Map<String, dynamic>));
  }

  // ---------- atajos ----------

  String targetName(String base) {
    for (final id in kConsoleStrips) {
      if (stripBase(id) == base) return stripName(id);
    }
    return base;
  }

  String shortcutLabel(Shortcut s) {
    if (s.label.isNotEmpty) return s.label;
    switch (s.kind) {
      case ShortcutKind.tap:
        return 'TAP FX ${s.target}';
      case ShortcutKind.mute:
        return targetName(s.target);
      case ShortcutKind.muteGroup:
        return 'Mute grp ${s.target}';
      case ShortcutKind.bus:
        return mixName(s.number);
      case ShortcutKind.layer:
        final l = config.layers.where((l) => l.id == s.target);
        return l.isEmpty ? t('Capa borrada', 'Deleted layer') : l.first.name;
      case ShortcutKind.subgroupMute:
        return groupOf(groupStrip(s.target))?.name ?? t('Subgrupo borrado', 'Deleted subgroup');
      case ShortcutKind.effects:
        return fxEffect(s.number)?.name ?? 'FX ${s.target}';
      case ShortcutKind.channel:
        return stripName(s.target);
      case ShortcutKind.soloOff:
        return t('Quitar solos', 'Clr Solo');
      case ShortcutKind.fine:
        return t('Fino', 'Fine');
      case ShortcutKind.setup:
        return s.target;
    }
  }

  /// En canales 1 = sonando; en los grupos de mute 1 = silenciado.
  static int _muteToValue(String address, bool muted) => muted == address.startsWith('/config/mute/') ? 1 : 0;

  /// true = silenciado, false = sonando, null = la consola no contestó todavía.
  bool? isMuted(Shortcut s) {
    final a = s.muteAddress;
    final v = a == null ? null : params.integer(a);
    return v == null ? null : v == _muteToValue(a!, true);
  }

  void toggleMute(Shortcut s) {
    final now = isMuted(s);
    if (now == null) return; // sin saber cómo está, no tocar nada
    final a = s.muteAddress!;
    params.setInteger(a, _muteToValue(a, !now));
    notifyListeners();
  }

  /// Hay algún solo puesto.
  bool get anySolo => kConsoleStrips.any((id) => stripSolo(id) == true);

  void clearSolos() {
    for (final id in kConsoleStrips) {
      if (stripSolo(id) == true) params.setInteger(soloAddress(id)!, 0);
    }
    notifyListeners();
  }

  // ---------- efectos ----------

  int? fxType(int slot) => params.integer(fxTypeAddress(slot));
  FxType? fxEffect(int slot) => fxTypeAt(fxType(slot));

  List<String> _fxParams(int slot) => [
    for (var i = 0; i < (fxEffect(slot)?.params.length ?? 0); i++) fxParamAddress(slot, i),
  ];

  /// Dirección del tiempo de delay, o null si ese efecto no tiene.
  String? delayTimeAddress(int slot) {
    final i = fxEffect(slot)?.timeIndex;
    return i == null ? null : fxParamAddress(slot, i);
  }

  bool isDelay(int slot) => delayTimeAddress(slot) != null;

  double? delayMs(int slot) {
    final a = delayTimeAddress(slot);
    final v = a == null ? null : params.number(a);
    return v == null ? null : delayValueToMs(v);
  }

  /// Cambió el efecto: los mismos números de parámetro ahora son otra cosa.
  void _forgetFx(int slot) => params.forget([for (var i = 0; i < 64; i++) fxParamAddress(slot, i)]);

  /// Carga otro efecto en la ranura. La consola lo pone con sus valores de fábrica.
  void setFxType(int slot, int type) {
    if (fxType(slot) == null || fxType(slot) == type) return;
    params.setInteger(fxTypeAddress(slot), type);
    _forgetFx(slot);
    notifyListeners();
    // Un momento para que la consola termine de cambiarlo antes de preguntarle.
    Timer(const Duration(milliseconds: 300), () {
      if (console != null) params.request(_fxParams(slot), first: true);
    });
  }

  Map<String, dynamic> get _fxPresets {
    final raw = _prefs?.getString('fxPresets');
    return raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
  }

  /// Presets del usuario para ese efecto.
  List<String> fxPresetNames(String code) => [
    for (final e in _fxPresets.entries)
      if ((e.value as Map)['code'] == code) e.key,
  ]..sort();

  /// false = todavía no se leyeron todos los valores, o ese nombre es de otro efecto.
  bool saveFxPreset(String name, int slot) {
    final fx = fxEffect(slot);
    final values = [for (final a in _fxParams(slot)) params.raw(a)];
    final other = _fxPresets[name] as Map<String, dynamic>?;
    if (fx == null || values.contains(null) || (other != null && other['code'] != fx.code)) {
      return false;
    }
    _prefs?.setString('fxPresets', jsonEncode(_fxPresets..[name] = {'code': fx.code, 'values': values}));
    notifyListeners();
    return true;
  }

  void deleteFxPreset(String name) {
    _prefs?.setString('fxPresets', jsonEncode(_fxPresets..remove(name)));
    notifyListeners();
  }

  /// Devuelve los valores de antes, para poder deshacer.
  Map<String, Object> loadFxPreset(String name, int slot) {
    final p = _fxPresets[name] as Map<String, dynamic>?;
    if (p == null || p['code'] != fxEffect(slot)?.code) return const {};
    final before = <String, Object>{};
    final after = <String, Object>{};
    for (final (i, v) in (p['values'] as List).indexed) {
      final a = fxParamAddress(slot, i);
      final now = params.raw(a);
      if (now == null || now.runtimeType != v.runtimeType) continue;
      before[a] = now;
      after[a] = v as Object;
    }
    restore(after);
    return before;
  }

  /// Un toque del botón TAP. Desde el segundo toque manda el tiempo.
  /// Si en esa ranura no hay un delay no manda nada: pisaría otro efecto.
  void tap(Shortcut s, {int? nowMs}) {
    final slot = s.number;
    final address = delayTimeAddress(slot);
    if (address == null || params.number(address) == null) {
      client.query(fxTypeAddress(slot));
      return;
    }
    final beat = _taps.putIfAbsent(s.id, TapTempo.new).tap(nowMs ?? _clock.elapsedMilliseconds);
    if (beat == null) return;
    params.setNumber(address, delayMsToValue(fitDelayMs(beat * s.note.factor)));
    notifyListeners();
  }

  // ---------- grupos ----------

  /// Subgrupos movidos acá: cuándo, y cuáles falta avisarles a los otros aparatos.
  final Map<String, DateTime> _groupMoved = {};
  final Set<String> _groupsToTell = {};

  /// Último aviso en vivo: mientras se arrastra, los demás lo ven moverse (el autor, 2026-12-23), 20 veces por segundo.
  final Stopwatch _live = Stopwatch()..start();
  static const _liveEvery = Duration(milliseconds: 50);

  GroupBusState groupState(String id) => _gs.putIfAbsent(id, GroupBusState.new);

  /// Mueve el fader de un grupo a [newG] dB, en la mezcla actual.
  void setGroup(String groupId, double newG) {
    final group = config.groups.firstWhere((g) => g.id == groupId);
    final st = groupState(groupId);
    final oldG = st.g;
    st.g = newG;
    final wasMuted = st.before != null;
    st.before = null;
    _glide.remove(groupId);
    _groupMoved[groupId] = DateTime.now();
    _groupsToTell.add(groupId);
    for (final ch in group.channels) {
      // Sin saber dónde está no se escribe: podría pegar un salto.
      if (params.number(faderAddress(ch, mix)) == null) continue;
      var trim = st.trims[ch];
      if (trim == null) {
        final lv = params.number(faderAddress(ch, mix));
        if (lv == null || isOff(oldG)) continue; // todavía no sabemos su nivel
        trim = levelToDb(lv) - oldG;
        st.trims[ch] = trim;
      }
      _writeChannel(ch, dbToLevel(applyGroup(trim, newG)), exceptGroup: groupId);
    }
    if (!isDemo && _live.elapsed >= _liveEvery) {
      _live.reset();
      devices.sendState(mix, groupId, st.toJson(), live: true);
    }
    _scheduleSave();
    // Se rearman solo su tira y las de sus canales, no las 18: en la BLU cada paso llevaba 33 ms.
    wasMuted ? notifyListeners() : _paramsChanged();
  }

  void _writeChannel(String ch, double level, {String? exceptGroup}) {
    params.setNumber(faderAddress(ch, mix), level);
    _recomputeTrims(ch, level, exceptGroup: exceptGroup);
  }

  /// Un canal cambió por fuera de este grupo: actualizar su trim en los grupos
  /// que lo contienen, para que el fader de grupo no "pise" ese cambio.
  void _recomputeTrims(String ch, double level, {String? exceptGroup}) {
    final db = levelToDb(level);
    for (final g in config.groups) {
      if (g.id == exceptGroup || !g.channels.contains(ch)) continue;
      final st = groupState(g.id);
      if (isOff(st.g)) continue; // con el grupo en -inf se conserva el trim guardado
      st.trims[ch] = isOff(db) ? double.negativeInfinity : db - st.g;
    }
  }

  void _recomputeAllTrims() {
    _faderToChannel.forEach((address, ch) {
      final lv = params.number(address);
      if (lv != null) _recomputeTrims(ch, lv);
    });
  }

  // ---------- escenas, snapshots y links ----------

  /// Escenas guardadas en este aparato; null = acá no se puede.
  SceneLibrary? scenes;

  /// Escribe los cambios de una escena y los comprueba. Devuelve las direcciones que no
  /// quedaron, o null si se cortó la conexión.
  Future<List<String>?> applyScene(Map<String, Object> changes, {void Function(double)? onProgress}) async {
    final prefixes = {for (final a in changes.keys) a.substring(0, a.lastIndexOf('/'))};
    // '/ch/01/mix/fader' está en el nodo '/ch/01/mix', y '/ch/01/config/name' en '/ch/01/config'.
    final nodes = [
      for (final n in await sceneNodes())
        // Los parámetros de un efecto no se entienden sin saber qué efecto es.
        if (prefixes.contains(n) || prefixes.contains('$n/par')) n,
    ];
    final wrong = await SceneTransfer(this).write(changes, nodes, onProgress: onProgress);
    if (console != null) _consoleChanged();
    return wrong;
  }

  /// Cambió media consola: leer todo de nuevo.
  void _consoleChanged() {
    for (var n = 1; n <= kFxSlots; n++) {
      _forgetFx(n);
    }
    requestAll();
    // Con todo leído, los subgrupos toman como propios los niveles nuevos.
    Timer(const Duration(seconds: 2), () {
      if (console == null) return;
      _recomputeAllTrims();
      _scheduleSave();
      notifyListeners();
    });
  }

  void loadSnapshot(int n) {
    client.setInt('/-snap/load', n);
    params.request(['/-snap/index']);
    Timer(const Duration(milliseconds: 700), () {
      if (console != null) _consoleChanged();
    });
  }

  void saveSnapshot(int n, String name) {
    client.setInt('/-snap/save', n);
    Timer(const Duration(milliseconds: 300), () {
      if (console == null) return;
      params.setText(snapNameAddress(n), name);
      params.request(['/-snap/index']);
    });
  }

  /// Une o separa un par. La consola puede copiar ajustes de uno a otro: releer.
  void setLink(String address, int value) {
    params.setInteger(address, value);
    Timer(const Duration(milliseconds: 500), () {
      if (console != null) _consoleChanged();
    });
  }

  // ---------- la consola en palabras ----------

  /// Lo último que contestó la consola a cada /node, sin la barra del principio.
  final Map<String, String> nodes = {};

  /// Pide un nodo y redibuja cuando llega (por ejemplo 'ch/01/insert' -> 'OFF Fx1A').
  void askNode(String path) {
    client.queryNode(path);
    Timer(const Duration(milliseconds: 250), () {
      if (console != null) notifyListeners();
    });
  }

  // ---------- mensajes de la consola ----------

  void _onIncoming(Incoming inc) {
    final host = client.host;
    if (host == null || inc.from.address != host.address) return;
    final a = inc.message.address;
    if (inc.message.args.isEmpty) return;
    final v = inc.message.args.first;

    if (v is Uint8List) {
      if (a == kMeterBank) meters.onBlob(v);
      if (a == kDynBank) meters.onDynBlob(v);
      if (a == kRtaBank) antiLarsen.onRta(v);
      // Une seule source de RTA dans la console : pendant l'anti-larsen, elle lui appartient.
      if (a == kRtaBank && _rtaStrip != null && rta.on && !antiLarsen.running) spectrum.onBlob(v);
      return;
    }
    if (a == 'node' || a == '/node') {
      // '/ch/01/insert OFF Fx1A': camino y texto.
      final node = RegExp(r'^/?(\S+)\s*(.*)').firstMatch('$v'.trim());
      if (node != null) {
        nodes[node[1]!] = node[2]!;
      }
      final name = RegExp(r'^/?-stat/rta\s+(.+)').firstMatch('$v')?.group(1)?.trim();
      if (name != null) {
        rtaSourceName = name.replaceAll('"', '');
        notifyListeners();
      }
      return;
    }
    if (client.recentlySent(a)) return; // eco de lo que mandamos

    // Cargaron un snapshot o escena desde otro lado: releer todo.
    final otherScene = a == '/-snap/index' && params.integer(a) != null && params.integer(a) != v;
    final newEffect = a.startsWith('/fx/') && a.endsWith('/type') && params.integer(a) != v;
    final firstRta = (a == kRtaSource || a == kRtaPos) && params.integer(a) == null;
    params.receive(a, v);
    if (otherScene) _consoleChanged();
    if (newEffect) {
      final slot = int.parse(a.split('/')[2]);
      _forgetFx(slot);
      params.request(_fxParams(slot), first: true);
    }
    if (a == kRtaSource || a == kRtaPos) {
      if (firstRta && _rtaStrip != null) {
        openRta(_rtaStrip!);
      } else if (_rtaStrip != null) {
        // Otra app cambió la fuente: mostrar cuál es, sin pelearse.
        spectrum.sourceChanged();
        client.queryNode('-stat/rta');
      }
    }

    final ch = _faderToChannel[a];
    if (ch != null && v is double) {
      _recomputeTrims(ch, v);
      _scheduleSave();
    }
    if (a.startsWith('/config/buslink/') && isStereo(mix)) {
      // En un par linkeado se trabaja siempre desde la mezcla impar.
      if (mix.isEven) {
        if (restricted) myMixes.add(mix - 1);
        selectMix(mix - 1);
      } else {
        params.request(_mixAddresses());
      }
    }
  }

  // ---------- guardado ----------

  /// Lo que se mueve en DEMO se guarda aparte de lo de la consola real.
  String _groupKey(String id, [int? inMix]) => '${isDemo ? 'demo_' : ''}gs_${inMix ?? mix}_$id';

  /// Los subgrupos como están ahora (cuáles son y dónde está su fader en cada mezcla), para
  /// guardarlos con una escena. Solo las escenas guardadas desde la app los llevan (el autor,
  /// 2026-12-18): a las de X AIR o Mixing Station se los arma él a mano.
  String sceneGroups() {
    _saveNow();
    final faders = <String, Map<String, double?>>{};
    for (final g in config.groups) {
      for (var m = 0; m <= kMixCount; m++) {
        final raw = _prefs?.getString(_groupKey(g.id, m));
        if (raw == null) continue;
        try {
          final st = GroupBusState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
          (faders[g.id] ??= {})['$m'] = isOff(st.g) ? null : st.g;
        } catch (_) {}
      }
    }
    return jsonEncode({
      'orden': 1, // desde acá, el orden guardado es el que eligió la persona
      'groups': [for (final g in config.groups) g.toJson()],
      'faders': faders,
      // Dónde está cada columna (el autor había puesto Batería después de las guitarras).
      'layers': {
        for (final l in config.layers) l.id: {'strips': l.strips, 'open': l.open.toList()},
      },
    });
  }

  /// Saca los canales de todos los subgrupos (quedan sus nombres). Al cargar una escena que no trae subgrupos: los
  /// números de canal de la anterior metían voces en Batería (el autor, 2026-12-22).
  void emptyGroups() {
    if (devices.locked) return;
    setGroups([for (final g in config.groups) g.copyWith(channels: const [])]);
    for (final g in config.groups) {
      for (var m = 0; m <= kMixCount; m++) {
        _prefs?.remove(_groupKey(g.id, m));
      }
    }
    _gs.clear();
    _loadGroupStates();
    saveConfig();
  }

  /// Vuelve a poner los subgrupos de una escena. Los canales ya están como dice la escena, así que
  /// cada canal queda donde está y el subgrupo arranca desde ahí.
  void applySceneGroups(String raw) {
    if (devices.locked) return;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final groups = [
      for (final g in (j['groups'] as List? ?? const [])) Group.fromJson(g as Map<String, dynamic>),
    ];
    final faders = (j['faders'] as Map?) ?? const {};
    _saveNow();
    final p = _prefs;
    for (final g in groups) {
      final byMix = (faders[g.id] as Map?) ?? const {};
      for (var m = 0; m <= kMixCount; m++) {
        if (!byMix.containsKey('$m')) {
          p?.remove(_groupKey(g.id, m));
          continue;
        }
        final v = byMix['$m'];
        final st = GroupBusState()..g = v == null ? double.negativeInfinity : (v as num).toDouble();
        p?.setString(_groupKey(g.id, m), jsonEncode(st.toJson()));
      }
    }
    // Lo que hay en memoria es de los subgrupos de antes: que no pise lo recién escrito.
    _gs.clear();
    setGroups(groups);
    // El orden de las columnas y qué subgrupos estaban desplegados, en cada capa que siga existiendo.
    final saved = (j['layers'] as Map?) ?? const {};
    config.layers = [
      for (final l in config.layers)
        if (saved[l.id] case final Map w)
          l.copyWith(
            strips: (w['strips'] as List).cast<String>(),
            open: {...(w['open'] as List? ?? const []).cast<String>()},
          )._sortedIf(j['orden'] == null, config)
        else
          l,
    ];
    saveConfig();
    // Aunque sean los mismos subgrupos, sus faders pueden estar en otro lado.
    devices.groupsMaybeChanged(force: true);
  }

  void _loadGroupStates() {
    _gs.clear();
    for (final g in config.groups) {
      final raw = _prefs?.getString(_groupKey(g.id));
      if (raw == null) continue;
      try {
        _gs[g.id] = GroupBusState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _saveNow);
  }

  void _saveNow() {
    _saveTimer?.cancel();
    _saveTimer = null;
    final p = _prefs;
    if (p == null) return;
    _gs.forEach((id, st) {
      final now = jsonEncode(st.toJson());
      if (p.getString(_groupKey(id)) != now) p.setString(_groupKey(id), now);
    });
    _outsideSoon();
    if (_groupsToTell.isEmpty) return;
    final tell = [..._groupsToTell];
    _groupsToTell.clear();
    if (isDemo) return;
    for (final id in tell) {
      if (_gs[id] case final st?) devices.sendState(mix, id, st.toJson());
    }
  }

  @override
  void dispose() {
    _saveNow();
    _outsideTimer?.cancel();
    _gliding?.cancel();
    _refresh?.cancel();
    _sub?.cancel();
    devices.dispose();
    followed.dispose();
    params.dispose();
    super.dispose();
  }
}

/// Las escenas guardadas antes del 2026-12-22 traen los canales corridos por los subgrupos: se ordenan al cargarlas.
extension on Layer {
  Layer _sortedIf(bool old, UiConfig c) => old ? inOrder(c.groups, last: c.groupLast) : this;
}
