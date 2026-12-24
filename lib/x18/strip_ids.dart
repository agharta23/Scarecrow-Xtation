/// Identificadores de todo lo que puede ocupar una tira del mezclador, y sus
/// direcciones OSC. Mezcla (mix): 0 = Main LR, 1..6 = buses, 7..10 = envíos a FX.
library;

import '../logic/lang.dart';

String _two(int n) => n.toString().padLeft(2, '0');

const int kMixCount = 10;

/// Qué consola de la familia es. Por dentro son todas iguales (mismo motor y mismas direcciones: comprobado
/// por github rocklobster42195/xair-client en una XR12 real); las chicas tienen menos fichas. Lo que no tienen
/// se esconde, como en X AIR Edit. Sale de la respuesta a /xinfo: no hay que elegir nada.
class ConsoleModel {
  const ConsoleModel(this.name, {this.channels = 16, this.mics = 16, this.buses = 6, this.usb = true});
  final String name;
  final int channels;

  /// Entradas con previo y 48V; las demás son de línea.
  final int mics;

  /// Salidas auxiliares.
  final int buses;

  /// Placa USB de 18 canales, entradas 17-18 y ULTRANET. Las chicas solo leen un pendrive, que entra por el Aux.
  final bool usb;

  static const x18 = ConsoleModel('X18');
  static const xr16 = ConsoleModel('XR16', mics: 8, buses: 4, usb: false);
  static const xr12 = ConsoleModel('XR12', channels: 12, mics: 4, buses: 2, usb: false);

  /// La consola conectada.
  static ConsoleModel current = x18;

  /// Una que no se conoce se trata como la más grande.
  static ConsoleModel of(String model) {
    final m = model.toUpperCase();
    if (m.contains('R12')) return xr12;
    return m.contains('R16') ? xr16 : x18;
  }

  bool has(String id) {
    if (isMic(id)) return int.parse(id) <= channels;
    return !isBus(id) || _num(id) <= buses;
  }

  bool hasMix(int mix) => mix < 1 || mix > 6 || mix <= buses;
}

/// Las que tiene la consola conectada.
List<String> present(Iterable<String> ids) => ids.where(ConsoleModel.current.has).toList();

final List<String> kMicChannels = [for (var n = 1; n <= 16; n++) _two(n)];

/// Entradas que mandan a las mezclas: 16 canales, Aux (17/18) y retornos de FX.
final List<String> kInputs = [...kMicChannels, 'aux', 'rtn1', 'rtn2', 'rtn3', 'rtn4'];
final List<String> kBuses = [for (var n = 1; n <= 6; n++) 'bus$n'];
final List<String> kFxSends = [for (var n = 1; n <= 4; n++) 'fxs$n'];
final List<String> kDcas = [for (var n = 1; n <= 4; n++) 'dca$n'];

/// Todas las tiras reales de la consola (sin grupos de la app ni espacios).
final List<String> kConsoleStrips = [...kInputs, ...kBuses, ...kFxSends, 'lr', ...kDcas];

const String kBlank = 'blank';
const String _groupPrefix = 'g:';
String groupStrip(String groupId) => '$_groupPrefix$groupId';
bool isGroup(String id) => id.startsWith(_groupPrefix);
String groupIdOf(String id) => id.substring(_groupPrefix.length);

bool isMic(String id) => id.length == 2 && id != 'lr';
bool isInput(String id) => kInputs.contains(id);
bool isDca(String id) => id.startsWith('dca');
bool isBus(String id) => id.startsWith('bus');

int _num(String id) => int.parse(id.substring(id.length - 1));

String stripBase(String id) {
  if (isMic(id)) return '/ch/$id';
  if (id == 'aux') return '/rtn/aux';
  if (id == 'lr') return '/lr';
  return switch (id.substring(0, 3)) {
    'rtn' => '/rtn/${_num(id)}',
    'bus' => '/bus/${_num(id)}',
    'fxs' => '/fxsend/${_num(id)}',
    'dca' => '/dca/${_num(id)}',
    _ => throw ArgumentError('Tira desconocida: $id'),
  };
}

String nameAddress(String id) => '${stripBase(id)}/config/name';
String colorAddress(String id) => '${stripBase(id)}/config/color';
String onAddress(String id) => isDca(id) ? '${stripBase(id)}/on' : '${stripBase(id)}/mix/on';

/// Fader de la tira. Las entradas siguen a la mezcla elegida (sends on fader).
String faderAddress(String id, int mix) {
  if (isDca(id)) return '${stripBase(id)}/fader';
  if (!isInput(id) || mix == 0) return '${stripBase(id)}/mix/fader';
  return '${stripBase(id)}/mix/${_two(mix)}/level';
}

/// Subgrupo: 1 = el canal va entero al bus, después de su fader (el envío no cuenta).
/// Solo los buses 1 a 6 pueden ser subgrupo.
String? subgroupAddress(String id, int mix) =>
    isInput(id) && mix >= 1 && mix <= 6 ? '${stripBase(id)}/mix/${_two(mix)}/grpon' : null;

/// Paneo, o null si no corresponde. En una mezcla solo hay paneo si es estéreo.
String? panAddress(String id, int mix, {required bool stereoMix}) {
  if (isDca(id) || id.startsWith('fxs')) return null;
  if (!isInput(id) || mix == 0) return '${stripBase(id)}/mix/pan';
  return stereoMix ? '${stripBase(id)}/mix/${_two(mix)}/pan' : null;
}

/// OJO: orden de los índices sin confirmar con la consola real (ver CLAUDE.md).
String? soloAddress(String id) {
  final int n;
  if (isMic(id)) {
    n = int.parse(id);
  } else if (id == 'aux') {
    n = 17;
  } else if (id.startsWith('rtn')) {
    n = 17 + _num(id);
  } else if (isBus(id)) {
    n = 39 + _num(id);
  } else if (id.startsWith('fxs')) {
    n = 45 + _num(id);
  } else {
    return null;
  }
  return '/-stat/solosw/${_two(n)}';
}

/// Las 64 memorias de la consola.
String snapNameAddress(int n) => '/-snap/${_two(n)}/name';

/// Donde se puede insertar un efecto: canales, buses y LR.
bool hasInsert(String id) => isMic(id) || isBus(id) || id == 'lr';

/// Valores de insert/sel. Leído en la X18 de el autor (2026-12-17): bus 3 = 5 = Fx3A y
/// bus 4 = 6 = Fx3B. El LR es estéreo y usa el efecto entero: en su escena dice 'Fx4', pero
/// el número no está confirmado (la app muestra lo que contesta la consola).
List<String> insertOptions(String id) => id == 'lr'
    ? [term('NINGUNO'), 'FX 1', 'FX 2', 'FX 3', 'FX 4']
    : [term('NINGUNO'), 'FX 1 A', 'FX 1 B', 'FX 2 A', 'FX 2 B', 'FX 3 A', 'FX 3 B', 'FX 4 A', 'FX 4 B'];

bool hasGate(String id) => isMic(id);
bool hasDyn(String id) => isMic(id) || isBus(id) || id == 'lr';
int eqBands(String id) => isInput(id) ? 4 : (isBus(id) || id == 'lr' ? 6 : 0);

/// Todo lo que hace falta leer para dibujar una tira, fuera de fader y paneo.
List<String> processingAddresses(String id) {
  final b = stripBase(id);
  return [
    if (isMic(id)) ...[
      '/headamp/$id/gain', '/headamp/$id/phantom', '$b/config/insrc', //
      '$b/gate/on', '$b/gate/mode', '$b/gate/thr', '$b/gate/range',
    ],
    if (id == 'aux') ...['/headamp/17/gain', '/headamp/18/gain'],
    if (hasDyn(id)) ...[
      '$b/dyn/on', '$b/dyn/mode', '$b/dyn/thr', '$b/dyn/ratio', '$b/dyn/mgain', //
    ],
    if (eqBands(id) > 0) '$b/eq/on',
    if (isBus(id) || id == 'lr') '$b/eq/mode',
    for (var n = 1; n <= eqBands(id); n++) ...[
      '$b/eq/$n/type', '$b/eq/$n/f', '$b/eq/$n/g', '$b/eq/$n/q', //
    ],
  ];
}
