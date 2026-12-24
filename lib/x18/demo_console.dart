import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../logic/db_scale.dart';
import '../osc/osc_message.dart';
import 'channel_params.dart';
import 'curves.dart';
import 'fx.dart';
import 'scene.dart';
import 'strip_ids.dart';
import 'x18_client.dart';

/// Pasa un .scn de X-AIR Edit a los valores OSC que mandaría la consola.
void loadScene(String text, void Function(String address, Object value) set) {
  Scene(text).values.forEach(set);
  for (final id in kConsoleStrips) {
    final solo = soloAddress(id);
    if (solo != null) set(solo, 0);
  }
}

/// X18 de mentira que vive dentro de la app, para probarla sin la consola: guarda
/// los valores, contesta los pedidos e inventa una banda tocando. No usa la red.
class DemoConsole {
  DemoConsole(String scene) {
    loadScene(scene, (a, v) => values[a] = v);
    for (final id in kInputs) {
      values[onAddress(id)] = 1; // la escena está guardada con todo en mute
    }
    values[kRtaSource] = 0;
    values[kRtaPos] = 0;
    values['/-snap/index'] = 1;
    for (var n = 1; n <= 64; n++) {
      values[snapNameAddress(n)] = '';
    }
  }

  /// Snapshots de mentira: número -> todos los valores.
  final Map<int, Map<String, Object>> _snaps = {};

  static Future<DemoConsole> load() async =>
      DemoConsole(await rootBundle.loadString('assets/demo.scn'));

  static const Duration frame = Duration(milliseconds: 50);

  final Map<String, Object> values = {};
  final _rnd = math.Random(4);
  final List<double> _gate = List.filled(16, 0);
  final List<double> _comp = List.filled(16, 0);
  List<double> _bins = List.filled(100, -90);
  double _time = 0;
  bool _rta = false;

  /// Lo que contestaría la consola a [m].
  List<OscMessage> handle(OscMessage m) {
    if (m.address == '/meters') {
      if (m.args.first == kRtaBank) _rta = true;
      return const [];
    }
    if (m.address == '/node') {
      final path = m.args.first as String;
      if (path != '-stat/rta') {
        final text = nodeText('/$path', (a) => values[a]);
        return text == null ? const [] : [OscMessage('node', ['/$path $text\n'])];
      }
      final n = values[kRtaSource] as int;
      final name = n < 16 ? 'Ch${'${n + 1}'.padLeft(2, '0')} ${values[kRtaPos] == 1 ? 'POST' : 'PRE'}' : 'Fuente $n';
      return [OscMessage('node', ['/-stat/rta $name\n'])];
    }
    if (m.address == '/-snap/save') {
      _snaps[m.args.first as int] = Map.of(values);
      values['/-snap/index'] = m.args.first;
      return const [];
    }
    if (m.address == '/-snap/load') {
      final kept = {
        for (final e in values.entries)
          if (e.key.startsWith('/-snap/')) e.key: e.value,
      };
      values
        ..addAll(_snaps[m.args.first] ?? const {})
        ..addAll(kept)
        ..['/-snap/index'] = m.args.first;
      return const [];
    }
    if (m.args.isNotEmpty) {
      values[m.address] = m.args.first;
      if (m.address.startsWith('/fx/') && m.address.endsWith('/type')) _loadEffect(m);
      return const [];
    }
    final v = values[m.address];
    return v == null ? const [] : [OscMessage(m.address, [v])];
  }

  /// Al cambiar de efecto, la consola arranca con los valores de fábrica del nuevo.
  void _loadEffect(OscMessage m) {
    final slot = int.parse(m.address.split('/')[2]);
    values.removeWhere((a, _) => a.startsWith('/fx/$slot/par/'));
    final params = fxTypeAt(m.args.first as int)?.params ?? const <Control>[];
    for (final (i, c) in params.indexed) {
      values[fxParamAddress(slot, i)] = switch (c) {
        Param() => c.toOsc(c.reset ?? (c.log ? math.sqrt(c.min * c.max) : (c.min + c.max) / 2)),
        Choice() => c.labelEs == 'ACTIVO' ? 1 : 0,
      };
    }
  }

  /// Vúmetros, reducción y espectro del cuadro siguiente.
  List<OscMessage> nextFrame() {
    _time += frame.inMilliseconds / 1000;
    final ch = [for (var i = 0; i < 16; i++) _play(i)];
    for (var i = 0; i < 16; i++) {
      final b = '/ch/${'${i + 1}'.padLeft(2, '0')}';
      final gate = _reduction(b, 'gate', ch[i], (p) => gateOutput(ch[i],
          mode: p('mode').toInt(), thr: linValue(p('thr'), -80, 0), range: linValue(p('range'), 3, 60)));
      _gate[i] += (gate - _gate[i]) * 0.5;
      final comp = _reduction(b, 'dyn', ch[i], (p) => dynOutput(ch[i],
          mode: p('mode').toInt(),
          thr: linValue(p('thr'), -60, 0),
          ratio: kDynRatios[p('ratio').toInt()],
          knee: (p('knee') * 5).round(),
          gain: 0));
      _comp[i] += (comp - _comp[i]) * 0.5;
    }
    final mixes = [for (var mix = 0; mix <= 10; mix++) _sum(ch, mix)];
    return [
      OscMessage(kDynBank, [
        meterBlob([
          for (final g in _gate) -g,
          for (final g in _comp) -g,
          for (var i = 0; i < 7; i++) 0,
        ])
      ]),
      OscMessage(kMeterBank, [
        meterBlob([
          ...ch,
          for (var i = 0; i < 10; i++) mixes[7] - 6 - i % 2,
          for (var i = 1; i <= 6; i++) mixes[i],
          for (var i = 7; i <= 10; i++) mixes[i],
          mixes[0], mixes[0] - 0.6, -90, -90, //
        ])
      ]),
      if (_rta) OscMessage(kRtaBank, [meterBlob(_spectrum(ch))]),
    ];
  }

  /// Nivel del canal [i]: los seis primeros pegan como batería y bajo; el resto
  /// va en frases, como voces y teclas.
  double _play(int i) {
    final noise = _rnd.nextDouble() * 2;
    if (i < 6) {
      const every = [2.0, 2.0, 8.0, 0.5, 4.0, 1.0]; // en tiempos
      const start = [0.0, 1.0, 6.5, 0.0, 0.0, 0.0];
      final beat = _time * 112 / 60 - start[i];
      final since = (beat % every[i]) * 60 / 112;
      return math.max(-6 - i % 3 * 3 - since * (i == 5 ? 25 : 70) - noise, -62);
    }
    if (math.sin(_time / 3 + i * 1.7) < -0.45) return -58 - noise;
    return -17 + 6 * math.sin(_time * 1.3 + i) + 5 * math.sin(_time * 7 + i * 2) - noise;
  }

  double _reduction(
      String base, String part, double db, double Function(double Function(String)) output) {
    if (values['$base/$part/on'] != 1) return 0;
    double p(String name) => (values['$base/$part/$name'] as num? ?? 0).toDouble();
    return (db - output(p)).clamp(0.0, 60.0).toDouble();
  }

  double _sum(List<double> ch, int mix) {
    var power = 1e-9;
    for (var i = 0; i < 16; i++) {
      final id = kMicChannels[i];
      final level = values[faderAddress(id, mix)];
      if (values[onAddress(id)] != 1 || level is! double || level <= 0) continue;
      power += math.pow(10, (ch[i] + levelToDb(level)) / 10);
    }
    return math.min(10 * math.log(power) / math.ln10, 0);
  }

  List<double> _spectrum(List<double> ch) {
    const centers = [18, 40, 28, 62, 72, 22, 48, 55, 42, 52, 50, 46, 54, 45, 49, 51];
    final source = values[kRtaSource] as int;
    final parts = source < 16 ? [source] : [for (var i = 0; i < 16; i++) i];
    double shape(int b, int i) {
      final c = centers[i];
      return ch[i] -
          12 +
          math.max(-math.pow((b - c) / 5.5, 2).toDouble(),
              -9 - math.pow((b - c - 17) / 7.5, 2).toDouble());
    }

    return _bins = [
      for (var b = 0; b < 100; b++)
        math.max(
            parts.map((i) => shape(b, i)).reduce(math.max) - _rnd.nextDouble() * 5, _bins[b] - 1.2)
    ].map((db) => math.max(db, -90.0)).toList();
  }
}

/// Arma un blob de /meters, como los manda la consola.
Uint8List meterBlob(List<num> db) {
  final bd = ByteData(4 + db.length * 2)..setInt32(0, db.length, Endian.little);
  for (var i = 0; i < db.length; i++) {
    bd.setInt16(4 + i * 2, (db[i] * 256).round(), Endian.little);
  }
  return bd.buffer.asUint8List();
}
