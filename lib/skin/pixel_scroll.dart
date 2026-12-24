import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Deslizamiento que se para siempre en píxeles enteros. Las tiras son imágenes ya pintadas
/// (ver [Baked]): en medio píxel, cada una se redondea por su lado y se montan o se separan.
class PixelScrollController extends ScrollController {
  PixelScrollController(this.ratio);
  double ratio;

  @override
  ScrollPosition createScrollPosition(
          ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _PixelPosition(this, physics: physics, context: context, oldPosition: oldPosition);
}

class _PixelPosition extends ScrollPositionWithSingleContext {
  _PixelPosition(this.owner, {required super.physics, required super.context, super.oldPosition});
  final PixelScrollController owner;

  /// Lo que se movió el dedo y todavía no llegó a un píxel: si se perdiera, despacio no andaría.
  double _rest = 0;

  @override
  void applyUserOffset(double delta) {
    final wanted = delta + _rest;
    final whole = (wanted * owner.ratio).truncateToDouble() / owner.ratio;
    _rest = wanted - whole;
    super.applyUserOffset(whole);
  }

  @override
  void beginActivity(ScrollActivity? newActivity) {
    _rest = 0;
    super.beginActivity(newActivity);
  }

  @override
  double setPixels(double newPixels) {
    // Los topes se respetan exactos.
    final snapped = (newPixels * owner.ratio).roundToDouble() / owner.ratio;
    final over = super.setPixels(hasContentDimensions && newPixels >= maxScrollExtent
        ? newPixels
        : snapped);
    return over;
  }
}

/// Sin el estirado de Android al llegar a la punta: deformaba las tiras y parecía trabado.
class PlainScroll extends MaterialScrollBehavior {
  const PlainScroll();

  /// En la PC las listas también se arrastran con el mouse, como con el dedo.
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  Widget buildOverscrollIndicator(
          BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}
