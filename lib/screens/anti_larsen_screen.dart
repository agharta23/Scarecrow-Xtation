import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import '../logic/anti_larsen.dart';
import '../logic/app_state.dart';
import '../logic/lang.dart';
import '../logic/larsen_detector.dart';
import '../skin/skin.dart';

/// Français si le téléphone est en français, sinon la langue de l'app (español / English).
String tr(String fr, String es, String en) =>
    PlatformDispatcher.instance.locale.languageCode == 'fr' ? fr : t(es, en);

/// Écran de l'anti-larsen : marche / arrêt, sorties surveillées, RTA, creux posés, sonnage.
class AntiLarsenScreen extends StatefulWidget {
  const AntiLarsenScreen({super.key, required this.state});
  final AppState state;

  @override
  State<AntiLarsenScreen> createState() => _AntiLarsenScreenState();
}

class _AntiLarsenScreenState extends State<AntiLarsenScreen> {
  AntiLarsen get al => widget.state.antiLarsen;
  bool _settings = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Skin.black,
    body: SafeArea(
      child: ListenableBuilder(
        listenable: al,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(8),
          children: [
            _header(context),
            const SizedBox(height: 8),
            if (al.installing) _line(tr('Installation des égaliseurs 31 bandes…', 'Instalando los EQ gráficos…', 'Installing graphic EQs…'), Skin.amber),
            for (final n in al.installNotes) _line(n, n.startsWith('ATTENTION') ? Skin.red : Skin.dim),
            _outputs(),
            const SizedBox(height: 6),
            _watchRow(),
            if (al.warningOf(al.view) != null) _line(al.warningOf(al.view)!, Skin.amber),
            const SizedBox(height: 6),
            SizedBox(height: 150, child: CustomPaint(painter: _RtaPainter(al))),
            const SizedBox(height: 6),
            SizedBox(height: al.view == 0 ? 96 : 150, child: CustomPaint(painter: _EqPainter(al, al.view))),
            const SizedBox(height: 8),
            _line(_info(), _infoColor()),
            const SizedBox(height: 8),
            _buttons(context),
            const SizedBox(height: 10),
            _settingsBox(),
            const SizedBox(height: 10),
            Text(
              tr(
                'Une seule appli anti-larsen à la fois : deux se disputeraient la source du RTA. '
                    'Pendant qu’il tourne, le RTA des écrans d’EQ reste vide. '
                    'Aux 1 à 4 : FX 3 et FX 4 deviennent des 31 bandes en insertion (FX 1 et FX 2 ne sont jamais touchés). '
                    'Main : creux étroits dans les bandes libres de l’EQ du LR.',
                'Una sola app antilarsen a la vez: dos se pelearían la fuente del RTA. Mientras corre, el RTA de las '
                    'pantallas de EQ queda vacío. Aux 1 a 4: FX 3 y FX 4 pasan a ser EQ de 31 bandas en inserción '
                    '(FX 1 y FX 2 no se tocan). Main: cortes angostos en las bandas libres del EQ del LR.',
                'Only one anti-feedback app at a time: two would fight over the RTA source. While it runs, the RTA in '
                    'the EQ screens stays empty. Aux 1-4: FX 3 and FX 4 become inserted 31-band GEQs (FX 1 and FX 2 are '
                    'never touched). Main: narrow notches in the free bands of the LR EQ.',
              ),
              style: const TextStyle(color: Skin.dim, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _header(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 90,
        height: 46,
        child: ConsoleKey(
          lit: false,
          onTap: () => Navigator.of(context).pop(),
          child: Text(t('VOLVER', 'BACK'), style: const TextStyle(fontSize: 15)),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          'ANTI-LARSEN',
          style: Skin.label.copyWith(color: Skin.ink, fontSize: 20),
        ),
      ),
      SizedBox(
        width: 120,
        height: 46,
        child: ConsoleKey(
          lit: al.running,
          color: Skin.green,
          onTap: widget.state.console == null ? null : () => al.toggle(),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Led(color: Skin.green, on: al.running),
              const SizedBox(width: 8),
              Text(al.running ? 'ON' : 'OFF', style: const TextStyle(fontSize: 18)),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _line(String text, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Text(text, style: TextStyle(color: color, fontSize: 14)),
  );

  Widget _outputs() => Row(
    children: [
      for (final n in kOutputs)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: SizedBox(
              height: 62,
              child: ConsoleKey(
                lit: al.view == n,
                color: al.outs[n]!.cuts > 0 ? Skin.red : (al.active == n && al.running ? Skin.accent : null),
                onTap: () => setState(() => al.view = n),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(outName(n), style: const TextStyle(fontSize: 15)),
                      Text(_stateText(n), style: const TextStyle(fontSize: 11)),
                      if (al.outs[n]!.cuts > 0)
                        Text(
                          '${al.outs[n]!.cuts} ${tr('creux', 'cortes', 'cuts')}',
                          style: const TextStyle(fontSize: 11, color: Skin.red),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  String _stateText(int n) => switch (al.stateOf(n)) {
    'arrêté' => tr('arrêté', 'parado', 'off'),
    'ignoré' => tr('ignoré', 'ignorado', 'ignored'),
    'lecture…' => tr('lecture…', 'leyendo…', 'reading…'),
    'ÉCOUTE' => tr('ÉCOUTE', 'ESCUCHA', 'LISTEN'),
    'veille' => tr('veille', 'en espera', 'asleep'),
    _ => tr('surveillé', 'vigilado', 'watched'),
  };

  Widget _watchRow() => Row(
    children: [
      Expanded(
        child: Text(
          tr('Surveiller ${outName(al.view)}', 'Vigilar ${outName(al.view)}', 'Watch ${outName(al.view)}'),
          style: const TextStyle(color: Skin.ink, fontSize: 15),
        ),
      ),
      Switch(
        value: al.outs[al.view]!.watched,
        onChanged: (v) => al.setWatched(al.view, v),
      ),
    ],
  );

  String _info() {
    if (!al.running) return tr('Anti-larsen arrêté', 'Antilarsen parado', 'Anti-feedback off');
    if (al.ringOut) {
      return tr(
        'SONNAGE : monte doucement le gain des retours ; chaque larsen reçoit un creux FIXE',
        'SONORIZACIÓN: subí despacio la ganancia; cada acople recibe un corte FIJO',
        'RING-OUT: slowly raise the gain; each feedback gets a FIXED notch',
      );
    }
    if (al.lastAction.isNotEmpty) return al.lastAction;
    if (al.rta == null) return tr('Pas de RTA reçu : console trouvée ?', 'No llega el RTA', 'No RTA received');
    return tr('Pas de larsen détecté', 'Sin acoples', 'No feedback detected');
  }

  Color _infoColor() {
    if (!al.running) return Skin.dim;
    if (al.ringOut) return Skin.amber;
    if (al.lastAction.contains('larsen')) return Skin.red;
    return Skin.green;
  }

  Widget _key(String text, VoidCallback? onTap, {bool lit = false, Color? color}) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        height: 52,
        child: ConsoleKey(
          lit: lit,
          color: color,
          dim: onTap == null,
          onTap: onTap,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 14)),
          ),
        ),
      ),
    ),
  );

  Widget _buttons(BuildContext context) {
    final on = al.running && !al.installing;
    return Row(
      children: [
        _key(tr('SONNAGE', 'SONORIZAR', 'RING-OUT'), on ? al.toggleRingOut : null, lit: al.ringOut, color: Skin.amber),
        _key(tr('ANNULER', 'DESHACER', 'UNDO'), on && al.canUndo ? al.undo : null),
        _key(tr('ENLEVER\nLES CREUX', 'SACAR\nCORTES', 'CLEAR\nCUTS'), on ? () => al.removeTemporary(al.view) : null),
        _key(tr('TOUT\nEFFACER', 'BORRAR\nTODO', 'RESET\nALL'), on ? () => _confirmClear(context) : null),
      ],
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final n = al.view;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(outName(n)),
        content: Text(tr(
          'Enlever tous les creux de l’anti-larsen (fixes et temporaires) ? Tout revient comme avant. '
              'Les réglages faits à la main ne sont pas touchés.',
          '¿Sacar todos los cortes del antilarsen (fijos y temporales)? Todo vuelve a como estaba.',
          'Remove all anti-feedback cuts (fixed and temporary)? Everything goes back as it was.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(tr('Non', 'No', 'No'))),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: Text(tr('Oui', 'Sí', 'Yes'))),
        ],
      ),
    );
    if (ok == true) al.clearAll(n);
  }

  Widget _slider(String label, double value, double min, double max, double step, ValueChanged<double> set,
      String Function(double) show) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$label : ${show(value)}', style: const TextStyle(color: Skin.ink, fontSize: 14)),
      Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: ((max - min) / step).round(),
        onChanged: (v) {
          set(v);
          al.settingsChanged();
        },
      ),
    ],
  );

  Widget _settingsBox() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextButton(
        onPressed: () => setState(() => _settings = !_settings),
        child: Text(
          _settings ? tr('Masquer les réglages', 'Ocultar ajustes', 'Hide settings') : tr('Réglages', 'Ajustes', 'Settings'),
        ),
      ),
      if (_settings) ...[
        _slider(tr('Sensibilité (dB au-dessus des voisines)', 'Sensibilidad (dB sobre las vecinas)', 'Sensitivity (dB above neighbours)'),
            al.sensitivity, 6, 24, 1, (v) => al.sensitivity = v, (v) => '${v.round()} dB'),
        _slider(tr('Creux maximum', 'Corte máximo', 'Max cut'), al.maxCut, 3, 15, 1, (v) => al.maxCut = v,
            (v) => '-${v.round()} dB'),
        _slider(tr('Retour quand ça n’accroche plus', 'Vuelta cuando ya no acopla', 'Release when feedback stops'),
            al.returnS, 0.5, 15, 0.5, (v) => al.returnS = v, (v) => '${v.toStringAsFixed(1)} s'),
        _slider(tr('Niveau minimum du RTA', 'Nivel mínimo del RTA', 'RTA minimum level'), al.minLevel, -128, -30, 1,
            (v) => al.minLevel = v, (v) => '${v.round()} dB'),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Détection précoce (fréquence qui monte)', 'Detección temprana (frecuencia que sube)', 'Early detection (rising frequency)'),
                style: const TextStyle(color: Skin.ink, fontSize: 14),
              ),
            ),
            Switch(
              value: al.early,
              onChanged: (v) {
                al.early = v;
                al.settingsChanged();
              },
            ),
          ],
        ),
      ],
    ],
  );
}

double _x(double f, Size s) => 30 + (s.width - 36) * math.log(f / 20) / math.log(1000);

/// RTA de la sortie écoutée : en rouge les larsens confirmés, en orange ceux qui montent.
class _RtaPainter extends CustomPainter {
  _RtaPainter(this.al) : _rev = Object();
  final AntiLarsen al;
  final Object _rev;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF101216));
    const top = -20.0, bottom = -128.0;
    double y(double db) => 6 + (size.height - 22) * (top - db.clamp(bottom, top)) / (top - bottom);
    final grid = Paint()..color = const Color(0xFF22262E);
    for (var db = -20; db >= -120; db -= 20) {
      canvas.drawLine(Offset(30, y(db.toDouble())), Offset(size.width - 4, y(db.toDouble())), grid);
      _text(canvas, '$db', Offset(2, y(db.toDouble()) - 6), Skin.dim, 9);
    }
    for (final f in const [50, 100, 200, 500, 1000, 2000, 5000, 10000]) {
      _text(canvas, f >= 1000 ? '${f ~/ 1000}k' : '$f', Offset(_x(f.toDouble(), size) - 8, size.height - 13), Skin.dim, 9);
    }
    final lvl = y(al.minLevel);
    canvas.drawLine(Offset(30, lvl), Offset(size.width - 4, lvl), Paint()..color = const Color(0xFF33507A));
    final r = al.rta;
    final a = al.active;
    if (r != null && al.rtaOk && a != null) {
      final hot = {for (final p in al.confirmed) p.bin};
      final early = al.outs[a]!.det.earlyBins;
      final w = math.max(1.5, (size.width - 36) / kRtaBins - 1);
      for (var i = 0; i < kRtaBins; i++) {
        final x = _x(kRtaFreq[i], size);
        final color = early.contains(i) ? Skin.amber : (hot.contains(i) ? Skin.red : const Color(0xFF5AB0FF));
        canvas.drawRect(Rect.fromLTRB(x - w / 2, y(r[i]), x + w / 2, y(bottom)), Paint()..color = color);
      }
    }
    final title = !al.running
        ? 'RTA'
        : (a != null && al.rtaOk ? 'RTA ${outName(a)}' : tr('RTA : changement…', 'RTA: cambiando…', 'RTA: switching…'));
    _text(canvas, title, Offset(size.width - 120, 4), Skin.ink, 12);
  }

  @override
  bool shouldRepaint(_RtaPainter old) => old._rev != _rev;
}

/// Les égaliseurs : 31 bandes (Aux) ou les 6 bandes de l'EQ du Main.
class _EqPainter extends CustomPainter {
  _EqPainter(this.al, this.out) : _rev = Object();
  final AntiLarsen al;
  final int out;
  final Object _rev;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF101216));
    final o = al.outs[out]!;
    if (!al.running) {
      _text(canvas, tr('Allume l’anti-larsen (ON)', 'Encendé el antilarsen (ON)', 'Turn anti-feedback ON'),
          Offset(10, size.height / 2 - 8), Skin.dim, 13);
      return;
    }
    if (o.isMain) return _peq(canvas, size, o);
    if (o.geqBase == null) {
      _text(canvas, tr('Lecture du 31 bandes…', 'Leyendo el EQ gráfico…', 'Reading graphic EQ…'),
          Offset(10, size.height / 2 - 8), Skin.dim, 13);
      return;
    }
    final mid = size.height / 2 - 6;
    final sc = (size.height / 2 - 18) / kGeqDb;
    canvas.drawLine(Offset(4, mid), Offset(size.width - 4, mid), Paint()..color = Skin.dim);
    final step = (size.width - 8) / kGeqN;
    final neighbours = {for (final k in o.notch.keys) ...[k - 1, k + 1]};
    for (var k = 0; k < kGeqN; k++) {
      final x0 = 4 + k * step + 1, x1 = x0 + step - 2;
      final db = al.geqDb(out, k);
      final color = o.fixed.contains(k)
          ? Skin.amber
          : o.notch.containsKey(k)
          ? Skin.red
          : neighbours.contains(k)
          ? Skin.neon
          : Skin.green;
      canvas.drawRect(Rect.fromLTRB(x0, mid, x1, db == 0 ? mid - 1 : mid - db * sc), Paint()..color = color);
      final yb = mid - o.geqBase![k] * sc;
      canvas.drawLine(Offset(x0, yb), Offset(x1, yb), Paint()..color = Skin.ink); // ta courbe
      if (db.abs() >= 0.5) _text(canvas, db.toStringAsFixed(0), Offset(x0, mid - db * sc + (db < 0 ? 2 : -12)), Skin.ink, 8);
      if (k % 3 == 0) {
        final f = kGeqFreqs[k];
        _text(canvas, f >= 1000 ? '${(f / 1000).toStringAsFixed(f < 10000 ? 1 : 0)}k' : '${f.round()}',
            Offset(x0, size.height - 12), Skin.dim, 8);
      }
    }
  }

  void _peq(Canvas canvas, Size size, AlOut o) {
    if (o.peqBase == null) {
      _text(canvas, tr('Lecture de l’EQ du Main…', 'Leyendo el EQ del Main…', 'Reading Main EQ…'),
          Offset(10, size.height / 2 - 8), Skin.dim, 13);
      return;
    }
    final w = (size.width - 8) / kPeqBands;
    for (var b = 1; b <= kPeqBands; b++) {
      final r = Rect.fromLTWH(4 + (b - 1) * w + 2, 4, w - 4, size.height - 8);
      final d = al.peqBand(0, b);
      final fixed = o.peqFixed.containsKey(b);
      final cut = o.peqNotch.containsKey(b);
      final free = o.peqBase![b]!.free;
      final color = fixed ? Skin.amber : (cut ? Skin.red : (free ? Skin.green : Skin.dim));
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(4)),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      final status = fixed
          ? tr('FIXE', 'FIJO', 'FIXED')
          : (cut ? 'ANTI' : (free ? tr('libre', 'libre', 'free') : tr('à toi', 'tuya', 'yours')));
      _text(canvas, '$b  $status', Offset(r.left + 4, r.top + 4), color, 11);
      if (d != null) {
        _text(canvas, fmtHz(d.f), Offset(r.left + 4, r.top + 26), Skin.ink, 10);
        _text(canvas, '${d.g >= 0 ? '+' : ''}${d.g.toStringAsFixed(1)} dB', Offset(r.left + 4, r.top + 44), Skin.ink, 10);
        _text(canvas, 'Q ${d.q.toStringAsFixed(1)}', Offset(r.left + 4, r.top + 62), Skin.dim, 10);
      }
    }
  }

  @override
  bool shouldRepaint(_EqPainter old) => old._rev != _rev || old.out != out;
}

void _text(Canvas canvas, String s, Offset at, Color color, double size) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size)),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, at);
}
