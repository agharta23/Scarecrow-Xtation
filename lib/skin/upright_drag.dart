import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Arrastre solo hacia arriba y abajo, para faders. Mira los primeros milímetros: si el dedo
/// va de costado, el gesto entero queda descartado para el fader, aunque después suba.
///
/// Con el arrastre común de Flutter no alcanza: si nadie más quiere el gesto (todos los
/// canales entran en pantalla y no hay nada para deslizar), se lo lleva el fader igual.
class UprightDrag extends StatelessWidget {
  const UprightDrag(
      {super.key,
      required this.enabled,
      required this.onStart,
      required this.onMove,
      required this.onEnd,
      this.onDoubleTap,
      required this.child});
  final bool enabled;
  final VoidCallback onStart;

  /// Cuánto se movió hacia abajo, en puntos.
  final ValueChanged<double> onMove;
  final VoidCallback onEnd;
  final VoidCallback? onDoubleTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          if (enabled && onDoubleTap != null)
            DoubleTapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
                    DoubleTapGestureRecognizer.new, (r) => r.onDoubleTap = onDoubleTap),
          if (enabled)
            _Upright: GestureRecognizerFactoryWithHandlers<_Upright>(
                _Upright.new,
                (r) => r
                  ..onStart = ((_) => onStart())
                  ..onUpdate = ((d) {
                    if (r.upright == true) onMove(d.primaryDelta!);
                  })
                  ..onEnd = ((_) => onEnd())
                  ..onCancel = onEnd),
        },
        child: child,
      );
}

/// La rueda del mouse en faders y perillas (versión de PC). Va de a pasitos: nunca hace saltar el valor.
/// Adentro de una lista, la rueda es del control que está bajo el puntero, no de la lista.
class WheelTurn extends StatelessWidget {
  const WheelTurn({super.key, required this.onTurn, required this.child});

  /// Muescas hacia arriba (negativo = hacia abajo). Null = el control no responde y la lista se desliza.
  final ValueChanged<double>? onTurn;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerSignal: onTurn == null
            ? null
            : (e) {
                if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
                GestureBinding.instance.pointerSignalResolver
                    .register(e, (_) => onTurn!((-e.scrollDelta.dy / 100).clamp(-3.0, 3.0)));
              },
        child: child,
      );
}

class _Upright extends VerticalDragGestureRecognizer {
  /// null mientras no se sabe para dónde va el dedo.
  bool? upright;
  int? _pointer;
  Offset _from = Offset.zero;

  /// Menos que lo que tarda la lista en empezar a deslizarse (18).
  static const double _enough = 14;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer == null) {
      _pointer = event.pointer;
      _from = event.position;
      upright = null;
    }
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && event.pointer == _pointer && upright == null) {
      final d = event.position - _from;
      if (d.distance >= _enough) {
        upright = d.dy.abs() > d.dx.abs() * 1.3;
        if (upright == false) {
          resolve(GestureDisposition.rejected);
          return;
        }
      }
    }
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? deviceTouchSlop) =>
      upright == true && super.hasSufficientGlobalDistanceToAccept(kind, deviceTouchSlop);

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    super.didStopTrackingLastPointer(pointer);
  }
}
