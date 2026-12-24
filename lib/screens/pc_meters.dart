import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/meters.dart';
import '../skin/skin.dart';
import '../x18/strip_ids.dart';

/// Solapa MEDIDORES de la PC: el nivel de toda la consola de un vistazo.
class PcMeters extends StatelessWidget {
  const PcMeters({super.key, required this.state, required this.onPick});
  final AppState state;
  final ValueChanged<String> onPick;

  static List<(String, List<String>)> get _parts => [
    (t('ENTRADAS', 'INPUTS'), [...present(kMicChannels), 'aux']),
    (t('VUELTAS DE EFECTOS', 'FX RETURNS'), [for (var n = 1; n <= 4; n++) 'rtn$n']),
    (t('MONITORES', 'BUSES'), present(kBuses)),
    (t('ENVÍOS A EFECTOS', 'FX SENDS'), kFxSends),
    (t('SALIDA', 'OUTPUT'), ['lr']),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (title, ids) in _parts)
          Expanded(
            flex: ids.length < 2 ? 3 : ids.length,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                children: [
                  SizedBox(
                    height: 18,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(title, style: Skin.label.copyWith(fontSize: 12, color: Skin.panelDim)),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final id in ids) Expanded(child: _one(id))],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _one(String id) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => onPick(id),
    child: Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: RepaintBoundary(
              child: CustomPaint(size: Size.infinite, painter: _BarPainter(state.meters, id)),
            ),
          ),
        ),
        SizedBox(
          height: 20,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              state.stripName(id),
              style: Skin.label.copyWith(fontSize: 13, color: Skin.onPanel(Skin.x18Color(state.stripColor(id)))),
            ),
          ),
        ),
      ],
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.meters, this.id) : super(repaint: meters);
  final Meters meters;
  final String id;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width.clamp(0.0, 26.0);
    final left = (size.width - w) / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(left, 0, w, size.height), const Radius.circular(3)),
      Paint()..color = Skin.black,
    );
    void part(double fromDb, double toDb, double db, Color color) {
      final top = Meters.position(db.clamp(fromDb, toDb));
      final low = Meters.position(fromDb);
      if (db <= fromDb) return;
      canvas.drawRect(
        Rect.fromLTRB(left + 2, size.height * (1 - top), left + w - 2, size.height * (1 - low)),
        Paint()..color = color,
      );
    }

    final db = meters.level([id]);
    part(Meters.floorDb, -18, db, Skin.green);
    part(-18, -6, db, Skin.amber);
    part(-6, 0, db, Skin.red);
    final line = Paint()..color = const Color(0x55FFFFFF);
    for (final mark in const [-6.0, -18.0, -40.0]) {
      final y = size.height * (1 - Meters.position(mark));
      canvas.drawLine(Offset(left, y), Offset(left + w, y), line);
    }
    final peak = meters.peak([id]);
    if (peak > Meters.floorDb) {
      final y = size.height * (1 - Meters.position(peak));
      canvas.drawRect(
        Rect.fromLTWH(left + 2, y, w - 4, 2),
        Paint()..color = peak > -6 ? Skin.red : Skin.ink,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.id != id || old.meters != meters;
}
