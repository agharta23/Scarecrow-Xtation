/// Efectos de la X18: 4 ranuras. La lista de efectos está en `fx_types.dart`.
library;

import 'channel_params.dart';
import 'fx_types.dart';

const int kFxSlots = 4;

/// Índice del "Stereo Delay" (DLY) en /fx/N/type.
const int kFxTypeStereoDelay = 10;

const double kDelayMinMs = 1;
const double kDelayMaxMs = 3000;

String fxTypeAddress(int slot) => '/fx/$slot/type';

/// [index] desde 0.
String fxParamAddress(int slot, int index) => '/fx/$slot/par/${'${index + 1}'.padLeft(2, '0')}';

FxType? fxTypeAt(int? index) =>
    index == null || index < 0 || index >= kFxTypes.length ? null : kFxTypes[index];

/// Pasa un texto de escena ('5k74', '-24', 'ALL') al valor OSC de ese parámetro.
Object? fxSceneValue(Control c, String text) {
  if (c is Choice) {
    final i = c.options.indexOf(text);
    return i < 0 ? null : i;
  }
  final k = RegExp(r'^(\d+)k(\d*)$').firstMatch(text);
  final v = k == null
      ? double.tryParse(text)
      : double.parse('${k[1]}.${k[2]!.isEmpty ? 0 : k[2]}') * 1000;
  return v == null ? null : (c as Param).toOsc(v);
}

/// Tiempo en ms <-> valor OSC 0..1 (lineal de 1 a 3000 ms, igual en todos los delays).
double delayMsToValue(double ms) =>
    ((ms - kDelayMinMs) / (kDelayMaxMs - kDelayMinMs)).clamp(0.0, 1.0).toDouble();

double delayValueToMs(double v) => kDelayMinMs + v * (kDelayMaxMs - kDelayMinMs);

/// Si el tiempo no entra en el delay, lo parte a la mitad: sigue a tempo.
double fitDelayMs(double ms) {
  var out = ms;
  while (out > kDelayMaxMs) {
    out /= 2;
  }
  return out < kDelayMinMs ? kDelayMinMs : out;
}
