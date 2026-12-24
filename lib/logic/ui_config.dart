import 'lang.dart';
import '../x18/strip_ids.dart';
import 'look.dart';
import 'screen_layout.dart';
import 'shortcuts.dart';

/// Un grupo: un nombre y los canales que maneja su fader.
class Group {
  Group({required this.id, required this.name, required this.channels, this.color = 0, this.inMixer = true});

  final String id;
  String name;
  List<String> channels;

  /// Color de cinta (1..7); 0 = el de su primer canal.
  int color;

  /// Se ve en las capas donde están los canales. Si no, sus canales van sueltos.
  bool inMixer;

  Group copyWith({String? name, List<String>? channels, int? color, bool? inMixer}) => Group(
    id: id,
    name: name ?? this.name,
    channels: channels ?? [...this.channels],
    color: color ?? this.color,
    inMixer: inMixer ?? this.inMixer,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'channels': channels,
    'color': color,
    'inMixer': inMixer,
  };

  static Group fromJson(Map<String, dynamic> j) => Group(
    id: j['id'] as String,
    name: j['name'] as String,
    channels: (j['channels'] as List).cast<String>(),
    color: j['color'] as int? ?? 0,
    inMixer: j['inMixer'] as bool? ?? true,
  );
}

/// Una capa: qué tiras se ven juntas y en qué orden.
class Layer {
  const Layer({
    required this.id,
    required this.name,
    required this.color,
    required this.strips,
    this.count = 0,
    this.mix = -1,
    this.open = const {},
  });

  final String id;
  final String name;

  /// Color de cinta de la X18 (1..7).
  final int color;
  final List<String> strips;

  /// Cuántas tiras se ven en esta capa; 0 = lo mismo que en las demás.
  final int count;

  /// Mezcla que se elige sola al entrar a la capa; -1 = la que esté.
  final int mix;

  /// Subgrupos desplegados en esta capa (ids de tira): se ven sus canales al lado.
  final Set<String> open;

  Layer copyWith({String? name, int? color, List<String>? strips, int? count, int? mix, Set<String>? open}) =>
      Layer(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        strips: strips ?? this.strips,
        count: count ?? this.count,
        mix: mix ?? this.mix,
        open: open ?? this.open,
      );

  /// Pone la columna [id] antes (o después, con [last]) de sus canales. Los canales no se mueven.
  static List<String> beside(List<String> strips, String id, List<String> own, {required bool last}) {
    if (!strips.any(own.contains)) return strips;
    final out = strips.where((x) => x != id).toList();
    return out..insert(last ? out.lastIndexWhere(own.contains) + 1 : out.indexWhere(own.contains), id);
  }

  /// Los canales del 1 al 16 y el 17-18, en los lugares que ya ocupan canales, y cada subgrupo al lado de los suyos.
  Layer inOrder(List<Group> groups, {required bool last}) {
    final all = [...kMicChannels, 'aux'];
    final sorted = [for (final id in all) if (strips.contains(id)) id];
    var i = 0;
    var out = [for (final id in strips) sorted.contains(id) && i < sorted.length ? sorted[i++] : id];
    for (final g in groups) {
      if (out.contains(groupStrip(g.id))) out = beside(out, groupStrip(g.id), g.channels, last: last);
    }
    return copyWith(strips: out);
  }

  /// La misma capa con esos subgrupos adentro, cada uno adelante de su primer canal y
  /// desplegado. Los que no tienen canales acá van al final, antes del master.
  Layer withGroups(Iterable<Group> groups) {
    final out = [...strips];
    final opened = {...open};
    for (final g in groups) {
      final id = groupStrip(g.id);
      if (out.contains(id)) continue;
      final first = out.indexWhere(g.channels.contains);
      if (first >= 0) {
        out.insert(first, id);
        opened.add(id);
      } else {
        out.insert(out.isNotEmpty && out.last == 'lr' ? out.length - 1 : out.length, id);
      }
    }
    return copyWith(strips: out, open: opened);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'strips': strips,
    'count': count,
    'mix': mix,
    'open': open.toList(),
  };

  static Layer fromJson(Map<String, dynamic> j) {
    final strips = (j['strips'] as List).cast<String>();
    // Así se llamaba la capa de fábrica hasta el 2026-12-16, y no traía el master.
    final old = j['id'] == 'l2' && j['name'] == 'Grupos';
    return Layer(
      id: j['id'] as String,
      name: old ? t('Subgrupos', 'Subgroups') : j['name'] as String,
      color: j['color'] as int,
      strips: old && !strips.contains('lr') ? [...strips, 'lr'] : strips,
      count: j['count'] as int? ?? 0,
      mix: j['mix'] as int? ?? -1,
      open: {...(j['open'] as List? ?? const []).cast<String>()},
    );
  }
}

/// Lo que puede mostrar cada tira además del nombre y el fader.
enum StripItem {
  gain('Ganancia', 20),
  flags('48V, G, EQ, C', 30),
  sends('Envíos', 62),
  gate('Puerta', 36),
  eq('EQ', 36),
  comp('Compresor', 36),
  mute('Mute', 32),
  solo('Solo', 30),
  pan('Paneo', 24);

  const StripItem(this._label, this.height);
  final String _label;
  String get label => term(_label);
  final double height;

  /// Qué se saca primero cuando la pantalla es baja y el fader no entra.
  static const dropOrder = [sends, gain, gate, comp, eq, flags, pan, solo, mute];
}

/// Teclas del costado que se pueden sacar.
enum PanelKey {
  fine('FINO: faders más lentos'),
  mutes('MUTE: traba los mutes'),
  groups('GRUPOS: muestra u oculta los subgrupos en el mixer'),
  count('VER: cantidad de tiras'),
  gain('GAIN: los faders pasan a ser ganancias'),
  effects('EFECTOS: panel de los 4 efectos');

  const PanelKey(this._label);
  final String _label;
  String get label => term(_label);
}

/// Todo lo que el usuario puede personalizar. Se guarda junto, y también se
/// puede guardar con nombre para tener varias configuraciones.
class UiConfig {
  UiConfig({
    required this.layers,
    required this.groups,
    required this.shortcuts,
    required this.items,
    required this.hiddenItems,
    Set<StripItem>? belowItems,
    required this.hiddenMixes,
    required this.stripsPerScreen,
    this.look = const Look(),
    this.panelLeft = false,
    this.nameBottom = false,
    this.busGroups = false,
    this.keySize = 1,
    this.fadersOnly = false,
    this.grips = true,
    this.showGroups = true,
    this.groupLast = false,
    this.wideLayout,
    this.narrowLayout,
    Set<PanelKey>? hiddenKeys,
    Map<StripItem, int>? itemSizes,
  }) : hiddenKeys = hiddenKeys ?? {},
       belowItems = belowItems ?? {},
       itemSizes = itemSizes ?? {};

  Look look;

  /// Pantalla principal armada a mano con bloques (EDITAR PANTALLA), acostada y parada.
  /// null = como viene.
  ScreenLayout? wideLayout;
  ScreenLayout? narrowLayout;

  /// Teclas de mezclas y capas a la izquierda.
  bool panelLeft;

  /// El nombre de la tira abajo del fader, como en las consolas analógicas.
  bool nameBottom;

  /// Mostrar en CANAL la opción de usar un bus de la consola como grupo. Apagada de
  /// fábrica: el autor usa los buses solo como monitores.
  bool busGroups;

  /// Solo los faders: sin ganancia, 48V, puerta, EQ ni compresor.
  bool fadersOnly;

  /// Los subgrupos junto a los canales, todos de una vez (cada uno tiene además el suyo).
  bool showGroups;

  /// Los canales se despliegan hacia la izquierda: el fader del subgrupo queda al final.
  bool groupLast;

  /// El botón debajo de cada fader: despliega los subgrupos y mueve la columna.
  bool grips;

  /// Ancho de las teclas del costado: 0 angostas, 1 normales, 2 anchas.
  int keySize;
  Set<PanelKey> hiddenKeys;

  /// Alto de cada elemento de la tira: 0 chico, 1 normal (el que no figura), 2 grande.
  Map<StripItem, int> itemSizes;

  double heightOf(StripItem i) => (i.height * const [0.75, 1.0, 1.45][itemSizes[i] ?? 1]).roundToDouble();

  List<Layer> layers;
  List<Group> groups;
  List<Shortcut> shortcuts;

  /// Orden de los elementos de la tira (siempre están todos).
  List<StripItem> items;
  Set<StripItem> hiddenItems;

  /// Piezas que van DEBAJO del fader (el resto, arriba).
  Set<StripItem> belowItems;
  Set<int> hiddenMixes;

  /// Cuántas tiras se ven a la vez (si la capa tiene menos, se reparten); 0 = automático.
  int stripsPerScreen;

  /// Solo para las pruebas y capturas (`flutter_test_config.dart`): subgrupos de una banda de ejemplo.
  static bool sampleGroups = false;

  /// En la PC hay lugar: las letritas (48V, G, EQ, C) vienen a la vista. En tablet y celular, escondidas
  /// (el autor, 2026-12-21). Lo pone `main`; las pruebas corren en Windows y tienen que ver lo de la tablet.
  static bool pc = false;

  static UiConfig defaults() {
    // De fábrica, 4 subgrupos VACÍOS y sin nombre inventado (el autor, 2026-12-20: la prueba gente que no sabe
    // que existen; cada uno los arma y los nombra).
    final groups = sampleGroups
        ? [
            Group(id: 'g1', name: t('Batería', 'Drums'), channels: [for (var n = 1; n <= 8; n++) '0$n']),
            Group(id: 'g2', name: t('Voces', 'Vocals'), channels: ['09', '10', '11']),
            Group(id: 'g3', name: t('Guitarras', 'Guitars'), channels: ['12', '13']),
            Group(id: 'g4', name: t('Bajo y teclados', 'Bass & Keys'), channels: ['14', '15', '16']),
          ]
        : [for (var n = 1; n <= 4; n++) Group(id: 'g$n', name: t('Grupo $n', 'Group $n'), channels: [])];
    return UiConfig(
      groups: groups,
      layers: [
        // Como trabaja el autor: 16 de micro, 17-18 estéreo y el master (el de la mezcla elegida), todo a la vista.
        // Los subgrupos van adelante de sus canales, desplegados.
        Layer(id: 'l1', name: t('Canales', 'Channels'), color: 2, strips: [...kMicChannels, 'aux', 'lr']).withGroups(groups),
        Layer(
          id: 'l2',
          name: t('Subgrupos', 'Subgroups'),
          color: 5,
          strips: [for (final g in groups) groupStrip(g.id), 'lr'],
        ),
        const Layer(id: 'l3', name: 'Aux / FX', color: 4, strips: ['aux', 'rtn1', 'rtn2', 'rtn3', 'rtn4']),
        Layer(id: 'l4', name: t('Salidas', 'Buses'), color: 6, strips: [...kBuses, ...kFxSends, 'lr']),
        Layer(id: 'l5', name: 'DCA', color: 1, strips: kDcas),
        if (pc) allLayer.withGroups(groups),
      ],
      shortcuts: defaultShortcuts(),
      items: [...StripItem.values],
      hiddenItems: pc ? {} : {StripItem.flags, StripItem.sends},
      hiddenMixes: {},
      stripsPerScreen: 0,
    );
  }

  /// La capa con todo lo que tiene fader, para recorrerla deslizando.
  static const allId = 'all';
  static Layer get allLayer => Layer(
    id: allId,
    name: t('Todos', 'All'),
    color: 7,
    strips: [...kInputs, ...kBuses, ...kFxSends, 'lr'],
  );

  /// Un canal va en UN solo subgrupo: si está en varios, queda en el primero.
  static List<Group> oneGroupEach(List<Group> groups) {
    final taken = <String>{};
    return [
      for (final g in groups)
        g.copyWith(
          channels: [
            for (final c in g.channels)
              if (taken.add(c)) c,
          ],
        ),
    ];
  }

  Map<String, dynamic> toJson() => {
    'version': 6,
    'layers': [for (final l in layers) l.toJson()],
    'groups': [for (final g in groups) g.toJson()],
    'shortcuts': [for (final s in shortcuts) s.toJson()],
    'items': [for (final i in items) i.name],
    'hiddenItems': [for (final i in hiddenItems) i.name],
    'belowItems': [for (final i in belowItems) i.name],
    'hiddenMixes': hiddenMixes.toList(),
    'stripsPerScreen': stripsPerScreen,
    'look': look.toJson(),
    'panelLeft': panelLeft,
    'nameBottom': nameBottom,
    'busGroups': busGroups,
    'keySize': keySize,
    'fadersOnly': fadersOnly,
    'grips': grips,
    'showGroups': showGroups,
    'groupLast': groupLast,
    'hiddenKeys': [for (final k in hiddenKeys) k.name],
    'itemSizes': {for (final e in itemSizes.entries) e.key.name: e.value},
    if (wideLayout case final l?) 'wideLayout': l.toJson(),
    if (narrowLayout case final l?) 'narrowLayout': l.toJson(),
  };

  static UiConfig fromJson(Map<String, dynamic> j) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) make) => [
      for (final e in j[key] as List) make(e as Map<String, dynamic>),
    ];
    final known = StripItem.values.asNameMap();
    // En la PC hay lugar: desde la versión 4 el 48V, G, EQ y C se muestran, aunque lo guardado antes los escondiera.
    final showFlags = pc && (j['version'] as int? ?? 1) < 4;
    // Desde la versión 5, en la PC viene la capa con todos los faders.
    final addAll = pc && (j['version'] as int? ?? 1) < 5 && !(j['layers'] as List).any((l) => l['id'] == allId);
    final items = [for (final n in j['items'] as List) ?known[n]];
    final groups = oneGroupEach(list('groups', Group.fromJson));
    var layers = list('layers', Layer.fromJson);
    if (j['version'] == null) {
      // Hasta el 2026-12-17 los subgrupos no se veían junto a los canales.
      layers = [
        for (final l in layers)
          l.strips.where(isMic).length >= 8 && !l.strips.any(isGroup)
              ? l.withGroups(groups.where((g) => g.channels.isNotEmpty))
              : l,
      ];
    }
    // Hasta la versión 5 estar en un subgrupo corría los canales de lugar: se ordenan una vez, del 1 al 18.
    if ((j['version'] as int? ?? 1) < 6) {
      final last = j['groupLast'] as bool? ?? false;
      layers = [for (final l in layers) l.inOrder(groups, last: last)];
    }
    return UiConfig(
      layers: [...layers, if (addAll) allLayer.withGroups(groups)],
      groups: groups,
      shortcuts: list('shortcuts', Shortcut.fromJson),
      // Si una versión nueva suma elementos, aparecen al final.
      items: [...items, ...StripItem.values.where((i) => !items.contains(i) && i != StripItem.sends)]
        ..insertAll(
          items.contains(StripItem.sends) ? 0 : items.indexOf(StripItem.flags) + 1,
          [if (!items.contains(StripItem.sends)) StripItem.sends],
        ),
      belowItems: {for (final n in j['belowItems'] as List? ?? const []) ?known[n]},
      hiddenItems: {
        for (final n in j['hiddenItems'] as List) ?known[n],
        // Desde la versión 3 vienen escondidas: los dibujos ya dicen qué está prendido.
        if ((j['version'] as int? ?? 1) < 3) StripItem.flags,
        // Las barritas de los envíos, como en X AIR Edit: de fábrica solo en la PC.
        if ((j['version'] as int? ?? 1) < 5 && !pc) StripItem.sends,
      }.where((i) => !(showFlags && i == StripItem.flags)).toSet(),
      hiddenMixes: {...(j['hiddenMixes'] as List).cast<int>()},
      stripsPerScreen: j['stripsPerScreen'] as int,
      look: Look.fromJson(j['look'] as Map<String, dynamic>?),
      panelLeft: j['panelLeft'] as bool? ?? false,
      nameBottom: j['nameBottom'] as bool? ?? false,
      busGroups: j['busGroups'] as bool? ?? false,
      keySize: (j['keySize'] as int? ?? 1).clamp(0, 2),
      fadersOnly: j['fadersOnly'] as bool? ?? false,
      grips: j['grips'] as bool? ?? true,
      showGroups: j['showGroups'] as bool? ?? true,
      groupLast: j['groupLast'] as bool? ?? false,
      hiddenKeys: {for (final n in j['hiddenKeys'] as List? ?? const []) ?PanelKey.values.asNameMap()[n]},
      itemSizes: {
        for (final e in (j['itemSizes'] as Map? ?? const {}).entries)
          if (known[e.key] case final i?) i: (e.value as int).clamp(0, 2),
      },
      wideLayout: ScreenLayout.fromJson(j['wideLayout']),
      narrowLayout: ScreenLayout.fromJson(j['narrowLayout']),
    );
  }
}
