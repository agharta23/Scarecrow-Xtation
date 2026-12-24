import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../skin/skin.dart';

/// Posición como la lee un sonidista: 'I 23', 'CENTRO', 'D 23'.
String formatPan(double v) {
  final n = ((v - 0.5) * 200).round();
  return n == 0 ? t('CENTRO', 'CENTER') : (n < 0 ? 'I ${-n}' : 'D $n');
}

/// Paneo fino: un fader acostado, del ancho de la pantalla. Se abre dejando apretado
/// el paneo de la tira. No oscurece la consola, para seguir viendo los vúmetros.
Future<void> showPanEditor(BuildContext context, AppState state, String id) {
  final address = state.stripPanAddress(id);
  if (address == null || state.params.number(address) == null) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: double.infinity),
    // Arrastrar es para panear, no para cerrar.
    enableDrag: false,
    isScrollControlled: true,
    builder: (context) => _PanEditor(state: state, id: id, address: address),
  );
}

class _PanEditor extends StatefulWidget {
  const _PanEditor({required this.state, required this.id, required this.address});
  final AppState state;
  final String id;

  /// La del momento en que se abrió: si cambia la mezcla, no se pasa a otra.
  final String address;

  @override
  State<_PanEditor> createState() => _PanEditorState();
}

class _PanEditorState extends State<_PanEditor> {
  AppState get s => widget.state;
  double _drag = 0.5;

  void _set(double v) => s.params.setNumber(widget.address, v.clamp(0.0, 1.0).toDouble());

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final v = s.params.number(widget.address);
          final color = Skin.x18Color(s.stripColor(widget.id));
          Widget key(String label, double Function(double now)? to, {double width = 92}) => SizedBox(
                width: width,
                child: ConsoleKey(
                  lit: false,
                  onTap: v == null || to == null ? null : () => _set(to(v)),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                ),
              );
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: MetalPanel(
                radius: 8,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t('${s.stripName(widget.id)} · paneo'
                            '${s.mix == 0 ? '' : ' en ${s.mixName(s.mix)}'}', '${s.stripName(widget.id)} · pan'
                            '${s.mix == 0 ? '' : ' in ${s.mixName(s.mix)}'}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Skin.label.copyWith(fontSize: 18, color: Skin.onPanel(color)),
                          ),
                        ),
                        Text(v == null ? '…' : formatPan(v),
                            style: Skin.digits.copyWith(fontSize: 26, color: Skin.onPanel(Skin.amber))),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: 52,
                          height: 38,
                          child: ConsoleKey(
                            lit: false,
                            onTap: () => Navigator.of(context).pop(),
                            child: const Icon(Icons.close),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 86,
                      width: double.infinity,
                      child: LayoutBuilder(
                        builder: (context, box) => GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onDoubleTap: v == null ? null : () => _set(0.5),
                          onHorizontalDragStart: v == null ? null : (_) => _drag = v,
                          onHorizontalDragUpdate: v == null
                              ? null
                              : (d) {
                                  _drag = (_drag +
                                          d.primaryDelta! /
                                              (box.maxWidth - _CrossPainter.cap) *
                                              s.slow)
                                      .clamp(0.0, 1.0)
                                      .toDouble();
                                  _set(_drag);
                                },
                          child: CustomPaint(painter: _CrossPainter(v, color), size: Size.infinite),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 42,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          key(t('TODO IZQ', 'HARD L'), (_) => 0),
                          key(t('1 IZQ', '1 L'), (now) => now - 0.005),
                          key(t('CENTRO', 'CENTER'), (_) => 0.5, width: 100),
                          key(t('1 DER', '1 R'), (now) => now + 0.005),
                          key(t('TODO DER', 'HARD R'), (_) => 1),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

class _CrossPainter extends CustomPainter {
  const _CrossPainter(this.value, this.color);
  final double? value;
  final Color color;

  static const double cap = 54;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2 + 6;
    double x(double v) => cap / 2 + v * (size.width - cap);
    for (var i = 0; i <= 20; i++) {
      final big = i % 5 == 0;
      final at = Offset(x(i / 20), cy - 26);
      canvas.drawLine(
          at,
          at - Offset(0, big ? 10 : 5),
          Paint()
            ..color = i == 10 ? Skin.style.panelInk : Skin.panelDim
            ..strokeWidth = big ? 2 : 1);
    }
    final slot = RRect.fromRectAndRadius(
        Rect.fromLTRB(x(0) - 8, cy - 4, x(1) + 8, cy + 4), const Radius.circular(4));
    canvas.drawRRect(slot.shift(const Offset(0, 1)), Paint()..color = const Color(0x40FFFFFF));
    canvas.drawRRect(slot, Paint()..color = Skin.black);
    final v = value;
    if (v == null) return;
    canvas.drawLine(
        Offset(x(0.5), cy),
        Offset(x(v), cy),
        Paint()
          ..color = color
          ..strokeWidth = 3);
    final rect = Rect.fromCenter(center: Offset(x(v), cy), width: cap, height: 44);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(5));
    canvas.drawRRect(
        rr.shift(const Offset(0, 4)),
        Paint()
          ..color = const Color(0xB0000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    canvas.drawRRect(
        rr,
        Paint()
          ..shader = const LinearGradient(colors: [
            Color(0xFFE4E2EA), Color(0xFF85838E), Color(0xFF4A4851), Color(0xFF8D8B96), //
            Color(0xFFD0CED8),
          ], stops: [0, 0.35, 0.5, 0.65, 1]).createShader(rect));
    canvas.drawRRect(
        rr,
        Paint()
          ..color = color.withValues(alpha: 0.5)
          ..blendMode = BlendMode.hardLight);
    canvas.drawRect(Rect.fromCenter(center: rect.center, width: 4, height: 44),
        Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_CrossPainter old) => old.value != value || old.color != color;
}
