/// Anti-larsen pour XR12 / XR16 / XR18, intégré à Scarecrow Xtation.
///
/// Portage de `antilarsen_geq.py` et `antilarsen.py` de Guillaume Celicourt (version du 16/12/2026).
/// Le son ne passe jamais par le téléphone : on lit le RTA de la console en OSC, on repère une fréquence
/// qui accroche et on la baisse dans un égaliseur de la console.
///
/// * Aux (bus 1 à 4) : égaliseurs 31 bandes (Dual GEQ) en insertion. Bus 1 = FX 3 A, bus 2 = FX 3 B,
///   bus 3 = FX 4 A, bus 4 = FX 4 B. FX 1 et FX 2 ne sont jamais touchés. Creux en cloche.
/// * Main (LR) : plus de rack libre, donc creux étroits (Q 10) dans les bandes LIBRES de l'EQ paramétrique
///   de la tranche LR (gain à 0 dB au lancement), comme `antilarsen.py`. Les bandes réglées ne sont jamais touchées.
/// * Sonnage : creux fixes, sans retour, dans l'EQ paramétrique de la tranche (le 31 bandes reste libre).
///
/// La console n'a qu'un RTA : sa source passe d'une sortie surveillée à l'autre. Tous les délais sont
/// comptés en temps d'écoute de chaque sortie.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../osc/osc_message.dart';
import '../x18/fx.dart';
import '../x18/param_store.dart';
import '../x18/x18_client.dart';
import 'app_state.dart';
import 'larsen_detector.dart';
import 'spectrum.dart' show decodeMeterBlob;

// ---------------------------------------------------------------- réglages (ceux de antilarsen.py)
const double kFirstCutDb = 6; // premier creux : directement -6 dB
const double kStepCutDb = 2; // si ça accroche encore : 2 dB de plus à chaque fois
const double kMaxCutDb = 10; // jamais plus de 10 dB
const double kReturnS = 0.5; // n'accroche plus depuis 0,5 s : retour à la courbe de départ
const double kAntiPumpS = 10; // raccroche moins de 10 s après un retour : creux d'avant tout de suite
const double kPumpFactor = 1.5; // ... et retour suivant 1,5 fois plus lent
const double kPumpMax = 8; // au plus 8 × 0,5 s = 4 s
const double kWaitS = 0.5; // entre deux creusages de la même bande
const double kBell = 0.5; // les deux bandes voisines baissent de moitié
const double kQNotch = 10; // Q 10 : le plus étroit (environ 1/7 d'octave)

const double kSettleS = 0.15; // après un changement de source, on jette le RTA
const double kListenS = 0.5; // écoute normale d'une sortie
const double kListenMaxS = 3; // au plus, quand il s'y passe quelque chose
const double kListenSilentS = 0.25; // sortie sans signal : on passe vite
const double kAsleepS = 5; // sans signal depuis 5 s : en veille
const double kRevisitS = 4; // une sortie en veille est réécoutée toutes les 4 s
const Duration kTick = Duration(milliseconds: 40);
// -------------------------------------------------------------------------

const List<double> kGeqFreqs = [
  20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, //
  1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000, 20000,
];
const int kGeqN = 31;
const double kGeqDb = 15;
const int kDualGeq = 27; // type X Air "Dual GEQ" ; 28 = GEQ stéréo
const Set<int> kGeqTypes = {27, 28};

/// Codes d'insertion : 5 = FX 3 A, 6 = FX 3 B, 7 = FX 4 A, 8 = FX 4 B.
const Map<int, int> kAssign = {1: 5, 2: 6, 3: 7, 4: 8};
const List<int> kAuxes = [1, 2, 3, 4];

/// 0 = Main (LR), 1 à 4 = Aux.
const List<int> kOutputs = [0, 1, 2, 3, 4];

const int kPeqBands = 6;
const int kPeq = 2; // type de bande « PEQ »

int rackOf(int code) => (code + 1) ~/ 2;
bool isB(int code) => code.isEven;

/// Source du RTA : bus N = 20 + N, LR = 31.
int rtaSourceFor(int out) => out == 0 ? 31 : 20 + out;

String outName(int out) => out == 0 ? 'Main' : 'Aux $out';

int bandOf(double freq) {
  var best = 0;
  for (var k = 1; k < kGeqN; k++) {
    if (octaves(kGeqFreqs[k], freq) < octaves(kGeqFreqs[best], freq)) best = k;
  }
  return best;
}

double geqToDb(double v) => ((v * 2 * kGeqDb - kGeqDb) * 2).round() / 2;
double dbToGeq(double db) => ((db + kGeqDb) / (2 * kGeqDb)).clamp(0.0, 1.0);

// Échelles X Air : fréquence log 20 Hz à 20 kHz, gain linéaire -15 à +15 dB, Q log 10 à 0,3.
double fToVal(double f) => (math.log(f / 20) / math.log(1000)).clamp(0.0, 1.0);
double valToF(double v) => 20 * math.pow(1000, v).toDouble();
double gToVal(double g) => ((g + 15) / 30).clamp(0.0, 1.0);
double valToG(double v) => ((v * 30 - 15) * 4).round() / 4;
double qToVal(double q) => (math.log(q / 10) / math.log(0.3 / 10)).clamp(0.0, 1.0);
double valToQ(double v) => 10 * math.pow(0.3 / 10, v).toDouble();

/// Une bande de l'EQ paramétrique d'une tranche.
class PeqBand {
  const PeqBand(this.type, this.f, this.g, this.q);
  final int type;
  final double f;
  final double g;
  final double q;

  PeqBand withG(double v) => PeqBand(type, f, v, q);

  Map<String, dynamic> toJson() => {'type': type, 'f': f, 'g': g, 'q': q};
  static PeqBand fromJson(Map<String, dynamic> j) => PeqBand(
    (j['type'] as num).toInt(),
    (j['f'] as num).toDouble(),
    (j['g'] as num).toDouble(),
    (j['q'] as num).toDouble(),
  );

  /// Bande libre : réglée nulle part (gain à 0 dB) et pas en coupe-bas / coupe-haut.
  bool get free => type != 0 && type != 5 && g.abs() < 0.3;
}

/// Un retour récent, pour l'anti-pompage.
class _Release {
  _Release(this.at, this.key, this.depth, this.mult, this.freq);
  final double at;
  final int key;
  final double depth;
  final double mult;
  final double freq;
}

/// État d'une sortie. Les temps sont en temps d'écoute de cette sortie ([clock]).
class AlOut {
  AlOut(this.n);
  final int n;
  bool get isMain => n == 0;
  String get base => isMain ? '/lr' : '/bus/$n';

  bool watched = true;
  final Detector det = Detector();
  double clock = 0;

  // 31 bandes (Aux)
  List<double>? geqBase; // la courbe au lancement : la référence
  final Map<int, double> notch = {}; // bande centrale -> profondeur (dB, négative)
  final Set<int> fixed = {}; // creux fixes du sonnage dans le 31 bandes

  // EQ paramétrique de la tranche (Main : anti-larsen ; Aux : sonnage)
  Map<int, PeqBand>? peqBase;
  final Map<int, double> peqNotch = {}; // bande -> fréquence visée
  final Map<int, PeqBand> peqFixed = {}; // bande -> état d'avant (creux fixes)
  final Map<int, double> peqLast = {};

  // retour et anti-pompage : clé = bande 31 (Aux) ou bande PEQ (Main)
  final Map<int, double> held = {}; // clé -> dernier instant où ça accrochait
  final List<_Release> released = [];
  final Map<int, double> mult = {};
  final Map<int, double> last = {};

  double signalAt = -99; // dernier instant (réel) avec du signal
  double visitAt = -99; // dernière écoute (réelle)

  bool asleep(double now) => now - signalAt >= kAsleepS;
  bool get busy => det.busy || held.isNotEmpty;

  int get cuts => isMain ? peqNotch.length : notch.length + peqFixed.length;
  int get fixedCuts => fixed.length + peqFixed.length;

  /// Valeur voulue pour la bande j : la référence + la cloche la plus profonde qui la touche.
  double target(int j) {
    var x = 0.0;
    notch.forEach((k, d) {
      if (k == j) {
        x = math.min(x, d);
      } else if ((k - j).abs() == 1) {
        x = math.min(x, d * kBell);
      }
    });
    return geqBase![j] + x;
  }

  void reset() {
    det.clear();
    clock = 0;
    geqBase = null;
    notch.clear();
    fixed.clear();
    peqBase = null;
    peqNotch.clear();
    peqFixed.clear();
    peqLast.clear();
    held.clear();
    released.clear();
    mult.clear();
    last.clear();
    signalAt = visitAt = -99;
  }
}

class AntiLarsen extends ChangeNotifier {
  AntiLarsen(this.app);
  final AppState app;

  static const _prefsKey = 'antiLarsen';

  /// En marche.
  bool running = false;

  /// L'utilisateur l'a allumé : il repart tout seul à la prochaine connexion (mixer complet).
  bool wanted = false;

  /// Installation des égaliseurs en cours.
  bool installing = false;
  bool ringOut = false; // sonnage

  double sensitivity = kSensitivityDb;
  double maxCut = kMaxCutDb;
  double returnS = kReturnS;
  double minLevel = kMinLevelDb;
  bool early = kEarly;

  final Map<int, AlOut> outs = {for (final n in kOutputs) n: AlOut(n)};

  /// Sortie affichée et sortie écoutée par le RTA.
  int view = 1;
  int? active;

  /// Ce que le programme a fait en dernier, et ce qui ne va pas.
  String lastAction = '';
  List<String> installNotes = [];

  List<double>? rta;
  double _rtaAt = -99;
  List<Peak> confirmed = const [];
  bool rtaOk = false;

  final Stopwatch _sw = Stopwatch()..start();
  double _now() => _sw.elapsedMicroseconds / 1e6;

  Timer? _timer;
  double _lastTick = 0;
  double _since = 0; // changement de source
  double _listen = 0;
  double _enforced = -99;
  double _sourceSent = -99;
  double _notified = -99;
  int? _rtaOriginal;
  bool _loaded = false;
  Map<String, dynamic> _saved = {};
  Timer? _saveTimer;
  final List<VoidCallback> _undo = [];

  ParamStore get _p => app.params;

  // ---------------------------------------------------------------- réglages sauvés

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _saved = j;
      wanted = j['on'] as bool? ?? false;
      sensitivity = (j['sens'] as num?)?.toDouble() ?? sensitivity;
      maxCut = (j['max'] as num?)?.toDouble() ?? maxCut;
      returnS = (j['ret'] as num?)?.toDouble() ?? returnS;
      minLevel = (j['min'] as num?)?.toDouble() ?? minLevel;
      early = j['early'] as bool? ?? early;
      final w = (j['watched'] as List?)?.map((e) => (e as num).toInt()).toSet();
      if (w != null) {
        for (final o in outs.values) {
          o.watched = w.contains(o.n);
        }
      }
    } catch (_) {
      _saved = {};
    }
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _saveNow);
  }

  Future<void> _saveNow() async {
    _saveTimer?.cancel();
    final geq = <String, dynamic>{};
    final peq = <String, dynamic>{};
    for (final o in outs.values) {
      if (o.geqBase != null && o.notch.isNotEmpty) {
        final touched = {
          for (final k in o.notch.keys)
            for (final j in [k - 1, k, k + 1])
              if (j >= 0 && j < kGeqN) j,
        };
        geq['${o.n}'] = {
          'base': {for (final j in touched) '$j': o.geqBase![j]},
          'notch': {for (final e in o.notch.entries) '${e.key}': e.value},
          'fixed': o.fixed.toList(),
        };
      } else if (o.geqBase == null && _saved['geq'] is Map && (_saved['geq'] as Map)['${o.n}'] != null) {
        geq['${o.n}'] = (_saved['geq'] as Map)['${o.n}']; // pas encore relu : on garde
      }
      if (o.peqBase != null && o.peqNotch.isNotEmpty) {
        peq['${o.n}'] = {
          for (final b in o.peqNotch.keys)
            '$b': {
              'f': o.peqNotch[b],
              'g': _peqBand(o, b)?.g ?? 0,
              'before': (o.peqFixed[b] ?? o.peqBase![b])!.toJson(),
              'fixed': o.peqFixed.containsKey(b),
            },
        };
      } else if (o.peqBase == null && _saved['peq'] is Map && (_saved['peq'] as Map)['${o.n}'] != null) {
        peq['${o.n}'] = (_saved['peq'] as Map)['${o.n}'];
      }
    }
    _saved = {
      'on': wanted,
      'sens': sensitivity,
      'max': maxCut,
      'ret': returnS,
      'min': minLevel,
      'early': early,
      'watched': [for (final o in outs.values) if (o.watched) o.n],
      'geq': geq,
      'peq': peq,
    };
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_saved));
    } catch (_) {}
  }

  /// Réglage changé dans l'écran.
  void settingsChanged() {
    for (final o in outs.values) {
      o.det.early = early;
    }
    _saveSoon();
    notifyListeners();
  }

  // ---------------------------------------------------------------- marche / arrêt

  /// À l'entrée dans le mixer complet : repart si l'utilisateur l'avait laissé allumé.
  Future<void> autoStart() async {
    await _load();
    if (wanted && !running) {
      await Future<void>.delayed(const Duration(seconds: 2)); // le temps de lire la console
      if (wanted && !running && app.console != null && !app.restricted) await start();
    }
  }

  Future<void> start() async {
    if (running || app.console == null) return;
    await _load();
    running = true;
    wanted = true;
    installing = true;
    installNotes = [];
    lastAction = '';
    for (final o in outs.values) {
      o.reset();
      o.det.early = early;
    }
    active = null;
    _undo.clear();
    notifyListeners();
    _rtaOriginal = _p.integer(kRtaSource);
    app.client.keepRta = true;
    app.client.sendNow(OscMessage('/meters', [kRtaBank]));
    try {
      await _install();
    } catch (e) {
      installNotes.add('Erreur à l’installation : $e');
    }
    if (!running) return;
    installing = false;
    _p.request(_eqAddresses(), first: true);
    _lastTick = _now();
    _timer?.cancel();
    _timer = Timer.periodic(kTick, (_) => _safeTick());
    unawaited(_saveNow());
    notifyListeners();
  }

  /// Arrêt : les creux temporaires sont enlevés (rien ne reste collé), les creux fixes restent.
  void stop({bool remember = true}) {
    if (!running) return;
    _timer?.cancel();
    _timer = null;
    for (final o in outs.values) {
      if (o.geqBase != null) {
        for (final k in [...o.notch.keys]) {
          if (!o.fixed.contains(k)) _removeGeq(o, k);
        }
      }
      if (o.isMain && o.peqBase != null) {
        for (final b in [...o.peqNotch.keys]) {
          if (!o.peqFixed.containsKey(b)) _restorePeq(o, b);
        }
      }
    }
    final before = _rtaOriginal;
    if (before != null && app.console != null) _p.setInteger(kRtaSource, before);
    app.client.keepRta = false;
    running = false;
    installing = false;
    active = null;
    rtaOk = false;
    if (!remember) wanted = false;
    unawaited(_saveNow());
    notifyListeners();
  }

  /// Bouton de l'écran.
  Future<void> toggle() async {
    if (running) {
      stop(remember: false);
    } else {
      await start();
    }
  }

  // ---------------------------------------------------------------- RTA

  /// Blob /meters/4 reçu (appelé par AppState).
  void onRta(Uint8List blob) {
    if (!running) return;
    final v = decodeMeterBlob(blob);
    if (v.length < kRtaBins) return;
    rta = v.sublist(0, kRtaBins);
    _rtaAt = _now();
  }

  void _listenTo(int out, double now) {
    if (out != active || _p.integer(kRtaSource) != rtaSourceFor(out)) {
      active = out;
      _since = now;
      _listen = 0;
      outs[out]!.visitAt = now;
      _p.setInteger(kRtaSource, rtaSourceFor(out));
      _sourceSent = now;
    }
  }

  int? _nextOut(double now) {
    final ready = [
      for (final o in outs.values)
        if (o.watched && _ready(o)) o.n,
    ];
    if (ready.isEmpty) return null;
    var cand = [
      for (final n in ready)
        if (!outs[n]!.asleep(now) || now - outs[n]!.visitAt >= kRevisitS || n == active) n,
    ];
    if (cand.isEmpty) cand = ready;
    final a = active;
    if (a != null && cand.contains(a)) return cand[(cand.indexOf(a) + 1) % cand.length];
    for (final n in cand) {
      if (n > (a ?? -1)) return n;
    }
    return cand.first;
  }

  bool _ready(AlOut o) => o.isMain ? o.peqBase != null : o.geqBase != null;

  // ---------------------------------------------------------------- installation des 31 bandes

  String _geqAddr(int out, int k) {
    final code = kAssign[out]!;
    return fxParamAddress(rackOf(code), (isB(code) ? 32 : 0) + k);
  }

  List<double>? _curveOf(int code) {
    final r = rackOf(code);
    final type = _p.integer(fxTypeAddress(r));
    if (type == null || !kGeqTypes.contains(type)) return null;
    final first = (isB(code) && type == kDualGeq) ? 32 : 0;
    final v = <double>[];
    for (var k = 0; k < kGeqN; k++) {
      final x = _p.number(fxParamAddress(r, first + k));
      if (x == null || x.isNaN) return null;
      v.add(x);
    }
    return v;
  }

  Future<bool> _waitFor(List<String> addresses, Duration timeout) async {
    final end = _now() + timeout.inMilliseconds / 1000;
    while (_now() < end) {
      if (!running) return false;
      if (addresses.every((a) => _p.raw(a) != null)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return addresses.every((a) => _p.raw(a) != null);
  }

  String _ch(int n) => '/ch/${'$n'.padLeft(2, '0')}';

  Future<void> _install() async {
    final q = <String>[
      for (var r = 1; r <= 4; r++) ...[fxTypeAddress(r), '/fx/$r/insert'],
      for (var n = 1; n <= 6; n++) ...['/bus/$n/insert/sel', '/bus/$n/insert/on'],
      for (var n = 1; n <= 16; n++) ...['${_ch(n)}/insert/sel', '${_ch(n)}/insert/on'],
      '/lr/insert/sel', '/lr/insert/on',
    ];
    _p.request(q, first: true);
    await _waitFor(q, const Duration(seconds: 3));
    if (!running) return;
    final geqRacks = [
      for (var r = 1; r <= 4; r++)
        if (kGeqTypes.contains(_p.integer(fxTypeAddress(r)))) r,
    ];
    final pq = [
      for (final r in geqRacks)
        for (var i = 0; i < 64; i++) fxParamAddress(r, i),
    ];
    if (pq.isNotEmpty) {
      _p.request(pq, first: true);
      await _waitFor(pq, const Duration(seconds: 3));
      if (!running) return;
    }

    int? sel(String base) => _p.integer('$base/insert/sel');

    // Qui utilise quel canal d'effet (code 1 à 8) ?
    final users = <int, List<String>>{};
    for (var n = 1; n <= 16; n++) {
      final s = sel(_ch(n));
      if (s != null && s >= 1 && s <= 8) users.putIfAbsent(s, () => []).add(_ch(n));
    }
    for (var n = 1; n <= 6; n++) {
      final s = sel('/bus/$n');
      if (s != null && s >= 1 && s <= 8) users.putIfAbsent(s, () => []).add('/bus/$n');
    }
    final lrSel = sel('/lr'); // LR : 1 à 4 = rack entier
    if (lrSel != null && lrSel >= 1 && lrSel <= 4) {
      users.putIfAbsent(lrSel * 2 - 1, () => []).add('/lr');
      users.putIfAbsent(lrSel * 2, () => []).add('/lr');
    }
    final ours = {for (final n in kAuxes) '/bus/$n'};
    final convert = [
      for (final r in {for (final c in kAssign.values) rackOf(c)})
        if (_p.integer(fxTypeAddress(r)) != kDualGeq) r,
    ];

    // 1) courbes à garder, lues AVANT de toucher à quoi que ce soit
    final move = <int, List<double>>{};
    for (final n in kAuxes) {
      final c = kAssign[n]!;
      final s = sel('/bus/$n');
      if (s == null || s < 1 || s > 8) continue;
      if (s == c && !convert.contains(rackOf(c))) continue; // déjà en place
      final curve = _curveOf(s);
      if (curve != null) move[n] = curve;
    }

    // 2) ce qui utilisait ces canaux perd son insertion
    final freed = <String>{};
    for (final r in convert) {
      for (final c in [r * 2 - 1, r * 2]) {
        freed.addAll((users[c] ?? const []).where((u) => !ours.contains(u)));
      }
    }
    for (final c in kAssign.values) {
      freed.addAll((users[c] ?? const []).where((u) => !ours.contains(u)));
    }
    for (final u in freed) {
      _p.setInteger('$u/insert/on', 0);
      _p.setInteger('$u/insert/sel', 0);
    }
    if (freed.isNotEmpty) {
      installNotes.add('Insertion reprise sans demander : ${freed.map(_nameOf).join(', ')}');
    }

    // 3) racks transformés en Dual GEQ
    for (final r in convert) {
      final old = _p.integer(fxTypeAddress(r));
      app.setFxType(r, kDualGeq);
      installNotes.add('FX $r -> Dual GEQ (remplace l’effet n° $old)');
    }
    if (convert.isNotEmpty) await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (!running) return;

    // 4) chaque canal reçoit la courbe de son bus (déplacée), ou est remis à plat s'il change de bus
    for (final n in kAuxes) {
      final c = kAssign[n]!;
      final already = sel('/bus/$n') == c && !convert.contains(rackOf(c));
      final vals = move[n];
      if (vals == null && already) continue;
      if (vals != null) installNotes.add('Courbe de l’Aux $n gardée (déplacée vers FX ${rackOf(c)} ${isB(c) ? 'B' : 'A'})');
      for (var k = 0; k < kGeqN; k++) {
        _p.setNumber(_geqAddr(n, k), vals?[k] ?? 0.5);
      }
    }

    // 5) insertions, toujours allumées
    for (final r in {for (final c in kAssign.values) rackOf(c)}) {
      _p.setInteger('/fx/$r/insert', 1);
    }
    for (final n in kAuxes) {
      _p.setInteger('/bus/$n/insert/sel', kAssign[n]!);
      _p.setInteger('/bus/$n/insert/on', 1);
    }

    // 6) relecture : la console a-t-elle suivi ?
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!running) return;
    final check = [
      for (final n in kAuxes) ...['/bus/$n/insert/sel', '/bus/$n/insert/on'],
      for (final r in {for (final c in kAssign.values) rackOf(c)}) fxTypeAddress(r),
    ];
    _p.forget(check);
    _p.request(check, first: true);
    await _waitFor(check, const Duration(seconds: 2));
    final missed = <String>[
      for (final n in kAuxes)
        if (_p.integer('/bus/$n/insert/sel') != kAssign[n] || _p.integer('/bus/$n/insert/on') != 1) 'Aux $n',
      for (final r in {for (final c in kAssign.values) rackOf(c)})
        if (_p.integer(fxTypeAddress(r)) != kDualGeq) 'FX $r',
    ];
    if (missed.isNotEmpty) installNotes.add('ATTENTION : la console n’a pas accepté : ${missed.join(', ')}');
    // remettre en mémoire ce qui n'a pas répondu, pour ne pas bloquer
    for (final n in kAuxes) {
      if (_p.raw('/bus/$n/insert/sel') == null) _p.setInteger('/bus/$n/insert/sel', kAssign[n]!);
      if (_p.raw('/bus/$n/insert/on') == null) _p.setInteger('/bus/$n/insert/on', 1);
    }
    // relire les 31 bandes
    final bands = [
      for (final n in kAuxes)
        for (var k = 0; k < kGeqN; k++) _geqAddr(n, k),
    ];
    _p.request(bands, first: true);
  }

  String _nameOf(String base) {
    if (base == '/lr') return 'Main';
    if (base.startsWith('/bus/')) return 'Aux ${base.substring(5)}';
    return 'voie ${int.parse(base.substring(4))}';
  }

  /// Insertions des Aux toujours allumées : si on les coupe ou les change ailleurs, on les remet.
  void _enforceInserts() {
    for (final n in kAuxes) {
      final s = _p.integer('/bus/$n/insert/sel');
      final on = _p.integer('/bus/$n/insert/on');
      if (s != null && s != kAssign[n]) _p.setInteger('/bus/$n/insert/sel', kAssign[n]!);
      if (on != null && on != 1) _p.setInteger('/bus/$n/insert/on', 1);
    }
  }

  // ---------------------------------------------------------------- EQ paramétrique des tranches

  List<String> _eqAddresses() => [
    for (final o in outs.values) ...[
      '${o.base}/eq/on',
      '${o.base}/eq/mode',
      for (var b = 1; b <= kPeqBands; b++)
        for (final x in ['type', 'f', 'g', 'q']) '${o.base}/eq/$b/$x',
    ],
  ];

  PeqBand? _peqBand(AlOut o, int b) {
    final t = _p.integer('${o.base}/eq/$b/type');
    final f = _p.number('${o.base}/eq/$b/f');
    final g = _p.number('${o.base}/eq/$b/g');
    final q = _p.number('${o.base}/eq/$b/q');
    if (t == null || f == null || g == null || q == null) return null;
    return PeqBand(t, valToF(f), valToG(g), valToQ(q));
  }

  bool eqOn(AlOut o) => _p.integer('${o.base}/eq/on') != 0;
  bool eqIsPeq(AlOut o) {
    final m = _p.integer('${o.base}/eq/mode');
    return m == null || m == 0;
  }

  void _setPeq(AlOut o, int b, {int? type, double? f, double? g, double? q}) {
    final a = '${o.base}/eq/$b';
    if (type != null && _p.integer('$a/type') != type) _p.setInteger('$a/type', type);
    if (f != null) _p.setNumber('$a/f', fToVal(f));
    if (q != null) _p.setNumber('$a/q', qToVal(q));
    if (g != null) _p.setNumber('$a/g', gToVal(math.max(-15.0, math.min(15.0, (g * 4).round() / 4))));
  }

  void _restorePeq(AlOut o, int b) {
    final d0 = o.peqFixed.remove(b) ?? o.peqBase![b]!;
    o.peqBase![b] = d0;
    _setPeq(o, b, type: d0.type, f: d0.f, q: d0.q, g: d0.g);
    o.peqNotch.remove(b);
    if (o.isMain) o.held.remove(b);
  }

  /// Un creux déjà posé tout près de cette fréquence, sinon une bande libre.
  int? _peqBandFor(AlOut o, double freq) {
    int? best;
    o.peqNotch.forEach((b, f) {
      if (octaves(f, freq) <= 1 / 6 && (best == null || octaves(f, freq) < octaves(o.peqNotch[best]!, freq))) {
        best = b;
      }
    });
    if (best != null) return best;
    for (var b = 1; b <= kPeqBands; b++) {
      if (o.peqBase![b]!.free && !o.peqNotch.containsKey(b)) return b;
    }
    return null;
  }

  // ---------------------------------------------------------------- lecture de départ

  void _readGeqBase(AlOut o) {
    final vals = <double>[];
    for (var k = 0; k < kGeqN; k++) {
      final v = _p.number(_geqAddr(o.n, k));
      if (v == null || v.isNaN) return;
      vals.add(geqToDb(v));
    }
    o.geqBase = vals;
    // État sauvé (creux fixes du dernier sonnage, ou creux restés après une coupure) : encore sur la console ?
    final s = (_saved['geq'] as Map?)?['${o.n}'] as Map?;
    if (s == null) return;
    try {
      final base = {
        for (final e in (s['base'] as Map).entries) int.parse(e.key as String): (e.value as num).toDouble(),
      };
      final notch = {
        for (final e in (s['notch'] as Map).entries) int.parse(e.key as String): (e.value as num).toDouble(),
      };
      final fixed = {for (final x in (s['fixed'] as List)) (x as num).toInt()};
      final trial = AlOut(o.n)..geqBase = [...vals];
      base.forEach((j, v) => trial.geqBase![j] = v);
      trial.notch.addAll(notch);
      if (base.keys.every((j) => (trial.target(j) - vals[j]).abs() < 0.6)) {
        o.geqBase = trial.geqBase;
        notch.forEach((k, d) {
          if (fixed.contains(k)) {
            o.notch[k] = d;
            o.fixed.add(k);
          }
        });
        _applyGeq(o, base.keys); // les creux temporaires restés collés s'en vont
        if (o.fixed.isNotEmpty) _note('${outName(o.n)} : ${o.fixed.length} creux fixe(s) du sonnage retrouvé(s)');
      }
    } catch (_) {}
    (_saved['geq'] as Map?)?.remove('${o.n}');
    _saveSoon();
  }

  void _readPeqBase(AlOut o) {
    final bands = <int, PeqBand>{};
    for (var b = 1; b <= kPeqBands; b++) {
      final d = _peqBand(o, b);
      if (d == null) return;
      bands[b] = d;
    }
    if (_p.raw('${o.base}/eq/on') == null) return;
    o.peqBase = bands;
    final s = (_saved['peq'] as Map?)?['${o.n}'] as Map?;
    if (s != null) {
      try {
        s.forEach((key, value) {
          final b = int.parse(key as String);
          final v = value as Map;
          final d0 = bands[b];
          final f = (v['f'] as num).toDouble();
          final g = (v['g'] as num).toDouble();
          final before = PeqBand.fromJson(Map<String, dynamic>.from(v['before'] as Map));
          if (d0 == null || d0.type != kPeq || (d0.g - g).abs() >= 0.6 || octaves(d0.f, f) >= 0.05) return;
          if (v['fixed'] == true) {
            o.peqNotch[b] = d0.f;
            o.peqFixed[b] = before;
          } else {
            o.peqBase![b] = before; // creux temporaire resté collé : on remet la bande
            _setPeq(o, b, type: before.type, f: before.f, q: before.q, g: before.g);
          }
        });
      } catch (_) {}
      if (o.peqFixed.isNotEmpty) _note('${outName(o.n)} : ${o.peqFixed.length} creux fixe(s) retrouvé(s) dans l’EQ');
      (_saved['peq'] as Map?)?.remove('${o.n}');
      _saveSoon();
    }
  }

  // ---------------------------------------------------------------- creux

  void _note(String s) {
    lastAction = s;
  }

  void _pushUndo(VoidCallback f) {
    _undo.add(f);
    if (_undo.length > 50) _undo.removeAt(0);
  }

  bool get canUndo => _undo.isNotEmpty;

  void undo() {
    if (_undo.isEmpty) return;
    _undo.removeLast()();
    _note('Annulé');
    _saveSoon();
    notifyListeners();
  }

  void _applyGeq(AlOut o, Iterable<int> keys) {
    final touched = {
      for (final k in keys)
        for (final j in [k - 1, k, k + 1])
          if (j >= 0 && j < kGeqN) j,
    };
    for (final j in touched) {
      final v = (o.target(j) * 2).round() / 2;
      final now = _p.number(_geqAddr(o.n, j));
      if (now == null || geqToDb(now) != v) {
        _p.setNumber(_geqAddr(o.n, j), dbToGeq(v.clamp(-kGeqDb, kGeqDb)));
      }
    }
  }

  void _removeGeq(AlOut o, int k) {
    o.notch.remove(k);
    o.held.remove(k);
    o.fixed.remove(k);
    _applyGeq(o, [k]);
  }

  /// Creux dans le 31 bandes d'un Aux : -6 dB, puis -2 dB si ça accroche encore, jusqu'au maximum.
  bool _cutGeq(AlOut o, int k, String why) {
    if (o.geqBase == null) return false;
    final floor = -maxCut;
    final now = o.clock;
    final fresh = !o.notch.containsKey(k);
    final cur = o.notch[k] ?? 0.0;
    if (cur <= floor + 0.01) return false;
    var depth = math.max(floor, fresh ? -kFirstCutDb : cur - kStepCutDb);
    if (fresh) {
      _Release? rel;
      for (final r in o.released) {
        if (now - r.at < kAntiPumpS && r.key == k) {
          rel = r;
          break;
        }
      }
      if (rel != null) {
        o.released.remove(rel);
        depth = math.max(floor, math.min(depth, rel.depth));
        o.mult[k] = math.min(kPumpMax, rel.mult * kPumpFactor);
        why += ' (raccroche : retour ${(returnS * o.mult[k]!).toStringAsFixed(1)} s)';
      } else {
        o.mult[k] = 1;
      }
    }
    final prev = o.notch[k];
    final wasFixed = o.fixed.contains(k);
    _pushUndo(() {
      if (prev == null) {
        _removeGeq(o, k);
      } else {
        o.notch[k] = prev;
        wasFixed ? o.fixed.add(k) : o.fixed.remove(k);
        _applyGeq(o, [k]);
      }
    });
    o.notch[k] = depth;
    o.last[k] = now;
    if (ringOut || o.fixed.contains(k)) {
      o.fixed.add(k);
      o.held.remove(k);
      why = 'FIXE $why';
    } else {
      o.held[k] = now;
    }
    _applyGeq(o, [k]);
    _note('${outName(o.n)}  $why  ${fmtHz(kGeqFreqs[k])} : ${depth.toStringAsFixed(0)} dB '
        '(voisines ${(depth * kBell).toStringAsFixed(0)})');
    _saveSoon();
    return true;
  }

  /// Creux étroit dans l'EQ paramétrique : Main (avec retour), ou sonnage (fixe).
  bool _cutPeq(AlOut o, double freq, String why, {required bool fixedCut}) {
    final base = o.peqBase;
    if (base == null) return false;
    if (!eqIsPeq(o)) {
      _note('${outName(o.n)} : EQ pas en mode PEQ : rien fait');
      return false;
    }
    final b = _peqBandFor(o, freq);
    if (b == null) {
      _note('${outName(o.n)}, larsen ${fmtHz(freq)} : plus de bande libre dans l’EQ');
      return false;
    }
    final now = o.clock;
    if (now - (o.peqLast[b] ?? -99) < kWaitS) return false;
    final floor = -maxCut;
    final fresh = !o.peqNotch.containsKey(b);
    final cur = fresh ? 0.0 : (_peqBand(o, b)?.g ?? 0.0);
    if (cur <= floor + 0.01) return false;
    var depth = math.max(floor, fresh ? -kFirstCutDb : cur - kStepCutDb);
    if (fresh && o.isMain && !fixedCut) {
      _Release? rel;
      for (final r in o.released) {
        if (now - r.at < kAntiPumpS && octaves(r.freq, freq) <= 1 / 6) {
          rel = r;
          break;
        }
      }
      if (rel != null) {
        o.released.remove(rel);
        depth = math.max(floor, math.min(depth, rel.depth));
        o.mult[b] = math.min(kPumpMax, rel.mult * kPumpFactor);
        why += ' (raccroche : retour ${(returnS * o.mult[b]!).toStringAsFixed(1)} s)';
      } else {
        o.mult[b] = 1;
      }
    }
    final prevBand = _peqBand(o, b) ?? base[b]!;
    final prevFreq = o.peqNotch[b];
    final prevFixed = o.peqFixed[b];
    _pushUndo(() {
      _setPeq(o, b, type: prevBand.type, f: prevBand.f, q: prevBand.q, g: prevBand.g);
      if (prevFreq == null) {
        o.peqNotch.remove(b);
        o.peqFixed.remove(b);
        if (o.isMain) o.held.remove(b);
      } else {
        o.peqNotch[b] = prevFreq;
        if (prevFixed == null) o.peqFixed.remove(b);
      }
    });
    if (fresh) {
      o.peqNotch[b] = freq;
      _setPeq(o, b, type: kPeq, f: freq, q: kQNotch, g: depth);
    } else {
      _setPeq(o, b, g: depth);
    }
    o.peqLast[b] = now;
    if (fixedCut || o.peqFixed.containsKey(b)) {
      o.peqFixed.putIfAbsent(b, () => base[b]!);
      if (o.isMain) o.held.remove(b);
      why = 'FIXE $why';
    } else {
      o.held[b] = now;
    }
    _note('${outName(o.n)}  $why  ${fmtHz(freq)} -> EQ bande $b : ${cur.toStringAsFixed(0)} -> '
        '${depth.toStringAsFixed(0)} dB');
    _saveSoon();
    return true;
  }

  // ---------------------------------------------------------------- boucle

  void _safeTick() {
    try {
      _tick();
    } catch (e) {
      lastAction = 'Erreur : $e';
    }
  }

  void _tick() {
    if (!running) return;
    if (app.console == null) {
      stop();
      return;
    }
    final now = _now();
    final dt = math.min(0.2, now - _lastTick);
    _lastTick = now;

    for (final o in outs.values) {
      o.det.sensitivity = sensitivity;
      o.det.minLevel = minLevel;
      if (!o.isMain && o.geqBase == null) _readGeqBase(o);
      if (o.peqBase == null) _readPeqBase(o);
    }
    if (now - _enforced >= 1.0) {
      _enforced = now;
      _enforceInserts();
    }

    rtaOk = false;
    confirmed = const [];
    var a = active == null ? null : outs[active];
    if (a == null || !a.watched || !_ready(a)) {
      final n = _nextOut(now);
      if (n != null) _listenTo(n, now);
      a = n == null ? null : outs[n];
    }
    // Quelqu'un a changé la source (tablette, autre app) : on la reprend. Et on la redit de temps en temps.
    if (a != null && (_p.integer(kRtaSource) != rtaSourceFor(a.n) || now - _sourceSent > 4)) {
      if (_p.integer(kRtaSource) != rtaSourceFor(a.n)) _since = now;
      _p.setInteger(kRtaSource, rtaSourceFor(a.n));
      _sourceSent = now;
    }
    final data = rta;
    if (a != null && data != null) {
      rtaOk = now - _since >= kSettleS && _rtaAt - _since >= kSettleS && now - _rtaAt < 1.0;
      if (rtaOk) {
        _listen += dt;
        a.clock += dt;
        confirmed = a.det.analyse(data, a.clock);
        _process(a, data, confirmed);
        final silent = data.reduce(math.max) < minLevel;
        if (!silent) a.signalAt = now;
        final need = silent && a.held.isEmpty ? kListenSilentS : (a.busy ? kListenMaxS : kListenS);
        if (_listen >= need) {
          final n = _nextOut(now);
          if (n != null && n != a.n) _listenTo(n, now);
        }
      }
    }
    if (now - _notified >= 0.1) {
      _notified = now;
      notifyListeners();
    }
  }

  void _process(AlOut o, List<double> data, List<Peak> conf) {
    final now = o.clock;
    // ce qui accroche encore empêche le retour
    for (final p in hooked(o.det, data, now)) {
      if (o.isMain) {
        o.peqNotch.forEach((b, f) {
          if (o.held.containsKey(b) && octaves(f, p.freq) <= 1 / 6) o.held[b] = now;
        });
      } else {
        final k = bandOf(p.freq);
        if (o.held.containsKey(k)) o.held[k] = now;
      }
    }
    // retours
    for (final e in [...o.held.entries]) {
      if (now - e.value < returnS * (o.mult[e.key] ?? 1)) continue;
      o.released.removeWhere((r) => now - r.at >= kAntiPumpS);
      if (o.isMain) {
        final f = o.peqNotch[e.key] ?? 0;
        o.released.add(_Release(now, e.key, _peqBand(o, e.key)?.g ?? -kFirstCutDb, o.mult[e.key] ?? 1, f));
        _restorePeq(o, e.key);
        _note('Main  retour ${fmtHz(f)} : n’accroche plus, bande remise comme avant');
      } else {
        o.released.add(_Release(now, e.key, o.notch[e.key] ?? -kFirstCutDb, o.mult[e.key] ?? 1, kGeqFreqs[e.key]));
        _removeGeq(o, e.key);
        _note('${outName(o.n)}  retour ${fmtHz(kGeqFreqs[e.key])} : n’accroche plus, ta courbe est remise');
      }
      _saveSoon();
    }
    if (conf.isEmpty) return;
    var p = conf.first;
    for (final x in conf) {
      if (x.rise > p.rise) p = x;
    }
    final why = 'larsen${o.det.earlyBins.contains(p.bin) ? ' qui monte' : ''} (+${p.rise.toStringAsFixed(0)} dB)';
    var done = false;
    if (o.isMain) {
      done = _cutPeq(o, p.freq, '${ringOut ? 'SONNAGE' : 'AUTO'} $why', fixedCut: ringOut);
    } else if (ringOut && o.peqBase != null && eqOn(o) && eqIsPeq(o)) {
      done = _cutPeq(o, p.freq, 'SONNAGE $why', fixedCut: true);
      if (!done && _peqBandFor(o, p.freq) == null) {
        // plus de bande libre dans l'EQ de la tranche : creux fixe dans le 31 bandes
        final k = bandOf(p.freq);
        if (now - (o.last[k] ?? -99) >= kWaitS) done = _cutGeq(o, k, 'SONNAGE $why');
      }
    } else {
      final k = bandOf(p.freq);
      if (now - (o.last[k] ?? -99) >= kWaitS) done = _cutGeq(o, k, '${ringOut ? 'SONNAGE' : 'AUTO'} $why');
    }
    if (done) o.det.clear();
  }

  // ---------------------------------------------------------------- commandes de l'écran

  void setWatched(int n, bool on) {
    final o = outs[n]!;
    if (o.watched == on) return;
    o.watched = on;
    if (!on && running) {
      // plus écoutée : ses creux temporaires ne reviendraient jamais
      if (o.geqBase != null) {
        for (final k in [...o.notch.keys]) {
          if (!o.fixed.contains(k)) _removeGeq(o, k);
        }
      }
      if (o.isMain && o.peqBase != null) {
        for (final b in [...o.peqNotch.keys]) {
          if (!o.peqFixed.containsKey(b)) _restorePeq(o, b);
        }
      }
      if (active == n) active = null;
    }
    _saveSoon();
    notifyListeners();
  }

  void toggleRingOut() {
    ringOut = !ringOut;
    _note(ringOut
        ? 'SONNAGE commencé : monte doucement le gain ; chaque larsen reçoit un creux FIXE'
        : 'Sonnage terminé : ${outs.values.fold<int>(0, (s, o) => s + o.fixedCuts)} creux fixe(s) gardé(s)');
    notifyListeners();
  }

  /// Enlève les creux temporaires de la sortie affichée (les fixes restent).
  int removeTemporary(int n) {
    final o = outs[n]!;
    var count = 0;
    if (o.geqBase != null) {
      for (final k in [...o.notch.keys]) {
        if (!o.fixed.contains(k)) {
          _removeGeq(o, k);
          count++;
        }
      }
    }
    if (o.isMain && o.peqBase != null) {
      for (final b in [...o.peqNotch.keys]) {
        if (!o.peqFixed.containsKey(b)) {
          _restorePeq(o, b);
          count++;
        }
      }
    }
    _undo.clear();
    _note('${outName(n)} : $count creux enlevé(s)');
    _saveSoon();
    notifyListeners();
    return count;
  }

  /// Enlève TOUS les creux posés par l'anti-larsen sur la sortie (fixes et temporaires).
  int clearAll(int n) {
    final o = outs[n]!;
    var count = 0;
    if (o.peqBase != null) {
      for (final b in [...o.peqNotch.keys]) {
        if (!o.isMain && !o.peqFixed.containsKey(b)) continue;
        _restorePeq(o, b);
        count++;
      }
    }
    if (o.geqBase != null) {
      for (final k in [...o.notch.keys]) {
        _removeGeq(o, k);
        count++;
      }
    }
    _undo.clear();
    _note('${outName(n)} : $count creux enlevé(s), tout est revenu comme avant');
    _saveSoon();
    notifyListeners();
    return count;
  }

  /// Ce que l'écran affiche pour une sortie.
  String stateOf(int n) {
    final o = outs[n]!;
    if (!running) return 'arrêté';
    if (!o.watched) return 'ignoré';
    if (!_ready(o)) return 'lecture…';
    if (active == n) return 'ÉCOUTE';
    if (o.asleep(_now())) return 'veille';
    return 'surveillé';
  }

  /// Avertissements pour la sortie (EQ éteint, pas en PEQ, insertion coupée).
  String? warningOf(int n) {
    final o = outs[n]!;
    if (!running || !o.watched) return null;
    if (o.isMain) {
      if (_p.raw('/lr/eq/on') != null && !eqOn(o)) return 'EQ du Main ÉTEINT : les creux n’agissent pas';
      if (!eqIsPeq(o)) return 'EQ du Main pas en mode PEQ : rien ne peut être fait';
      if (o.peqBase != null && o.peqBase!.values.every((b) => !b.free) && o.peqNotch.isEmpty) {
        return 'Main : aucune bande libre dans l’EQ (toutes réglées)';
      }
      return null;
    }
    if (_p.integer('/bus/$n/insert/on') == 0) return 'Insertion éteinte : le 31 bandes n’agit pas';
    return null;
  }

  double geqDb(int out, int k) {
    final v = _p.number(_geqAddr(out, k));
    return v == null ? 0 : geqToDb(v);
  }

  PeqBand? peqBand(int out, int b) => _peqBand(outs[out]!, b);

  @override
  void dispose() {
    _timer?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }
}
