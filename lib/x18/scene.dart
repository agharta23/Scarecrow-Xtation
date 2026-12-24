/// Escenas de X-AIR Edit (.scn): una línea por nodo, con el mismo texto que contesta la
/// consola a /node. Comprobado contra la X18 de el autor (fw 1.16, 2026-12-17).
library;

import '../logic/lang.dart';
import '../logic/db_scale.dart';
import 'channel_params.dart';
import 'fx.dart';
import 'fx_types.dart';
import 'strip_ids.dart';

/// Un dato de una línea: a qué dirección va y cómo se lee y se escribe en texto.
class _Field {
  const _Field(this.path, this.read, this.write);
  final String path;

  /// null = ese texto no se entiende.
  final Object? Function(String) read;
  final String Function(Object) write;
}

/// '9k45' = 9450, '-oo' = menos infinito.
double? sceneNumber(String s) {
  if (s == '-oo') return double.negativeInfinity;
  final k = RegExp(r'^(\d+)k(\d*)$').firstMatch(s);
  return k == null
      ? double.tryParse(s)
      : double.parse('${k[1]}.${k[2]!.isEmpty ? 0 : k[2]}') * 1000;
}

_Field _param(Param p, [String? path]) => _Field(path ?? p.path, (s) {
      final v = sceneNumber(s);
      return v == null ? null : p.toOsc(v);
    }, (v) => p.toReal(v as double).toStringAsFixed(4));

_Field _lin(String path, double min, double max) => _param(Param(path, '', min, max));

_Field _choice(String path, List<String> options) => _Field(path, (s) {
      final i = options.indexOf(s);
      return i < 0 ? null : i;
    }, (v) => options[(v as int).clamp(0, options.length - 1)]);

_Field _on(String path) => _choice(path, const ['OFF', 'ON']);

_Field _level(String path) => _Field(path, (s) {
      final db = sceneNumber(s);
      return db == null ? null : dbToLevel(db);
    }, (v) => isOff(levelToDb(v as double)) ? '-oo' : levelToDb(v).toStringAsFixed(3));

_Field _bits(String path) => _Field(path, (s) => int.tryParse(s.replaceFirst('%', ''), radix: 2),
    (v) => '%${(v as int).toRadixString(2).padLeft(4, '0')}');

final _name = _Field('config/name', (s) => s.replaceAll('"', ''), (v) => '"$v"');
final _color = _Field('config/color', int.tryParse, (v) => '$v');
final _pan = _lin('mix/pan', -100, 100);

String _two(int n) => '$n'.padLeft(2, '0');

const kTaps = ['IN', 'PREEQ', 'POSTEQ', 'PRE', 'POST', 'GRP'];
final kMicInputs = [for (var n = 1; n <= 16; n++) 'In${_two(n)}'];
final kUsbInputs = [for (var n = 1; n <= 18; n++) 'U${_two(n)}'];
final _usbPairs = [for (var n = 1; n <= 17; n += 2) 'U${_two(n)}${_two(n + 1)}'];
const _filterTypes = ['LC6', 'LC12', 'HC6', 'HC12', '1.0', '2.0', '3.0', '5.0', '10.0'];
final _keys = [
  'SELF', for (var n = 1; n <= 16; n++) 'Ch${_two(n)}', for (var n = 1; n <= 6; n++) 'Bus$n', //
];
const _keyFreq = Param('', '', 20, 20000, log: true);

/// Lugares de donde puede salir una salida física. Leídos en la X18: Ch, AuxL/R, Bus1 = 26;
/// Fx y Send salen de contar lo que queda en el medio.
final kRouteSources = [
  for (var n = 1; n <= 16; n++) 'Ch${_two(n)}',
  'AuxL', 'AuxR', //
  for (var n = 1; n <= 4; n++) ...['Fx${n}L', 'Fx${n}R'],
  for (var n = 1; n <= 6; n++) 'Bus$n',
  for (var n = 1; n <= 4; n++) 'Send$n',
  'L', 'R', // el Main LR
];
const kRoutePositions = [
  'AIN', 'AIN+M', 'IN', 'IN+M', 'PREEQ', 'PREEQ+M', 'POSTEQ', 'POSTEQ+M', 'PRE', 'PRE+M', 'POST', //
];
const kMainSources = ['LR', 'MON'];

/// Salidas físicas, por grupo: cuántas tiene cada uno.
const kRouteGroups = {'main': 2, 'aux': 6, 'usb': 18, 'p16': 16};

/// Los ratios del compresor como los escribe la escena.
const kDynRatioNames = [
  '1.1', '1.3', '1.5', '2.0', '2.5', '3.0', '4.0', '5.0', '7.0', '10', '20', '100', //
];

const kChannelPairs = ['1-2', '3-4', '5-6', '7-8', '9-10', '11-12', '13-14', '15-16'];
const kBusPairs = ['1-2', '3-4', '5-6'];
const kLinkParts = ['preamp', 'eq', 'dyn', 'fdrmute'];
const kAutomixGroups = ['OFF', 'X', 'Y'];
const kAutomixWeight = Param('automix/weight', 'PESO', -12, 12, unit: 'dB', reset: 0);

/// Las inserciones en palabras de la escena. Ver [insertOptions].
const _inserts = ['OFF', 'Fx1A', 'Fx1B', 'Fx2A', 'Fx2B', 'Fx3A', 'Fx3B', 'Fx4A', 'Fx4B'];
const _lrInserts = ['OFF', 'Fx1', 'Fx2', 'Fx3', 'Fx4'];

/// Los datos de [line] de la tira [id], en el orden del texto; null = no existe ese nodo.
List<_Field>? _stripFields(String id, String line) {
  switch (line) {
    case 'config':
      return [
        _name,
        _color,
        if (isMic(id)) _choice('config/insrc', kMicInputs),
        if (isInput(id)) _choice('config/rtnsrc', isMic(id) ? kUsbInputs : _usbPairs),
      ];
    case 'preamp':
      return [
        _lin('preamp/rtntrim', -18, 18),
        _on('preamp/rtnsw'),
        if (isMic(id)) ...[_on('preamp/invert'), _on('preamp/hpon'), _param(kLowCut)],
      ];
    case 'gate':
      return [
        _on('gate/on'),
        _choice('gate/mode', const ['EXP2', 'EXP3', 'EXP4', 'GATE', 'DUCK']),
        for (final p in kGateParams) _param(p),
        _choice('gate/keysrc', _keys),
      ];
    case 'gate/filter' || 'dyn/filter':
      return [
        _on('$line/on'),
        _choice('$line/type', _filterTypes),
        _param(_keyFreq, '$line/f'),
      ];
    case 'dyn':
      final [gain, attack, hold, release, mix] = kDynParams;
      return [
        _on('dyn/on'),
        _choice('dyn/mode', const ['COMP', 'EXP']),
        _choice('dyn/det', const ['PEAK', 'RMS']),
        _choice('dyn/env', const ['LIN', 'LOG']),
        _param(kDynThr),
        _choice('dyn/ratio', kDynRatioNames),
        _param(kDynKnee),
        for (final p in [gain, attack, hold, release, mix]) _param(p),
        if (id != 'lr') _choice('dyn/keysrc', _keys),
        _on('dyn/auto'),
      ];
    case 'insert':
      return [_on('insert/on'), _choice('insert/sel', id == 'lr' ? _lrInserts : _inserts)];
    case 'eq':
      return [
        _on('eq/on'),
        if (hasGeq(id)) _choice('eq/mode', const ['PEQ', 'GEQ', 'TEQ']),
      ];
    case 'geq':
      return [for (final f in kGeqBands) _param(geqBand(f))];
    case 'mix':
      return [
        _on('mix/on'),
        _level('mix/fader'),
        if (isInput(id) || isBus(id)) _on('mix/lr'),
        if (!id.startsWith('fxs')) _pan,
      ];
    case 'grp':
      return [_bits('grp/dca'), _bits('grp/mute')];
    case 'automix':
      return [_choice('automix/group', kAutomixGroups), _param(kAutomixWeight)];
  }
  final band = RegExp(r'^eq/(\d)$').firstMatch(line);
  if (band != null) {
    final n = int.parse(band[1]!);
    return [
      _choice('eq/$n/type', kEqTypes), _param(eqFreq(n)), _param(eqGain(n)), _param(eqQ(n)), //
    ];
  }
  final send = RegExp(r'^mix/(\d\d)$').firstMatch(line);
  if (send != null) {
    return [
      _level('$line/level'),
      _on('$line/grpon'),
      _choice('$line/tap', kTaps),
      // El paneo del par estéreo está en la mezcla impar.
      if (int.parse(send[1]!) <= 6 && int.parse(send[1]!).isOdd) _lin('$line/pan', -100, 100),
    ];
  }
  return null;
}

final _stripOf = {for (final id in kConsoleStrips) stripBase(id): id};

/// Los datos del nodo [node] ('/ch/01/mix'), con direcciones enteras.
List<_Field>? _fields(String node) {
  _Field at(String base, _Field f) => _Field('$base/${f.path}', f.read, f.write);
  List<_Field> all(Iterable<_Field> fields, [String? base]) =>
      [for (final f in fields) at(base ?? node, f)];
  final p = node.split('/');
  switch (node) {
    case '/config/chlink':
      return all([for (final x in kChannelPairs) _on(x)]);
    case '/config/buslink':
      return all([for (final x in kBusPairs) _on(x)]);
    case '/config/linkcfg':
      return all([for (final x in kLinkParts) _on(x)]);
    case '/config/amixenable' || '/config/amixlock':
      return all([_on('X'), _on('Y')]);
    case '/config/mute':
      return all([for (var n = 1; n <= 4; n++) _on('$n')]);
  }
  if (p[1] == 'headamp' && p.length == 3) {
    final line = (int.tryParse(p[2]) ?? 0) > 16;
    return all([_param(line ? kLineGain : kHeadampGain), if (!line) _on('phantom')]);
  }
  if (p[1] == 'fx' && p.length == 3) {
    return all([
      _choice('type', [for (final t in kFxTypes) t.code]),
      _on('insert'),
    ]);
  }
  if (p[1] == 'routing' && p.length == 4) {
    return all(p[2] == 'main'
        ? [_choice('src', kMainSources)]
        : [_choice('src', kRouteSources), _choice('pos', kRoutePositions)]);
  }
  if (p[1] == 'dca' && p.length == 3) return all([_on('on'), _level('fader')]);
  for (final n in [3, 4, 2]) {
    if (p.length < n) continue;
    final id = _stripOf[p.take(n).join('/')];
    if (id == null) continue;
    final base = stripBase(id);
    final fields = p.length == n ? null : _stripFields(id, p.skip(n).join('/'));
    return fields == null ? null : all(fields, base);
  }
  return null;
}

/// Una escena leída: los valores para la consola, por nodo y en el orden del archivo.
class Scene {
  Scene(this.text) {
    FxType? effect;
    for (final raw in text.split('\n')) {
      final w = RegExp(r'"[^"]*"|\S+').allMatches(raw).map((m) => m[0]!).toList();
      if (w.length < 2 || !w[0].startsWith('/')) continue;
      final node = w[0];
      // Los solos no son parte de la escena.
      if (node == '/config/solo' || node.startsWith('/-')) continue;
      final values = <String, Object>{};
      if (RegExp(r'^/fx/\d/par$').hasMatch(node)) {
        final slot = int.parse(node[4]);
        for (final (i, c) in (effect?.params ?? const <Control>[]).indexed) {
          final v = i + 1 < w.length && w[i + 1] != '?' ? fxSceneValue(c, w[i + 1]) : null;
          v == null ? unknown.add('$node ${i + 1}') : values[fxParamAddress(slot, i)] = v;
        }
      } else {
        final fields = _fields(node);
        if (fields == null) {
          unknown.add(node);
          continue;
        }
        for (final (i, f) in fields.indexed) {
          // '?' = no se sabe (escenas traducidas de Mixing Station): no se toca.
          final v = i + 1 < w.length && w[i + 1] != '?' ? f.read(w[i + 1]) : null;
          v == null ? unknown.add(f.path) : values[f.path] = v;
        }
        if (RegExp(r'^/fx/\d$').hasMatch(node)) {
          effect = fxTypeAt(values['$node/type'] as int?);
        }
      }
      nodes[node] = values;
    }
  }

  final String text;
  final Map<String, Map<String, Object>> nodes = {};

  /// Lo que no se entendió: no se toca.
  final List<String> unknown = [];

  /// ¿Es de verdad una escena de la X18 / XR18?
  bool get looksRight => nodes.length > 50 && nodes.containsKey('/ch/01/mix');

  Map<String, Object> get values => {for (final n in nodes.values) ...n};
}

/// El texto de un nodo a partir de los valores, como lo contestaría la consola (lo usa el
/// modo DEMO); null = no existe o falta un valor. Con [partial], lo que falta va como `?`.
String? nodeText(String node, Object? Function(String address) value, {bool partial = false}) {
  if (RegExp(r'^/fx/\d/par$').hasMatch(node)) {
    final slot = int.parse(node[4]);
    final params = fxTypeAt(value(fxTypeAddress(slot)) as int?)?.params ?? const <Control>[];
    final w = List.filled(64, '0');
    for (final (i, c) in params.indexed) {
      final v = value(fxParamAddress(slot, i));
      if (v == null) {
        if (partial) w[i] = '?';
        continue;
      }
      w[i] = c is Choice
          ? c.options[(v as int).clamp(0, c.options.length - 1)]
          : (c as Param).toReal(v as double).toStringAsFixed(4);
    }
    return w.join(' ');
  }
  // No se maneja desde acá, pero X-AIR Edit espera la línea.
  if (node == '/config/solo') return '0.0 LRPFL 0.0 PFL PFL -20 OFF OFF OFF OFF';
  final fields = _fields(node);
  if (fields == null) return null;
  final values = [for (final f in fields) value(f.path)];
  if (values.contains(null) && !partial) return null;
  return [for (final (i, f) in fields.indexed) values[i] == null ? '?' : f.write(values[i]!)]
      .join(' ');
}

/// Partes de una escena que se pueden elegir al cargarla.
enum ScenePart {
  names('NOMBRES'),
  gains('GANANCIAS Y 48V'),
  processing('EQ, COMP, PUERTA'),
  mix('FADERS Y ENVÍOS'),
  effects('EFECTOS'),
  routing('RUTEO'),
  links('LINKS Y AUTOMIX');

  const ScenePart(this._label);
  final String _label;
  String get label => term(_label);

  static ScenePart of(String address) {
    final p = address.split('/');
    if (p[1] == 'fx') return effects;
    if (p[1] == 'headamp') return gains;
    if (p[1] == 'routing') return routing;
    if (p[1] == 'config') return p[2] == 'mute' ? mix : links;
    if (RegExp(r'/(insrc|rtnsrc|rtnsw|rtntrim)$').hasMatch(address)) return routing;
    if (address.contains('/config/')) return names;
    if (address.contains('/automix/')) return links;
    if (RegExp(r'/(mix|grp)/').hasMatch(address) && !address.contains('/dyn/')) return mix;
    return p[1] == 'dca' ? mix : processing;
  }
}

/// Lo que hay que cambiar para ir de [from] a [to]. Si el efecto de una ranura es otro, sus
/// parámetros van todos: los de antes eran de otra cosa.
Map<String, Object> sceneChanges(Scene from, Scene to, {double tolerance = 0.0004}) {
  final now = from.values;
  final out = <String, Object>{};
  to.values.forEach((a, v) {
    final was = now[a];
    final slot = RegExp(r'^/fx/(\d)/par/').firstMatch(a)?[1];
    final other = slot != null && now['/fx/$slot/type'] != to.values['/fx/$slot/type'];
    final same = was is double && v is double ? (was - v).abs() <= tolerance : was == v;
    if (other || !same) out[a] = v;
  });
  return out;
}

/// Orden seguro para escribir: links y ruteo, después qué efecto va en cada ranura, y el resto.
int sceneOrder(String address) {
  if (address.startsWith('/config/') || address.startsWith('/routing/')) return 0;
  if (RegExp(r'^/fx/\d/type$').hasMatch(address)) return 1;
  return 2;
}
