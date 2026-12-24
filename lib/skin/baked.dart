import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../logic/frame_stats.dart';

/// Pinta a su hijo UNA vez en una imagen y la reusa hasta que algo adentro cambie.
///
/// El motor gráfico de Android redibuja toda la pantalla en cada cuadro, aunque solo
/// se mueva un vúmetro: sin esto, el metal, las sombras y los brillos se calculan
/// 20 veces por segundo y las tablets modestas se arrastran.
///
/// Adentro no puede haber [RepaintBoundary] ni [Opacity] (que también lo es) ni nada que se mueva solo (vúmetros):
/// eso va encima, por fuera. Un [Baked] dentro de otro no hace nada.
class Baked extends StatelessWidget {
  const Baked({super.key, required this.child, this.margin = 8, this.hole});
  final Widget child;

  /// De qué altura a qué altura no hace falta dibujar, porque otro lo tapa entero. Cambiarlo
  /// no obliga a pintar de nuevo.
  final (double, double)? hole;

  /// Lugar para los brillos que se salen del borde. Cuanto menos, menos trabajo.
  final double margin;

  /// Avisa que hay que pintar todo de nuevo. Android puede vaciar la memoria de video
  /// mientras la app está atrás: se llama al volver.
  static final ValueNotifier<int> epoch = ValueNotifier(0);

  static void refreshAll() {
    for (final c in ImageCacheOf._all) {
      c._images.clear();
    }
    epoch.value++;
  }

  @override
  Widget build(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_InsideBaked>() != null
          ? child
          : _InsideBaked(
              child: _BakedBox(
                  ratio: MediaQuery.devicePixelRatioOf(context),
                  margin: margin,
                  hole: hole,
                  child: child));
}

class _InsideBaked extends InheritedWidget {
  const _InsideBaked({required super.child});

  @override
  bool updateShouldNotify(_InsideBaked old) => false;
}

class _BakedBox extends SingleChildRenderObjectWidget {
  const _BakedBox({required this.ratio, required this.margin, this.hole, super.child});
  final (double, double)? hole;
  final double ratio;
  final double margin;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBaked(ratio, margin, hole);

  @override
  void updateRenderObject(BuildContext context, _RenderBaked box) => box
    ..ratio = ratio
    ..margin = margin
    ..hole = hole;
}

class _RenderBaked extends RenderProxyBox {
  _RenderBaked(this._ratio, this._margin, this._hole);

  (double, double)? _hole;
  set hole((double, double)? v) {
    if (v == _hole) return;
    _hole = v;
    super.markNeedsPaint(); // la imagen sigue sirviendo
  }

  /// Cambió algo de adentro: hay que pintar la imagen de nuevo.
  bool _stale = true;

  // Los de adentro avisan por acá.
  @override
  void markNeedsPaint() {
    _stale = true;
    super.markNeedsPaint();
  }

  double _margin;
  set margin(double v) {
    if (v == _margin) return;
    _margin = v;
    markNeedsPaint();
  }

  double _ratio;
  set ratio(double v) {
    if (v == _ratio) return;
    _ratio = v;
    markNeedsPaint();
  }

  ui.Image? _image;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    Baked.epoch.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    Baked.epoch.removeListener(markNeedsPaint);
    super.detach();
  }

  // Se vuelve a llamar a paint solo si cambió algo de adentro.
  @override
  bool get isRepaintBoundary => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final area = (Offset.zero & size).inflate(_margin);
    if (size.isEmpty || area.longestSide * _ratio > 4000) {
      super.paint(context, offset);
      return;
    }
    final old = _image;
    if (old != null && !_stale) return _show(context.canvas, old, offset + area.topLeft);
    FrameStats.bakes++;
    _stale = false;
    assert(_noInnerBoundaries(this));
    final layer = OffsetLayer();
    final inner = PaintingContext(layer, area);
    super.paint(inner, Offset.zero);
    // ignore: invalid_use_of_protected_member
    inner.stopRecordingIfNeeded();
    final image = layer.toImageSync(area, pixelRatio: _ratio);
    layer.dispose();
    _image?.dispose();
    _image = image;
    _show(context.canvas, image, offset + area.topLeft);
  }

  void _show(Canvas canvas, ui.Image image, Offset at) {
    final hole = _hole;
    if (hole == null) return drawBaked(canvas, image, at, _ratio);
    final w = image.width / _ratio;
    drawSlice(canvas, image, at, Rect.fromLTRB(0, 0, w, hole.$1 + _margin), _ratio);
    drawSlice(canvas, image, at, Rect.fromLTRB(0, hole.$2 + _margin, w, double.infinity), _ratio);
  }

  /// Una pieza que se pinta por su cuenta no avisaría acá que cambió, y quedaría vieja.
  static bool _noInnerBoundaries(RenderObject box) {
    box.visitChildren((child) {
      if (child.isRepaintBoundary) {
        throw FlutterError('Dentro de un Baked no puede ir $child');
      }
      _noInnerBoundaries(child);
    });
    return true;
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }
}

/// Dibuja la imagen píxel por píxel, sin estirarla.
void drawBaked(Canvas canvas, ui.Image image, Offset at, double ratio) {
  canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(at.dx, at.dy, image.width / ratio, image.height / ratio),
      Paint()..filterQuality = FilterQuality.none);
}

/// Dibuja solo la parte [part] (en puntos, dentro de la imagen) de una imagen puesta en [at].
void drawSlice(Canvas canvas, ui.Image image, Offset at, Rect part, double ratio) {
  final top = (part.top * ratio).roundToDouble().clamp(0.0, image.height.toDouble());
  final bottom = (part.bottom * ratio).roundToDouble().clamp(top, image.height.toDouble());
  if (bottom <= top) return;
  canvas.drawImageRect(
      image,
      Rect.fromLTRB(0, top, image.width.toDouble(), bottom),
      Rect.fromLTRB(at.dx, at.dy + top / ratio, at.dx + image.width / ratio, at.dy + bottom / ratio),
      Paint()..filterQuality = FilterQuality.none);
}

/// Imágenes que comparten muchas piezas iguales (la chapa de las 18 tiras, los LEDs).
class ImageCacheOf<K> {
  ImageCacheOf(this.max) {
    _all.add(this);
  }
  static final List<ImageCacheOf<Object?>> _all = [];
  final int max;
  final LinkedHashMap<K, ui.Image> _images = LinkedHashMap();

  ui.Image get(K key, Size size, double ratio, void Function(Canvas) draw) {
    final old = _images.remove(key);
    if (old != null) return _images[key] = old;
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(ratio));
    final picture = recorder.endRecording();
    final image =
        picture.toImageSync((size.width * ratio).ceil(), (size.height * ratio).ceil());
    picture.dispose();
    // No se libera a mano la que sale: puede estar todavía en pantalla.
    if (_images.length >= max) _images.remove(_images.keys.first);
    return _images[key] = image;
  }
}
