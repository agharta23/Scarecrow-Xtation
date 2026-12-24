/// Los 61 efectos de la X18, en el orden de /fx/N/type, con los parámetros de
/// /fx/N/par/01.. en orden.
///
/// Orden y códigos: coinciden dos fuentes, github pmaillot/X32-Behringer (XAir_fxparse1.c) y
/// github MarvelousSciacca/xair-mixer (fx.js, licencia MIT), que confirmó varios índices en una
/// XR18 real. Escalas: de la primera, que lee las escenas de la consola.
/// `test/efectos_test.dart` las comprueba con una escena de el autor (Hall, Stereo Delay, Ultimo).
library;

import '../logic/lang.dart';
import 'channel_params.dart';

enum FxCategory {
  reverb('REVERBS'),
  delay('DELAYS'),
  modulation('MODULACIÓN'),
  combo('COMBINADOS'),
  dynamics('COMPRESORES Y DINÁMICA'),
  eq('ECUALIZADORES'),
  color('COLOR Y SATURACIÓN');

  const FxCategory(this._label);
  final String _label;
  String get label => term(_label);
}

class FxType {
  FxType(this.code, this.name, this.category, this.params, {this.dual = false});
  final String code;
  final String name;
  final FxCategory category;
  final List<Control> params;

  /// Dos efectos iguales (A y B): la primera mitad de los parámetros es A.
  final bool dual;

  bool get isGraphicEq => params.length >= 32 && code.contains('EQ');

  /// Qué parámetro es el tiempo del delay (el que mueve el TAP), o null.
  late final int? timeIndex = params.contains(_time) ? params.indexOf(_time) : null;
}

const _time = Param('', 'TIEMPO', 1, 3000, unit: 'ms');

Param _lin(String label, double min, double max, [String unit = '']) =>
    Param('', label, min, max, unit: unit);
Param _log(String label, double min, double max, [String unit = '']) =>
    Param('', label, min, max, log: true, unit: unit, digits: 2);
Param _pct(String label, [double max = 100]) => Param('', label, 0, max, unit: '%', digits: 0);
Param _num(String label, double min, double max) => Param('', label, min, max, digits: 0);
Param _bip(String label, double range) => Param('', label, -range, range, digits: 0, reset: 0);
Param _db(String label, double min, double max) =>
    Param('', label, min, max, unit: 'dB', reset: min < 0 && max > 0 ? 0 : null);
Choice _opt(String label, List<String> options) => Choice('', label, options);
Choice _sw(String label) => _opt(label, const ['OFF', 'ON']);

List<Control> _twice(List<Control> one) => [...one, ...one];

final _preDelay = _lin('PRE DELAY', 0, 200, 'ms');
final _loCut = _log('LOW CUT', 10, 500, 'Hz');
final _hiCut = _log('HIGH CUT', 200, 20000, 'Hz');
final _damping = _log('DAMPING', 1000, 20000, 'Hz');
final _level = _db('NIVEL', -12, 12);
final _mix = _pct('MEZCLA');
final _phase = _num('FASE', 0, 180);
final _balance = _bip('BALANCE', 100);
final _out = _db('SALIDA', -12, 12);
final _attack = _log('ATAQUE', 10, 1000, 'ms');
final _hold = _log('HOLD', 1, 2000, 'ms');
final _release = _log('RELEASE', 10, 1000, 'ms');
final _active = _sw('ACTIVO');
final _solo = _sw('SOLO');

const _factors = ['1/4', '3/8', '1/2', '2/3', '1', '4/3', '3/2', '2', '3'];
const _patterns = [
  '1/4', '1/3', '3/8', '1/2', '2/3', '3/4', '1', //
  '1/4X', '1/3X', '3/8X', '1/2X', '2/3X', '3/4X', '1X',
];
const _combRatios = [
  '1.1', '1.2', '1.3', '1.5', '1.7', '2', '2.5', '3', '3.5', '4', '5', '7', '10', 'LIM', //
];

List<Control> _hallLike(double decayMin, double decayMax) => [
      _preDelay, _log('DECAY', decayMin, decayMax, 's'), _num('TAMAÑO', 2, 100), _damping, //
      _num('DIFUSIÓN', 1, 30), _level, _loCut, _hiCut, _log('MULT GRAVE', 0.5, 2, 'x'),
    ];

List<Control> _roomLike(double sizeMax) => [
      _preDelay, _log('DECAY', 0.3, 29, 's'), _num('TAMAÑO', 4, sizeMax), _damping, //
      _pct('DIFUSIÓN'), _level, _loCut, _hiCut, _log('MULT GRAVE', 0.25, 4, 'x'),
      _num('APERTURA', 0, 50),
    ];

final _echoes = [
  _lin('ECO IZQ', 0, 1200, 'ms'), _lin('ECO DER', 0, 1200, 'ms'), //
  _bip('FEED ECO IZQ', 100), _bip('FEED ECO DER', 100),
];

final _chorusBody = [
  _log('VELOCIDAD', 0.05, 4, 'Hz'), _pct('PROFUNDIDAD'), _log('DELAY', 0.5, 50, 'ms'), //
  _phase, _pct('ONDA'),
];
final _flangerBody = [
  _log('VELOCIDAD', 0.05, 4, 'Hz'), _pct('PROFUNDIDAD'), _log('DELAY', 0.5, 20, 'ms'), //
  _phase, _bip('FEEDBACK', 90),
];
final _delayBody = [
  _time, _opt('FIGURA', _patterns), _log('FEED HI CUT', 1000, 20000, 'Hz'), //
  _pct('FEEDBACK'), _pct('CRUZADO'),
];
final _chamberBody = [
  _preDelay, _log('DECAY', 0.1, 5, 's'), _num('TAMAÑO', 2, 100), _damping, _loCut, //
];

final _geq = [
  for (final f in kGeqBands) Param('', f, -15, 15, unit: 'dB', reset: 0),
  const Param('', 'TODO', -15, 15, unit: 'dB', reset: 0),
];

final _combinator = [
  _active, _opt('SOLO BANDA', const ['OFF', '1', '2', '3', '4', '5']), _mix, //
  _lin('ATAQUE', 0, 19, 'ms'), _log('RELEASE', 20, 3000, 'ms'), _sw('AUTO REL'),
  _lin('SBC VEL', 1, 10), _sw('SBC'), _bip('CRUCES', 50), _opt('PENDIENTE', const ['12', '48']),
  _opt('RATIO', _combRatios), _db('UMBRAL', -40, 0), _db('SALIDA', -10, 10),
  for (final b in const ['GRAVE', 'M GRAVE', 'MEDIO', 'M AGUDO', 'AGUDO']) ...[
    _db('UMB $b', -10, 10), _db('GAN $b', -10, 10), _sw('TRABA $b'), //
  ],
  _opt('MEDIDOR', const ['GR', 'SBC', 'PICO']),
];

final _fair = [
  _active, _db('ENTRADA', -20, 0), _lin('UMBRAL', 0, 10), _lin('TIEMPO', 0, 6), _pct('BIAS'), //
  _db('SALIDA', -18, 6), _balance,
];
final _xtec1 = [
  _active, _db('GANANCIA', -12, 12), _lin('REALCE GRAVE', 0, 10), //
  _opt('FREC GRAVE', const ['20', '30', '60', '100']), _lin('ATEN GRAVE', 0, 10),
  _lin('ANCHO AGUDO', 0, 10), _lin('REALCE AGUDO', 0, 10),
  _opt('FREC AGUDO', const ['3k', '4k', '5k', '8k', '10k', '12k', '16k']),
  _lin('ATEN AGUDO', 0, 10), _opt('FREC ATEN', const ['5k', '10k', '20k']), _sw('TRAFO'),
];
final _xtec5 = [
  _active, _db('GANANCIA', -12, 12), //
  _opt('FREC GRAVE', const ['200', '300', '500', '700', '1k']), _lin('REALCE GRAVE', 0, 10),
  _opt('FREC MEDIO',
      const ['200', '300', '500', '700', '1k', '1k5', '2k', '3k', '4k', '5k', '7k']),
  _lin('CORTE MEDIO', 0, 10), _opt('FREC AGUDO', const ['1k5', '2k', '3k', '4k', '5k']),
  _lin('REALCE AGUDO', 0, 10), _sw('TRAFO'),
];
final _waveDesigner = [_bip('ATAQUE', 100), _bip('SUSTAIN', 100), _db('SALIDA', -24, 24)];
final _leisure = [
  _active, _pct('GANANCIA'), _pct('REDUCCIÓN'), _opt('MODO', const ['COMP', 'LIM']), //
  _db('SALIDA', -18, 6),
];
final _ultimo = [
  _active, _db('ENTRADA', -48, 0), _db('SALIDA', -48, 0), _lin('ATAQUE', 1, 7), //
  _lin('RELEASE', 1, 7), _opt('RATIO', const ['4', '8', '12', '20', 'ALL']),
];
final _enhancer = [
  _out, _pct('APERTURA'), _pct('GRAVES'), _num('FREC GRAVE', 1, 50), _pct('MEDIOS'), //
  _num('Q MEDIO', 1, 50), _pct('AGUDOS'), _num('FREC AGUDO', 1, 50), _solo,
];
final _exciter = [
  _log('AFINACIÓN', 1000, 10000, 'Hz'), _pct('PICO'), _pct('RELLENO'), _bip('TIMBRE', 50), //
  _pct('ARMÓNICOS'), _mix, _solo,
];
final _soundMaxer = [_active, _lin('GRAVES', 0, 10), _lin('PROCESO', 0, 10), _out];
final _amp = [
  _lin('PREAMP', 0, 10), _lin('BUZZ', 0, 10), _lin('PUNCH', 0, 10), _lin('CRUNCH', 0, 10), //
  _lin('DRIVE', 0, 10), _lin('GRAVES', 0, 10), _lin('AGUDOS', 0, 10), _lin('NIVEL', 0, 10),
  _sw('CAJA'),
];
final _tube = [
  _pct('DRIVE'), _pct('PARES', 50), _pct('IMPARES', 50), _db('GANANCIA', -12, 12), //
  _log('LOW CUT', 20, 200, 'Hz'), _log('HIGH CUT', 4000, 20000, 'Hz'), _db('GAN GRAVE', -12, 12),
  _log('FREC GRAVE', 50, 400, 'Hz'), _db('GAN AGUDO', -12, 12),
  _log('FREC AGUDO', 1000, 10000, 'Hz'),
];
final _pitch = [
  _bip('SEMITONOS', 12), _bip('CENTS', 50), _log('DELAY', 1, 500, 'ms'), _loCut, //
  _log('HIGH CUT', 2000, 20000, 'Hz'), _mix,
];
final _suboctaver = [
  _active, _opt('RANGO', const ['LO', 'MID', 'HI']), _pct('SEÑAL'), _pct('OCTAVA -1'), //
  _pct('OCTAVA -2'),
];

/// Por índice de /fx/N/type.
final List<FxType> kFxTypes = [
  FxType('HALL', 'Hall Reverb', FxCategory.reverb,
      [..._hallLike(0.2, 5), _num('APERTURA', 0, 50), _num('FORMA', 0, 250), _pct('MOD VEL')]),
  FxType('AMBI', 'Ambience', FxCategory.reverb, [
    _preDelay, _log('DECAY', 0.2, 7.3, 's'), _num('TAMAÑO', 2, 100), _damping, //
    _num('DIFUSIÓN', 1, 30), _level, _loCut, _hiCut, _pct('MODULACIÓN'), _pct('COLA'),
  ]),
  FxType('RPLT', 'Rich Plate', FxCategory.reverb,
      [..._roomLike(39), _pct('ATAQUE'), _pct('SPIN'), ..._echoes]),
  FxType('ROOM', 'Room Reverb', FxCategory.reverb,
      [..._roomLike(76), _num('FORMA', 0, 250), _pct('SPIN'), ..._echoes]),
  FxType('CHAM', 'Chamber', FxCategory.reverb, [
    ..._roomLike(76), _num('FORMA', 0, 250), _pct('SPIN'), //
    _lin('REFL IZQ', 0, 500, 'ms'), _lin('REFL DER', 0, 500, 'ms'),
    _pct('NIVEL REFL I'), _pct('NIVEL REFL D'),
  ]),
  FxType('PLAT', 'Plate Reverb', FxCategory.reverb, [
    ..._hallLike(0.5, 10), _log('CRUCE', 10, 500, 'Hz'), _num('MOD PROF', 0, 50), _pct('MOD VEL'), //
  ]),
  FxType('VREV', 'Vintage Reverb', FxCategory.reverb, [
    _lin('PRE DELAY', 0, 120, 'ms'), _log('DECAY', 0.3, 4.5, 's'), _pct('MODULACIÓN'), //
    _sw('VINTAGE'), _opt('POSICIÓN', const ['FRONT', 'REAR']), _level, _loCut,
    _log('HIGH CUT', 10000, 20000, 'Hz'), _log('MULT GRAVE', 0.5, 2, 'x'),
    _log('MULT AGUDO', 0.25, 1, 'x'),
  ]),
  FxType('VRM', 'Vintage Room', FxCategory.reverb, [
    _lin('DELAY', 0, 200, 'ms'), _log('DECAY', 0.1, 20, 's'), _pct('TAMAÑO'), //
    _num('DENSIDAD', 1, 30), _pct('NIVEL REFL'), _level, _log('MULT GRAVE', 0.1, 10, 'x'),
    _log('MULT AGUDO', 0.1, 10, 'x'), _loCut, _hiCut, _num('REFL IZQ', 0, 200),
    _num('REFL DER', 0, 200), _sw('CONGELAR'),
  ]),
  FxType('GATE', 'Gated Reverb', FxCategory.reverb, [
    _preDelay, _lin('DECAY', 140, 1000, 'ms'), _num('ATAQUE', 0, 30), _num('DENSIDAD', 1, 50), //
    _pct('APERTURA'), _level, _loCut, _log('FREC AGUDO', 200, 20000, 'Hz'),
    _db('GAN AGUDO', -30, 0), _num('DIFUSIÓN', 1, 30),
  ]),
  FxType('RVRS', 'Reverse Reverb', FxCategory.reverb, [
    _preDelay, _lin('DECAY', 140, 1000, 'ms'), _num('SUBIDA', 0, 50), _num('DIFUSIÓN', 1, 30), //
    _pct('APERTURA'), _level, _loCut, _log('FREC AGUDO', 200, 20000, 'Hz'),
    _db('GAN AGUDO', -30, 0),
  ]),
  FxType('DLY', 'Stereo Delay', FxCategory.delay, [
    _mix, _time, _opt('MODO', const ['ST', 'X', 'M']), _opt('FIGURA IZQ', _factors), //
    _opt('FIGURA DER', _factors), _bip('OFFSET I/D', 100), _loCut, _hiCut,
    _log('FEED LO CUT', 10, 500, 'Hz'), _pct('FEEDBACK IZQ'), _pct('FEEDBACK DER'),
    _log('FEED HI CUT', 200, 20000, 'Hz'),
  ]),
  FxType('3TAP', '3-Tap Delay', FxCategory.delay, [
    _time, _pct('GANANCIA'), _bip('PANEO', 100), _pct('FEEDBACK'), _loCut, _hiCut, //
    _opt('FIGURA A', _factors), _pct('GAN A'), _bip('PANEO A', 100), _opt('FIGURA B', _factors),
    _pct('GAN B'), _bip('PANEO B', 100), _sw('CRUZADO'), _sw('MONO'), _sw('SECO'),
  ]),
  FxType('4TAP', 'Rhythm Delay', FxCategory.delay, [
    _time, _pct('GANANCIA'), _pct('FEEDBACK'), _loCut, _hiCut, _num('APERTURA', 0, 6), //
    _opt('FIGURA A', _factors), _pct('GAN A'), _opt('FIGURA B', _factors), _pct('GAN B'),
    _opt('FIGURA C', _factors), _pct('GAN C'), _sw('CRUZADO'), _sw('MONO'), _sw('SECO'),
  ]),
  FxType('CRS', 'Stereo Chorus', FxCategory.modulation, [
    _log('VELOCIDAD', 0.05, 5, 'Hz'), _pct('PROF IZQ'), _pct('PROF DER'), //
    _log('DELAY IZQ', 0.5, 50, 'ms'), _log('DELAY DER', 0.5, 50, 'ms'), _mix, _loCut, _hiCut,
    _phase, _pct('ONDA'), _pct('APERTURA'),
  ]),
  FxType('FLNG', 'Stereo Flanger', FxCategory.modulation, [
    _log('VELOCIDAD', 0.05, 5, 'Hz'), _pct('PROF IZQ'), _pct('PROF DER'), //
    _log('DELAY IZQ', 0.5, 20, 'ms'), _log('DELAY DER', 0.5, 20, 'ms'), _mix, _loCut, _hiCut,
    _phase, _log('FEED LO CUT', 10, 500, 'Hz'), _log('FEED HI CUT', 200, 20000, 'Hz'),
    _bip('FEEDBACK', 90),
  ]),
  FxType('PHAS', 'Stereo Phaser', FxCategory.modulation, [
    _log('VELOCIDAD', 0.05, 5, 'Hz'), _pct('PROFUNDIDAD'), _pct('RESONANCIA', 80), //
    _num('BASE', 0, 50), _num('ETAPAS', 2, 12), _mix, _bip('ONDA', 50), _phase,
    _bip('ENVOLVENTE', 100), _attack, _hold, _release,
  ]),
  FxType('DIMC', 'Dimensional Chorus', FxCategory.modulation, [
    _active, _opt('MODO', const ['M', 'ST']), _sw('SECO'), _sw('TECLA 1'), _sw('TECLA 2'), //
    _sw('TECLA 3'), _sw('TECLA 4'),
  ]),
  FxType('FILT', 'Mood Filter', FxCategory.modulation, [
    _log('VELOCIDAD', 0.05, 20, 'Hz'), _pct('PROFUNDIDAD'), _pct('RESONANCIA'), //
    _log('BASE', 20, 15000, 'Hz'), _opt('FILTRO', const ['LP', 'HP', 'BP', 'NO']), _mix,
    _opt('ONDA', const ['TRI', 'SIN', 'SAW', 'SAW-', 'RMP', 'SQU', 'RND']), _phase,
    _bip('ENVOLVENTE', 100), _log('ATAQUE', 10, 250, 'ms'), _log('RELEASE', 10, 500, 'ms'),
    _pct('DRIVE'), _opt('POLOS', const ['2', '4']), _sw('SIDECHAIN'),
  ]),
  FxType('ROTA', 'Rotary Speaker', FxCategory.modulation, [
    _log('VEL LENTA', 0.1, 4, 'Hz'), _log('VEL RÁPIDA', 2, 10, 'Hz'), _pct('ACELERACIÓN'), //
    _pct('DISTANCIA'), _balance, _mix, _opt('MOTOR', const ['GIRA', 'PARADO']),
    _opt('VELOCIDAD', const ['LENTA', 'RÁPIDA']),
  ]),
  FxType('PAN', 'Tremolo / Panner', FxCategory.modulation, [
    _log('VELOCIDAD', 0.05, 5, 'Hz'), _phase, _bip('ONDA', 50), _pct('PROFUNDIDAD'), //
    _pct('ENV VEL'), _pct('ENV PROF'), _attack, _hold, _release,
  ]),
  FxType('SUB', 'Suboctaver', FxCategory.modulation, _twice(_suboctaver), dual: true),
  FxType('D/RV', 'Delay + Chamber', FxCategory.combo,
      [..._delayBody, _balance, ..._chamberBody, _mix]),
  FxType('CR/R', 'Chorus + Chamber', FxCategory.combo,
      [..._chorusBody, _balance, ..._chamberBody, _mix]),
  FxType('FL/R', 'Flanger + Chamber', FxCategory.combo,
      [..._flangerBody, _balance, ..._chamberBody, _mix]),
  FxType('D/CR', 'Delay + Chorus', FxCategory.combo,
      [..._delayBody, _balance, ..._chorusBody, _mix]),
  FxType('D/FL', 'Delay + Flanger', FxCategory.combo,
      [..._delayBody, _balance, ..._flangerBody, _mix]),
  FxType('MODD', 'Modulation Delay', FxCategory.delay, [
    _time, _opt('FIGURA', const ['1', '1/2', '2/3', '3/2']), _pct('FEEDBACK'), _loCut, _hiCut, //
    _pct('PROFUNDIDAD'), _log('VELOCIDAD', 0.05, 10, 'Hz'), _opt('RUTEO', const ['PAR', 'SER']),
    _opt('REVERB', const ['AMB', 'SML', 'LRG']), _lin('DECAY', 1, 10, 's'), _damping, _balance,
    _mix,
  ]),
  FxType('GEQ2', 'Dual Graphic EQ', FxCategory.eq, _twice(_geq), dual: true),
  FxType('GEQ', 'Stereo Graphic EQ', FxCategory.eq, _geq),
  FxType('TEQ2', 'Dual TruEQ', FxCategory.eq, _twice(_geq), dual: true),
  FxType('TEQ', 'Stereo TruEQ', FxCategory.eq, _geq),
  FxType('DES2', 'Dual DeEsser', FxCategory.dynamics, [
    _num('GRAVE A', 0, 50), _num('AGUDO A', 0, 50), _num('GRAVE B', 0, 50), //
    _num('AGUDO B', 0, 50), _opt('VOZ A', const ['FEM', 'MASC']),
    _opt('VOZ B', const ['FEM', 'MASC']),
  ]),
  FxType('DES', 'Stereo DeEsser', FxCategory.dynamics, [
    _num('GRAVE I/M', 0, 50), _num('AGUDO I/M', 0, 50), _num('GRAVE D/S', 0, 50), //
    _num('AGUDO D/S', 0, 50), _opt('VOZ', const ['FEM', 'MASC']), _opt('MODO', const ['ST', 'M/S']),
  ]),
  FxType('P1A', 'Stereo Xtec EQ1', FxCategory.eq, _xtec1),
  FxType('P1A2', 'Dual Xtec EQ1', FxCategory.eq, _twice(_xtec1), dual: true),
  FxType('PQ5', 'Stereo Xtec EQ5', FxCategory.eq, _xtec5),
  FxType('PQ5S', 'Dual Xtec EQ5', FxCategory.eq, _twice(_xtec5), dual: true),
  FxType('WAVD', 'Wave Designer', FxCategory.dynamics, _twice(_waveDesigner), dual: true),
  FxType('LIM', 'Precision Limiter', FxCategory.dynamics, [
    _db('ENTRADA', 0, 18), _db('SALIDA', -18, 0), _pct('SQUEEZE'), _lin('RODILLA', 0, 10), //
    _log('ATAQUE', 0.05, 1, 'ms'), _log('RELEASE', 20, 2000, 'ms'), _sw('LINK ST'), _sw('AUTO'),
  ]),
  FxType('CMB', 'Stereo Combinator', FxCategory.dynamics, _combinator),
  FxType('CMB2', 'Dual Combinator', FxCategory.dynamics, _twice(_combinator), dual: true),
  FxType('FAC', 'Stereo Fair Comp', FxCategory.dynamics, _fair),
  FxType('FAC1M', 'M/S Fair Comp', FxCategory.dynamics, _twice(_fair), dual: true),
  FxType('FAC2', 'Dual Fair Comp', FxCategory.dynamics, _twice(_fair), dual: true),
  FxType('LEC', 'Stereo Leisure Comp', FxCategory.dynamics, _leisure),
  FxType('LEC2', 'Dual Leisure Comp', FxCategory.dynamics, _twice(_leisure), dual: true),
  FxType('ULC', 'Stereo Ultimo Comp', FxCategory.dynamics, _ultimo),
  FxType('ULC2', 'Dual Ultimo Comp', FxCategory.dynamics, _twice(_ultimo), dual: true),
  FxType('ENH2', 'Dual Enhancer', FxCategory.color, _twice(_enhancer), dual: true),
  FxType('ENH', 'Stereo Enhancer', FxCategory.color, _enhancer),
  FxType('EXC2', 'Dual Exciter', FxCategory.color, _twice(_exciter), dual: true),
  FxType('EXC', 'Stereo Exciter', FxCategory.color, _exciter),
  FxType('IMG', 'Stereo Imager', FxCategory.color, [
    _balance, _bip('PANEO MONO', 100), _bip('PANEO ST', 100), _db('SHELF GAN', 0, 12), //
    _log('SHELF FREC', 100, 1000, 'Hz'), _log('SHELF Q', 1, 10), _out,
  ]),
  FxType('EDI', 'Stereo Spread', FxCategory.color, [
    _active, _opt('ENTRADA', const ['ST', 'M/S']), _opt('SALIDA', const ['ST', 'M/S']), //
    _bip('APERTURA ST', 50), _bip('APERTURA LMF', 50), _bip('BALANCE', 50),
    _bip('DIST CENTRO', 50), _db('NIVEL', -12, 12),
  ]),
  FxType('SON', 'Sound Maxer', FxCategory.color, _twice(_soundMaxer), dual: true),
  FxType('AMP2', 'Dual Guitar Amp', FxCategory.color, _twice(_amp), dual: true),
  FxType('AMP', 'Stereo Guitar Amp', FxCategory.color, _amp),
  FxType('DRV2', 'Dual Tube Stage', FxCategory.color, _twice(_tube), dual: true),
  FxType('DRV', 'Stereo Tube Stage', FxCategory.color, _tube),
  FxType('PIT2', 'Dual Pitch Shifter', FxCategory.modulation, _twice(_pitch), dual: true),
  FxType('PIT', 'Stereo Pitch Shifter', FxCategory.modulation, _pitch),
];
