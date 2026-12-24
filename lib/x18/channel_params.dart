/// Parámetros que se editan en el detalle del canal: dirección (relativa a la
/// tira), nombre y escala.
library;

import '../logic/lang.dart';
import 'dart:math' as math;

import '../logic/db_scale.dart' show cleanFixed;
import 'curves.dart';
import 'strip_ids.dart';

/// Algo que se ajusta: continuo ([Param]) o de opciones ([Choice]).
sealed class Control {
  const Control(this.path, this.labelEs);
  final String path;

  /// Como está escrito acá, en español.
  final String labelEs;
  String get label => term(labelEs, path);
}

/// Parámetro continuo: la consola lo maneja como 0..1.
class Param extends Control {
  const Param(
    super.path,
    super.labelEs,
    this.min,
    this.max, {
    this.log = false,
    this.inverted = false,
    this.unit = '',
    this.digits = 1,
    this.reset,
  });

  final double min;
  final double max;
  final bool log;

  /// El Q del EQ va al revés: 0 = 10 y 1 = 0.3.
  final bool inverted;
  final String unit;
  final int digits;

  /// Valor real al que vuelve con doble toque (si tiene uno natural).
  final double? reset;

  double toReal(double x) {
    final v = inverted ? 1 - x : x;
    return log ? logValue(v, min, max) : linValue(v, min, max);
  }

  double toOsc(double real) {
    final r = real.clamp(min, max).toDouble();
    final v = log ? math.log(r / min) / math.log(max / min) : (r - min) / (max - min);
    return (inverted ? 1 - v : v).clamp(0.0, 1.0).toDouble();
  }

  String format(double x) {
    final v = toReal(x);
    if (unit == 'Hz' && max <= 20) return '${v.toStringAsFixed(2)} Hz';
    if (unit == 'Hz') {
      return v >= 1000 ? '${(v / 1000).toStringAsFixed(2)} kHz' : '${v.toStringAsFixed(0)} Hz';
    }
    if (unit == 'ms') {
      return v >= 1000 ? '${(v / 1000).toStringAsFixed(2)} s' : '${v.toStringAsFixed(v < 10 ? 2 : 0)} ms';
    }
    final text = cleanFixed(v, digits);
    return unit.isEmpty ? text : '$text $unit';
  }
}

/// Parámetro de opciones: la consola lo maneja como número entero.
class Choice extends Control {
  const Choice(super.path, super.labelEs, this._options);
  final List<String> _options;
  List<String> get options => Lang.english || Lang.french ? [for (final o in _options) term(o)] : _options;
}

const kHeadampGain = Param('gain', 'GANANCIA', -12, 60, unit: 'dB');

/// Las entradas de línea 17 y 18 tienen otro recorrido (leído en la X18 real: 0.375 = 0 dB).
const kLineGain = Param('gain', 'GANANCIA', -12, 20, unit: 'dB');
const kAuxGains = ['/headamp/17/gain', '/headamp/18/gain'];
const kLowCut = Param('preamp/hpf', 'LOW CUT', 20, 400, log: true, unit: 'Hz');

const kGateMode = Choice('gate/mode', 'MODO', ['EXP 2', 'EXP 3', 'EXP 4', 'GATE', 'DUCK']);
const kGateParams = [
  Param('gate/thr', 'UMBRAL', -80, 0, unit: 'dB'),
  Param('gate/range', 'RANGO', 3, 60, unit: 'dB'),
  Param('gate/attack', 'ATAQUE', 0, 120, unit: 'ms'),
  Param('gate/hold', 'HOLD', 0.02, 2000, log: true, unit: 'ms'),
  Param('gate/release', 'RELEASE', 5, 4000, log: true, unit: 'ms'),
];

/// Filtro de la señal que abre la puerta (side chain). Los nombres son los que guarda la consola
/// en las escenas: LC/HC = corte de graves/agudos de 6 o 12 dB por octava, los números = pasabanda.
const kGateFilterTypes = ['LC 6', 'LC 12', 'HC 6', 'HC 12', 'BP 1', 'BP 2', 'BP 3', 'BP 5', 'BP 10'];
const kGateFilterType = Choice('gate/filter/type', 'FILTRO', kGateFilterTypes);
const kGateFilterFreq = Param('gate/filter/f', 'FRECUENCIA', 20, 20000, log: true, unit: 'Hz');

/// Quién abre la puerta: 0 = el mismo canal, 1-16 = otro canal, 17-22 = un bus.
final kGateKey = Choice('gate/keysrc', 'LA ABRE', [
  'PROPIO',
  for (var n = 1; n <= 16; n++) 'CH $n',
  for (var n = 1; n <= 6; n++) 'BUS $n',
]);

/// Tira cuya señal abre la puerta de [id], para mostrar su espectro.
String gateKeyStrip(String id, int? keysrc) => switch (keysrc) {
  final k? when k >= 1 && k <= 16 => '$k'.padLeft(2, '0'),
  final k? when k >= 17 && k <= 22 => 'bus${k - 16}',
  _ => id,
};

const kDynMode = Choice('dyn/mode', 'MODO', ['COMP', 'EXP']);
const kDynDet = Choice('dyn/det', 'DETECTOR', ['PICO', 'RMS']);
const kDynEnv = Choice('dyn/env', 'CURVA', ['LIN', 'LOG']);
const kDynAuto = 'dyn/auto';
const kDynRatio = Choice('dyn/ratio', 'RATIO', [
  '1.1',
  '1.3',
  '1.5',
  '2.0',
  '2.5',
  '3.0',
  '4.0',
  '5.0',
  '7.0',
  '10',
  '20',
  '100',
]);

/// Va de 0 a 1, no como número entero (leído en la X18 de el autor, 2026-12-17).
const kDynKnee = Param('dyn/knee', 'RODILLA', 0, 5, digits: 0, reset: 0);
const kDynThr = Param('dyn/thr', 'UMBRAL', -60, 0, unit: 'dB');
const kDynParams = [
  Param('dyn/mgain', 'SALIDA', 0, 24, unit: 'dB', reset: 0),
  Param('dyn/attack', 'ATAQUE', 0, 120, unit: 'ms'),
  Param('dyn/hold', 'HOLD', 0.02, 2000, log: true, unit: 'ms'),
  Param('dyn/release', 'RELEASE', 5, 4000, log: true, unit: 'ms'),
  Param('dyn/mix', 'MEZCLA', 0, 100, unit: '%', digits: 0, reset: 100),
];

const kEqTypes = ['LCut', 'LShv', 'PEQ', 'VEQ', 'HShv', 'HCut'];
Choice eqType(int band) => Choice('eq/$band/type', 'TIPO', kEqTypes);
Param eqFreq(int band) => Param('eq/$band/f', 'FRECUENCIA', 20, 20000, log: true, unit: 'Hz');
Param eqGain(int band) => Param('eq/$band/g', 'GANANCIA', -15, 15, unit: 'dB', reset: 0);
Param eqQ(int band) => Param('eq/$band/q', 'Q', 0.3, 10, log: true, inverted: true);

/// EQ gráfico de los buses y de LR.
const kGeqMode = Choice('eq/mode', 'TIPO DE EQ', ['PARAMÉTRICO', 'GRÁFICO', 'TRUE EQ']);
const kGeqBands = [
  '20', '25', '31.5', '40', '50', '63', '80', '100', '125', '160', '200', '250', '315', '400', //
  '500', '630', '800', '1k', '1k25', '1k6', '2k', '2k5', '3k15', '4k', '5k', '6k3', '8k', '10k',
  '12k5', '16k', '20k',
];
Param geqBand(String f) => Param('geq/$f', f, -15, 15, unit: 'dB', reset: 0);
bool hasGeq(String id) => isBus(id) || id == 'lr';

/// Tiras que tienen pantalla de detalle.
bool hasDetail(String id) => eqBands(id) > 0;

/// Partes del canal que se pueden copiar.
enum Section {
  lowCut('Low cut'),
  gate('Puerta'),
  eq('EQ'),
  dyn('Compresor'),
  geq('EQ gráfico'),
  sends('Envíos');

  const Section(this._label);
  final String _label;
  String get label => term(_label);
}

/// Direcciones (relativas a la tira) que forman cada parte. Vacío = no la tiene.
List<String> sectionPaths(String id, Section s) {
  switch (s) {
    case Section.lowCut:
      return isMic(id) ? ['preamp/hpon', kLowCut.path] : const [];
    case Section.gate:
      return hasGate(id)
          ? [
              'gate/on', kGateMode.path, for (final p in kGateParams) p.path, //
              'gate/filter/on', kGateFilterType.path, kGateFilterFreq.path,
            ]
          : const [];
    case Section.dyn:
      return hasDyn(id)
          ? [
              'dyn/on', kDynMode.path, kDynDet.path, kDynEnv.path, kDynAuto, kDynThr.path, //
              kDynRatio.path, kDynKnee.path, for (final p in kDynParams) p.path,
            ]
          : const [];
    case Section.eq:
      return eqBands(id) == 0
          ? const []
          : [
              'eq/on',
              for (var n = 1; n <= eqBands(id); n++) ...[
                eqType(n).path, eqFreq(n).path, eqGain(n).path, eqQ(n).path, //
              ],
            ];
    case Section.geq:
      return hasGeq(id) ? [kGeqMode.path, for (final f in kGeqBands) geqBand(f).path] : const [];
    case Section.sends:
      return isInput(id)
          ? [for (var m = 1; m <= kMixCount; m++) faderAddress(id, m).substring(stripBase(id).length + 1)]
          : const [];
  }
}

/// Lo que hay que leer de la consola al abrir el detalle.
List<String> detailAddresses(String id) {
  final b = stripBase(id);
  return [
    for (final s in Section.values) ...[for (final p in sectionPaths(id, s)) '$b/$p'],
    if (isMic(id)) ...['$b/preamp/invert', '$b/config/insrc'],
    if (isMic(id) || id == 'aux') ...['$b/preamp/rtnsw', '$b/config/rtnsrc'],
    if (isInput(id) || id.startsWith('bus')) '$b/mix/lr',
    if (isInput(id))
      for (var m = 1; m <= 6; m++) ...[subgroupAddress(id, m)!, '${stripBase('bus$m')}/mix/lr'],
    if (hasInsert(id)) ...['$b/insert/on', '$b/insert/sel'],
    if (hasGate(id)) '$b/gate/keysrc',
    '$b/grp/dca',
    '$b/grp/mute',
  ];
}
