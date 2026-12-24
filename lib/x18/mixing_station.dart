/// Escenas de Mixing Station (las que guarda en la tablet, `scene-*.json`).
///
/// El formato no está publicado: se dedujo comparando las escenas de el autor con su escena de
/// X AIR Edit (`mixing_station/`, 2026-12-17). Solo se traduce lo que se pudo confirmar así;
/// lo demás queda como está en la consola.
library;

import 'dart:convert';
import '../logic/db_scale.dart';
import 'channel_params.dart';
import 'fx.dart';
import 'scene.dart';
import 'strip_ids.dart';

/// Las tiras de la escena, en el orden en que las guarda Mixing Station.
final _msStrips = [...kInputs, ...kBuses, ...kFxSends, 'lr', ...kDcas];

/// Tipo de banda de EQ de Mixing Station -> el de la consola ([kEqTypes]).
/// Vistos: 0 PEQ, 1 VEQ, 2 HCut, 3 LCut, 5 HShv; el 4 (LShv) es el que queda.
const _eqTypes = {0: 2, 1: 3, 2: 5, 3: 0, 4: 1, 5: 4};

/// ¿Es una escena de Mixing Station para la XR18 / X18?
bool isMixingStationScene(String text) {
  try {
    final j = jsonDecode(text);
    return j is Map &&
        j['meta'] is Map &&
        j['meta']['type'] == 'scene' &&
        j['ch'] is List &&
        '${j['consoleMeta']?['model']}'.startsWith('X');
  } on FormatException {
    return false;
  }
}

/// El nombre que le puso el autor en Mixing Station.
String? mixingStationName(String text) => (jsonDecode(text) as Map)['meta']?['name'] as String?;

/// Los valores para la consola (dirección OSC -> valor), como los da [Scene.values].
Map<String, Object> mixingStationValues(String text) {
  final j = jsonDecode(text) as Map<String, dynamic>;
  final out = <String, Object>{};

  void put(String address, Object? v) {
    if (v != null) out[address] = v;
  }

  double? num_(Object? v) => v is num ? v.toDouble() : null;
  int? onOff(Object? v) => v is bool ? (v ? 1 : 0) : null;
  double? param(Param p, Object? v) => num_(v) == null ? null : p.toOsc(num_(v)!);
  double? fader(Object? v) => num_(v) == null ? null : (num_(v)! <= -90 ? 0.0 : dbToLevel(num_(v)!));
  int? pick(List<String> options, Object? v) {
    final n = num_(v);
    if (n == null) return null;
    for (final (i, o) in options.indexed) {
      final x = double.tryParse(o);
      if (x != null && (x - n).abs() < 0.01) return i;
    }
    return null;
  }

  // Ganancias y 48V.
  final head = (j['console']?['headamp']?['generic'] ?? {}) as Map;
  for (var n = 0; n < 18; n++) {
    final base = '/headamp/${'${n + 1}'.padLeft(2, '0')}';
    put('$base/gain', param(n >= 16 ? kLineGain : kHeadampGain, head['headamp.$n.gain']));
    if (n < 16) put('$base/phantom', onOff(head['headamp.$n.+48v']));
  }

  // Grupos de mute.
  final console = (j['console']?['console']?['generic'] ?? {}) as Map;
  for (var n = 0; n < 4; n++) {
    put('/config/mute/${n + 1}', onOff(console['mutegrp.$n.mute']));
  }

  // Salidas: principal y auxiliares (leídas: Bus1 = 26, POST = 10, LR = 0, MON = 1).
  final routing = (j['console']?['outputRouting']?['mixer'] ?? {}) as Map;
  for (var n = 0; n < 2; n++) {
    final src = routing['outRouting.main.$n.src'];
    if (src is int && src >= 0 && src < 2) put('/routing/main/0${n + 1}/src', src);
  }
  for (var n = 0; n < 6; n++) {
    final src = routing['outRouting.aux.$n.src'], tap = routing['outRouting.aux.$n.tap'];
    if (src is int && src >= 0 && src < kRouteSources.length) put('/routing/aux/0${n + 1}/src', src);
    if (tap is int && tap >= 0 && tap < kRoutePositions.length) put('/routing/aux/0${n + 1}/pos', tap);
  }

  final strips = (j['ch'] as List?) ?? const [];
  for (final (i, raw) in strips.indexed) {
    if (i >= _msStrips.length || raw is! Map) continue;
    final id = _msStrips[i];
    final base = stripBase(id);
    final d = (raw['data'] ?? {}) as Map;
    Map g(String part, [String kind = 'generic']) => (d[part]?[kind] ?? {}) as Map;

    // Nombre y color.
    final name = g('name');
    if (name['name'] is String) put('$base/config/name', name['name']);
    final color = name['color'];
    if (color is int && color >= 0 && color < 16) put('$base/config/color', color);

    // Fader, mute, LR y paneo.
    final mix = g('main');
    if (isDca(id)) {
      put('$base/on', onOff(mix['mix.rawOn']));
      put('$base/fader', fader(mix['mix.lvl']));
    } else {
      put('$base/mix/on', onOff(mix['mix.rawOn']));
      put('$base/mix/fader', fader(mix['mix.lvl']));
      if (isInput(id) || isBus(id)) put('$base/mix/lr', onOff(mix['mix.stOn']));
      if (num_(mix['mix.pan']) != null && !id.startsWith('fxs')) {
        put('$base/mix/pan', ((num_(mix['mix.pan'])!.clamp(-100, 100) + 100) / 200).toDouble());
      }
    }

    // DCA y grupos de mute de la tira.
    final cfg = g('cfg');
    for (final kind in ['dca', 'mute']) {
      var bits = 0;
      var known = true;
      for (var n = 0; n < 4; n++) {
        final b = cfg['grp.$kind.$n'];
        if (b is! bool) known = false;
        if (b == true) bits |= 1 << n;
      }
      if (known) put('$base/grp/$kind', bits);
    }

    // Previo: fase, corte de graves, retorno USB.
    if (isMic(id)) {
      put('$base/preamp/invert', onOff(cfg['preamp.inv']));
      final eq = (d['eq'] ?? {}) as Map;
      final pre = (eq['preampFilters'] ?? {}) as Map;
      put('$base/preamp/hpon', onOff(pre['0.on']));
      put('$base/preamp/hpf', param(kLowCut, pre['0.freq']));
    }
    if (isInput(id)) {
      put('$base/preamp/rtntrim', param(const Param('', '', -18, 18), cfg['preamp.retTrim']));
      put('$base/preamp/rtnsw', onOff(g('routing')['preamp.retOn']));
      final r = g('routing', 'mixer');
      final input = r['cfg.in.0.sink.0.src'], usb = r['cfg.in.1.sink.0.src'];
      if (isMic(id) && input is int && input >= 1 && input <= 16) put('$base/config/insrc', input - 1);
      // En los canales coincide con X AIR; en el Aux no (8 contra 0): ahí no se toca.
      if (isMic(id) && usb is int && usb >= 0 && usb < 18) put('$base/config/rtnsrc', usb);
    }

    // Puerta (solo se vio el modo GATE).
    if (hasGate(id)) {
      final gate = g('gate');
      put('$base/gate/on', onOff(gate['on']));
      if (gate['mode'] == 0) put('$base/gate/mode', 3);
      for (final p in kGateParams) {
        put('$base/${p.path}', param(p, gate[p.path.split('/').last]));
      }
      if (g('gate', 'mixer')['filter.src'] == 0) put('$base/gate/keysrc', 0);
      put('$base/gate/filter/on', onOff(gate['filter.on']));
      put('$base/gate/filter/f', param(const Param('', '', 20, 20000, log: true), gate['filter.freq']));
    }

    // Compresor (solo se vio el modo COMP).
    if (hasDyn(id)) {
      final dyn = g('dyn');
      put('$base/dyn/on', onOff(dyn['on']));
      if (dyn['mode'] == 0) put('$base/dyn/mode', 0);
      put('$base/dyn/det', onOff(dyn['detection']));
      put('$base/dyn/env', onOff(dyn['envelope']));
      put('$base/dyn/auto', onOff(dyn['autoTime']));
      put('$base/${kDynThr.path}', param(kDynThr, dyn['thr']));
      put('$base/${kDynKnee.path}', param(kDynKnee, dyn['knee']));
      put('$base/dyn/ratio', pick(kDynRatioNames, dyn['ratio']));
      final [gain, attack, hold, release, mixPct] = kDynParams;
      put('$base/${gain.path}', param(gain, dyn['gain']));
      put('$base/${attack.path}', param(attack, dyn['attack']));
      put('$base/${hold.path}', param(hold, dyn['hold']));
      put('$base/${release.path}', param(release, dyn['release']));
      put('$base/${mixPct.path}', param(mixPct, dyn['mix']));
      if (id != 'lr' && g('dyn', 'mixer')['filter.src'] == 0) put('$base/dyn/keysrc', 0);
      put('$base/dyn/filter/on', onOff(dyn['filter.on']));
      put('$base/dyn/filter/f', param(const Param('', '', 20, 20000, log: true), dyn['filter.freq']));
    }

    // EQ paramétrico.
    final eq = g('eq');
    if (eq.isNotEmpty) {
      put('$base/eq/on', onOff(eq['on']));
      // Buses y LR: 0 = paramétrico, 1 = gráfico (visto en LR).
      final model = g('eq', 'mixer')['model'];
      if (hasGeq(id) && (model == 0 || model == 1)) put('$base/eq/mode', model);
      if (hasGeq(id)) {
        for (final (b, f) in kGeqBands.indexed) {
          put('$base/${geqBand(f).path}', param(geqBand(f), eq['levels.$b']));
        }
      }
      final bands = eqBands(id);
      for (var b = 0; b < bands; b++) {
        final type = _eqTypes[eq['bands.$b.type']];
        put('$base/eq/${b + 1}/type', type);
        put('$base/${eqFreq(b + 1).path}', param(eqFreq(b + 1), eq['bands.$b.freq']));
        put('$base/${eqGain(b + 1).path}', param(eqGain(b + 1), eq['bands.$b.gain']));
        put('$base/${eqQ(b + 1).path}', param(eqQ(b + 1), eq['bands.$b.q']));
      }
    }

    // Inserción (solo se vio apagada, sin efecto elegido).
    final ins = g('insert');
    if (ins.isNotEmpty) {
      put('$base/insert/on', onOff(ins['insX.0.on']));
      if (g('insert', 'mixer')['insX.0.rtn.src'] == 0) put('$base/insert/sel', 0);
    }

    // Envíos: grupo 4 = buses 1-6, grupo 2 = envíos a efectos (mix 07-10).
    final sends = g('sends');
    for (final (group, first, count) in [(4, 1, 6), (2, 7, 4)]) {
      for (var n = 0; n < count; n++) {
        final key = 'mix.sends.${group}_$n';
        if (!sends.containsKey('$key.lvl')) continue;
        final mixBase = '$base/mix/${'${first + n}'.padLeft(2, '0')}';
        put('$mixBase/level', fader(sends['$key.lvl']));
        put('$mixBase/grpon', onOff(sends['$key.on']));
        final tap = sends['$key.tap'];
        if (tap is int && tap >= 1 && tap <= kTaps.length) put('$mixBase/tap', tap - 1);
      }
    }
  }

  // Links de canales y de buses: Mixing Station lo marca en cada tira del par.
  for (final (i, pair) in kChannelPairs.indexed) {
    final l = _linked(strips, i * 2);
    if (l != null) put('/config/chlink/$pair', l);
  }
  for (final (i, pair) in kBusPairs.indexed) {
    final l = _linked(strips, kInputs.length + i * 2);
    if (l != null) put('/config/buslink/$pair', l);
  }

  // Efectos: el número de tipo es el mismo de la consola; los valores, en unidades reales.
  final fx = (j['fx'] as List?) ?? const [];
  for (final (slot0, raw) in fx.indexed) {
    if (slot0 >= 4 || raw is! Map) continue;
    final slot = slot0 + 1;
    final type = fxTypeAt(raw['fxType'] as int?);
    if (type == null) continue;
    put(fxTypeAddress(slot), raw['fxType']);
    for (final (i, c) in type.params.indexed) {
      final v = raw['val-$i'];
      final Object? osc = switch (c) {
        Choice() when v is bool => v ? 1 : 0,
        Choice() when v is int && v >= 0 && v < c.options.length => v,
        // Algunas frecuencias las guarda en kHz (el DAMPING del Hall: 5.74 = 5k74).
        Param() when v is num && v < c.min && v * 1000 >= c.min && v * 1000 <= c.max =>
          c.toOsc(v * 1000.0),
        Param() when v is num => c.toOsc(v.toDouble()),
        _ => null,
      };
      put(fxParamAddress(slot, i), osc);
    }
  }
  return out;
}

int? _linked(List strips, int i) {
  if (i + 1 >= strips.length) return null;
  final s = strips[i];
  if (s is! Map) return null;
  final Object? a = s['data']?['link']?['generic']?['linked'];
  return a is bool ? (a ? 1 : 0) : null;
}

/// La escena traducida al texto de X AIR Edit. Lo que no se sabe va como `?`: al cargarla,
/// eso no se toca en la consola.
String mixingStationSceneText(String text, List<String> nodes) {
  final values = mixingStationValues(text);
  final lines = <String>[];
  for (final node in nodes) {
    final line = nodeText(node, (a) => values[a], partial: true);
    if (line != null && line.replaceAll('?', '').trim().isNotEmpty) lines.add('$node $line');
  }
  return '${lines.join('\n')}\n';
}

/// Cuántas bandas de EQ paramétrico tiene la tira.
int eqBands(String id) => isMic(id) || isInput(id) ? 4 : 6;
