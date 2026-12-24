/// Détection de larsen sur le RTA de la console (100 points, 20 Hz à 20 kHz).
///
/// Portage fidèle de `antilarsen.py` (Detecteur, montee, accroche) de Guillaume Celicourt,
/// vérifié sur une vraie XR12 (larsen à 114 Hz). Ne dépend ni de l'écran ni du réseau.
library;

import 'dart:math' as math;

// ---------------------------------------------------------------- réglages
const double kSensitivityDb = 12; // une fréquence doit dépasser ses voisines d'autant de dB
const double kMinLevelDb = -125; // en dessous, on ignore. Le RTA de la XR est très bas (fond à -128)
const double kHoldS = 0.4; // la fréquence doit tenir ce temps (d'écoute du bus) avant d'agir

/// Détection précoce : une fréquence qui MONTE régulièrement, avant d'être franchement forte.
const bool kEarly = true;
const double kSlopeDbS = 5; // au moins 5 dB par seconde...
const double kSlopeDurationS = 0.4; // ... pendant au moins 0,4 s, de façon régulière
const double kSlopeEmergence = 0.5; // et déjà ressortir de la moitié de la sensibilité

/// Sous 250 Hz, la basse et la grosse caisse ressortent souvent : pour GARDER un creux grave,
/// il faut ressortir de 6 dB de plus que la sensibilité.
const double kLowHz = 250;
const double kLowMarginDb = 6;
// -------------------------------------------------------------------------

const int kRtaBins = 100;

/// Fréquence de chaque point du RTA : f(i) = 20 × 10^(3i/99).
final List<double> kRtaFreq = [
  for (var i = 0; i < kRtaBins; i++) 20.0 * math.pow(10, 3.0 * i / (kRtaBins - 1)).toDouble(),
];

double octaves(double a, double b) => (math.log(a / b) / math.ln2).abs();

String fmtHz(double f) {
  if (f >= 1000) {
    final k = f / 1000;
    final s = k >= 10 ? k.toStringAsFixed(1) : k.toStringAsFixed(2);
    return '${s.replaceAll(RegExp(r'\.?0+$'), '').replaceAll('.', ',')} kHz';
  }
  return '${f.round()} Hz';
}

/// Un point du RTA qui ressort : son niveau et de combien il dépasse ses voisins.
class Peak {
  const Peak(this.bin, this.level, this.rise);
  final int bin;
  final double level;
  final double rise;
  double get freq => kRtaFreq[bin];
}

/// Cherche une fréquence qui ressort nettement de ses voisines et qui tient.
class Detector {
  double sensitivity = kSensitivityDb;
  double minLevel = kMinLevelDb;
  double hold = kHoldS;
  bool early = kEarly;

  /// Point -> instant où il a commencé à ressortir.
  Map<int, double> followed = {};

  /// Point -> (instant, niveau) récents, pour la détection précoce.
  Map<int, List<(double, double)>> curves = {};

  /// Points confirmés par la montée (pour l'affichage).
  Set<int> earlyBins = {};

  void clear() {
    followed = {};
    curves = {};
    earlyBins = {};
  }

  List<Peak> peaks(List<double> rta, [double? threshold]) {
    final seuil = threshold ?? sensitivity;
    final out = <Peak>[];
    for (var i = 2; i < kRtaBins - 2; i++) {
      final v = rta[i];
      if (v < minLevel || v < rta[i - 1] || v < rta[i + 1]) continue;
      final voisins = <double>[
        for (var j = math.max(0, i - 8); j < math.min(kRtaBins, i + 9); j++)
          if ((j - i).abs() > 1) rta[j],
      ]..sort();
      final fond = voisins[voisins.length ~/ 2];
      if (v - fond >= seuil) out.add(Peak(i, v, v - fond));
    }
    return out;
  }

  static int? _near(Map<int, Object> m, int i) {
    for (final j in [i, i - 1, i + 1]) {
      if (m.containsKey(j)) return j;
    }
    return null;
  }

  /// Larsens confirmés. [now] est le temps d'écoute de ce bus, en secondes.
  List<Peak> analyse(List<double> rta, double now) {
    final pics = peaks(rta);
    final seen = <int, double>{};
    for (final p in pics) {
      final prev = _near(followed, p.bin); // le pic peut glisser d'un point
      seen[p.bin] = prev != null ? followed[prev]! : now;
    }
    followed = seen;
    final conf = <Peak>[
      for (final p in pics)
        if (now - seen[p.bin]! >= hold) p,
    ];
    earlyBins = {};
    if (early) {
      final already = {for (final p in conf) p.bin};
      final next = <int, List<(double, double)>>{};
      for (final p in peaks(rta, sensitivity * kSlopeEmergence)) {
        final prev = _near(curves, p.bin);
        final c = <(double, double)>[
          if (prev != null)
            for (final x in curves[prev]!)
              if (now - x.$1 <= 1.0) x,
          (now, p.level),
        ];
        next[p.bin] = c;
        if (!already.contains(p.bin) && rising(c)) {
          conf.add(p);
          earlyBins.add(p.bin);
        }
      }
      curves = next;
    }
    return conf;
  }

  /// Il se passe quelque chose : on reste à l'écoute de ce bus.
  bool get busy => followed.isNotEmpty || curves.values.any((c) => c.length >= 3);
}

/// La courbe (instant, niveau) monte-t-elle régulièrement d'au moins [kSlopeDbS] dB/s ?
bool rising(List<(double, double)> c) {
  if (c.length < 5 || c.last.$1 - c.first.$1 < kSlopeDurationS) return false;
  final n = c.length;
  final mt = c.fold<double>(0, (s, p) => s + p.$1) / n;
  final mv = c.fold<double>(0, (s, p) => s + p.$2) / n;
  final stt = c.fold<double>(0, (s, p) => s + (p.$1 - mt) * (p.$1 - mt));
  if (stt <= 0) return false;
  final pente = c.fold<double>(0, (s, p) => s + (p.$1 - mt) * (p.$2 - mv)) / stt;
  final svv = c.fold<double>(0, (s, p) => s + (p.$2 - mv) * (p.$2 - mv));
  final r2 = svv > 0 ? pente * pente * stt / svv : 0.0;
  return pente >= kSlopeDbS && r2 >= 0.8;
}

/// Pics qui TIENNENT (au moins [Detector.hold]) : seuls eux empêchent un creux de revenir.
/// Une note de musique brève ne bloque pas le retour.
List<Peak> hooked(Detector det, List<double> rta, double now) => [
  for (final p in det.peaks(rta))
    if (now - (det.followed[p.bin] ?? now) >= det.hold &&
        !(p.freq < kLowHz && p.rise < det.sensitivity + kLowMarginDb))
      p,
];
