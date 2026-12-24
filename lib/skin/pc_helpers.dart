import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'skin.dart';

/// Barra acostada con tirador, para deslizar los faders con el mouse (el autor: "el monitor no es táctil").
/// La rueda sobre la barra también desliza.
class SideGrip extends StatelessWidget {
  const SideGrip({super.key, required this.controller, required this.view, required this.total});
  final ScrollController controller;

  /// Ancho que se ve y ancho de todas las tiras.
  final double view, total;

  static const double height = 22;

  void _jump(double to) {
    if (controller.positions.isEmpty) return;
    // Al cambiar de capa conviven un instante la lista vieja y la nueva: vale la última.
    final p = controller.positions.last;
    p.jumpTo(to.clamp(0.0, p.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final track = box.maxWidth;
      final thumb = (track * view / total).clamp(60.0, track);
      void drag(Offset at) => _jump((at.dx - thumb / 2) / (track - thumb) * (total - view));
      return Listener(
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent || controller.positions.isEmpty) return;
          GestureBinding.instance.pointerSignalResolver.register(
            e,
            (_) => _jump(controller.positions.last.pixels + e.scrollDelta.dy + e.scrollDelta.dx),
          );
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => drag(d.localPosition),
            onHorizontalDragStart: (d) => drag(d.localPosition),
            onHorizontalDragUpdate: (d) => drag(d.localPosition),
            child: CustomPaint(
              size: Size(track, height),
              painter: _SideGripPainter(controller, thumb, total - view),
            ),
          ),
        ),
      );
    },
  );
}

class _SideGripPainter extends CustomPainter {
  _SideGripPainter(this.controller, this.thumb, this.max) : super(repaint: controller);
  final ScrollController controller;
  final double thumb, max;

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(7);
    final at = controller.positions.isEmpty || max <= 0
        ? 0.0
        : (controller.positions.last.pixels / max).clamp(0.0, 1.0);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = Skin.black);
    final rect = Rect.fromLTWH(at * (size.width - thumb) + 3, 3, thumb - 6, size.height - 6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, r),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6A6672), Color(0xFF3C3942)],
        ).createShader(rect),
    );
    final line = Paint()
      ..color = Skin.amber
      ..strokeWidth = 2;
    for (var i = -1; i <= 1; i++) {
      final x = rect.center.dx + i * 7;
      canvas.drawLine(Offset(x, rect.top + 4), Offset(x, rect.bottom - 4), line);
    }
  }

  @override
  bool shouldRepaint(_SideGripPainter old) =>
      old.thumb != thumb || old.max != max || old.controller != controller;
}

/// Las flechas del teclado, mientras esta pantalla es la de adelante y no se está escribiendo.
class ArrowKeys extends StatefulWidget {
  const ArrowKeys({super.key, required this.onStep, this.onEnter, required this.child});

  /// -1 = flecha izquierda, 1 = derecha.
  final ValueChanged<int> onStep;
  final VoidCallback? onEnter;
  final Widget child;

  @override
  State<ArrowKeys> createState() => _ArrowKeysState();
}

class _ArrowKeysState extends State<ArrowKeys> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_key);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    super.dispose();
  }

  KeyEventResult _key(KeyEvent e) {
    final step = e.logicalKey == LogicalKeyboardKey.arrowRight
        ? 1
        : e.logicalKey == LogicalKeyboardKey.arrowLeft
        ? -1
        : 0;
    final enter = widget.onEnter != null && e.logicalKey == LogicalKeyboardKey.enter;
    if (step == 0 && !enter) return KeyEventResult.ignored;
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return KeyEventResult.ignored;
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) return KeyEventResult.ignored;
    if (step != 0 && e is! KeyUpEvent) widget.onStep(step);
    if (enter && e is KeyDownEvent) widget.onEnter!();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
