import 'lang.dart';
import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Mide cuánto tarda cada cuadro, para saber si la app anda fluida en una tablet.
/// Se ve en el menú y en el registro de Android.
class FrameStats {
  static String summary = t('midiendo…', 'measuring…');
  static final List<FrameTiming> _frames = [];
  static bool _on = false;

  static void start() {
    if (_on) return;
    _on = true;
    SchedulerBinding.instance.addTimingsCallback(_add);
  }

  // ---------- cuánto tarda en verse una acción ----------

  static String? _what;
  static int _at = 0;
  static int _bakes = 0;

  /// Piezas repintadas desde que arrancó (las cuenta Baked).
  static int bakes = 0;

  /// Anotar un toque: al rato se informa cuánto tardó en verse y cuál fue el peor cuadro.
  static void mark(String what) {
    if (!_on) return;
    _what = what;
    _at = Timeline.now;
    _bakes = bakes;
    final at = _at;
    Timer(const Duration(milliseconds: 600), () {
      if (_at == at) _bakes = bakes - _bakes;
    });
  }

  static final List<FrameTiming> _after = [];

  static void _report(List<FrameTiming> timings) {
    final what = _what;
    if (what == null) return;
    int us(FrameTiming f, FramePhase p) => f.timestampInMicroseconds(p);
    _after.addAll(timings.where((f) => us(f, FramePhase.buildStart) >= _at));
    if (_after.isEmpty || us(_after.last, FramePhase.rasterFinish) - _at < 800000) return;
    final near = _after.where((f) => us(f, FramePhase.buildStart) - _at < 600000).toList();
    _after.clear();
    _what = null;
    if (near.isEmpty) return;
    String ms(int v) => (v / 1000).round().toString();
    final worst = near.reduce((a, b) =>
        a.buildDuration + a.rasterDuration > b.buildDuration + b.rasterDuration ? a : b);
    final slow = near.where((f) => f.buildDuration + f.rasterDuration > const Duration(milliseconds: 34));
    final settled = slow.isEmpty ? near.first : slow.last;
    debugPrint('X18 TOQUE $what: primer cuadro a los ${ms(us(near.first, FramePhase.rasterFinish) - _at)} ms, '
        'listo a los ${ms(us(settled, FramePhase.rasterFinish) - _at)} ms · peor cuadro: armar '
        '${ms(worst.buildDuration.inMicroseconds)} + dibujar ${ms(worst.rasterDuration.inMicroseconds)} ms · '
        '$_bakes piezas');
  }

  static void _add(List<FrameTiming> timings) {
    _report(timings);
    _frames.addAll(timings);
    if (_frames.length < 100) return;
    double ms(Duration d) => d.inMicroseconds / 1000;
    double mean(double Function(FrameTiming) f) =>
        _frames.map(f).reduce((a, b) => a + b) / _frames.length;
    final slow = _frames.where((f) => ms(f.totalSpan) > 34).length;
    final seconds = (_frames.last.timestampInMicroseconds(FramePhase.rasterFinish) -
            _frames.first.timestampInMicroseconds(FramePhase.rasterFinish)) /
        1e6;
    summary = t('${(_frames.length / seconds).round()} cuadros/s · '
        'armar ${mean((f) => ms(f.buildDuration)).toStringAsFixed(1)} ms · '
        'dibujar ${mean((f) => ms(f.rasterDuration)).toStringAsFixed(1)} ms · '
        'lentos ${(100 * slow / _frames.length).round()}%', '${(_frames.length / seconds).round()} fps · '
        'build ${mean((f) => ms(f.buildDuration)).toStringAsFixed(1)} ms · '
        'raster ${mean((f) => ms(f.rasterDuration)).toStringAsFixed(1)} ms · '
        'slow ${(100 * slow / _frames.length).round()}%');
    debugPrint('X18 $summary');
    _frames.clear();
  }
}
