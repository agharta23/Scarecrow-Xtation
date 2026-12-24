import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/look.dart';
import 'baked.dart';

/// Paleta y piezas básicas del look Scarecrow (metal oscuro + neón magenta).
abstract final class Skin {
  static const neon = Color(0xFFFF4FD8);

  /// El color que eligió el usuario para las teclas prendidas.
  static Color get accent => x18Color(Look.current.value.accent);

  /// La skin elegida.
  static SkinStyle get style => SkinStyle.all[Look.current.value.style];

  /// Chapas: arriba, medio y abajo (ver [Look.metals]).
  static const _metals = [
    [Color(0xFF45434C), Color(0xFF2F2E35), Color(0xFF232228)],
    [Color(0xFF29282D), Color(0xFF19181C), Color(0xFF100F12)],
    [Color(0xFF6D6F78), Color(0xFF50525A), Color(0xFF3B3C43)],
    [Color(0xFF33415C), Color(0xFF222D44), Color(0xFF172033)],
    [Color(0xFF5E4230), Color(0xFF42291B), Color(0xFF2D1B12)],
  ];

  static const amber = Color(0xFFFFB03A);
  static const green = Color(0xFF3DF08A);
  static const red = Color(0xFFFF3347);

  /// Lo que atenúan la puerta y el compresor. Más anaranjado que el rojo de un fader rojo, para no
  /// confundirlos (el autor, 2026-12-21).
  static const cut = Color(0xFFFF6A1F);
  static const ink = Color(0xFFE9E6EF);
  static const dim = Color(0xFF9A97A6);
  static const ledOff = Color(0xFF3A3840);
  static const black = Color(0xFF08070A);

  static const label = TextStyle(
    fontFamily: 'Oswald',
    fontWeight: FontWeight.w500,
    letterSpacing: 0.6,
    color: ink,
  );
  static const digits = TextStyle(fontFamily: 'ShareTechMono', color: ink);

  /// Letras apoyadas en la chapa: claras u oscuras según la skin (en ANALÓGICA la chapa es clara).
  static TextStyle get panelLabel => label.copyWith(color: style.panelInk);

  /// Letra secundaria sobre la chapa (títulos chicos, notas).
  static Color get panelDim => onPanel(style.panelDim);

  /// Un color de letra, oscurecido o aclarado lo justo para que se lea sobre la chapa.
  static Color onPanel(Color c) => _legible(c, style.panel, style.panelInk);

  /// Lo mismo sobre una tecla apagada (en CLÁSICA son color crema).
  static Color onKey(Color c) => _legible(c, style.keyOff, style.keyInk);

  static Color _legible(Color c, List<Color>? backs, Color ink) {
    if (backs == null) return c;
    for (var k = 0.0; k < 1; k += 0.1) {
      final now = Color.lerp(c, ink, k)!;
      if (backs.every((b) => contrast(now, b) >= 3.2)) return now;
    }
    return ink;
  }

  /// De 1 (iguales) a 21 (blanco y negro). Menos de 3 cuesta leerlo.
  static double contrast(Color a, Color b) {
    final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
    return x > y ? x / y : y / x;
  }

  /// Colores de cinta de la X18 (0..7; del 8 al 15 son los mismos, invertidos).
  static const _x18 = [
    Color(0xFF6A6872), Color(0xFFFF4354), Color(0xFF35DE70), Color(0xFFFFD640), //
    Color(0xFF4C86FF), Color(0xFFFF4FD8), Color(0xFF35DCF2), Color(0xFFF0EEF5),
  ];
  static Color x18Color(int i) => _x18[i & 7];

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
    ).copyWith(primary: accent, surface: const Color(0xFF17161B));
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF17161B),
      fontFamily: 'Oswald',
      useMaterial3: true,
    );
  }
}

/// Chapa de metal cepillado con borde biselado y, si se pide, tornillos.
class MetalPanel extends StatelessWidget {
  const MetalPanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 8,
    this.screws = false,
    this.light = false,
  });

  /// Un poco más clara, para que resalte entre las demás (los subgrupos).
  final bool light;
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final bool screws;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _MetalPainter(radius, screws, light, MediaQuery.devicePixelRatioOf(context), Look.current.value),
    child: Padding(padding: padding, child: child),
  );
}

/// La chapa sola, para quien arma una imagen con ella de fondo.
void paintMetal(Canvas canvas, Size size, double ratio, {double radius = 8, bool light = false}) =>
    _MetalPainter(radius, false, light, ratio, Look.current.value)._draw(canvas, size);

class _MetalPainter extends CustomPainter {
  _MetalPainter(this.radius, this.screws, this.light, this.ratio, this.look) : super(repaint: Baked.epoch);
  final Look look;
  final bool light;
  final double ratio;
  static final _cache = ImageCacheOf<Object>(24);
  final double radius;
  final bool screws;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final image = _cache.get((size, radius, screws, light, ratio, look), size, ratio, (c) => _draw(c, size));
    drawBaked(canvas, image, Offset.zero, ratio);
  }

  void _draw(Canvas canvas, Size size) {
    final st = SkinStyle.all[look.style];
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: st.panel ?? Skin._metals[look.metal],
          stops: const [0, 0.25, 1],
        ).createShader(rect),
    );
    // Vetas del cepillado (siempre las mismas: semilla fija).
    final rnd = math.Random(7);
    final line = Paint()..strokeWidth = 0.6;
    for (double y = 0; st.brush > 0 && y < size.height; y += 1.5) {
      final a = rnd.nextDouble() * st.brush;
      line.color = (rnd.nextBool() ? Colors.white : Colors.black).withValues(alpha: a);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    if (light) canvas.drawRect(rect, Paint()..color = const Color(0x2EFFFFFF));
    canvas.restore();
    canvas.drawRRect(
      rr.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: st.edge,
        ).createShader(rect),
    );
    if (st.neonEdge) {
      final c = st.neonColor ?? Skin.x18Color(look.accent);
      canvas.drawRRect(
        rr.deflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = c.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawRRect(
        rr.deflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = c.withValues(alpha: 0.75),
      );
    }
    // Tornillos: donde se pidan y, en las skins que los llevan, en los paneles grandes.
    if (screws || (st.screws && size.width > 120 && size.height > 120)) {
      const m = 9.0;
      var angle = 0.5;
      for (final c in [
        const Offset(m, m),
        Offset(size.width - m, m),
        Offset(m, size.height - m),
        Offset(size.width - m, size.height - m),
      ]) {
        _screw(canvas, c, angle += 0.9);
      }
    }
  }

  void _screw(Canvas canvas, Offset c, double angle) {
    final r = Rect.fromCircle(center: c, radius: 4);
    canvas.drawCircle(c, 4.8, Paint()..color = Colors.black54);
    canvas.drawCircle(
      c,
      4,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFC9C7D0), Color(0xFF5B5963)],
        ).createShader(r),
    );
    final d = Offset(math.cos(angle), math.sin(angle)) * 3.2;
    canvas.drawLine(
      c - d,
      c + d,
      Paint()
        ..color = Colors.black87
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_MetalPainter old) =>
      old.radius != radius ||
      old.screws != screws ||
      old.ratio != ratio ||
      old.look != look ||
      old.light != light;
}

class Led extends StatelessWidget {
  const Led({super.key, required this.color, required this.on, this.size = 8});
  final Color color;
  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) => Baked(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? Color.lerp(color, Colors.white, 0.35) : Skin.ledOff,
        border: Border.all(color: Colors.black, width: 1),
        boxShadow: on ? [BoxShadow(color: color, blurRadius: size, spreadRadius: 1)] : null,
      ),
    ),
  );
}

/// Tecla de consola: se hunde al apretarla y se enciende con su color.
class ConsoleKey extends StatefulWidget {
  const ConsoleKey({
    super.key,
    required this.child,
    required this.lit,
    this.color,
    this.onTap,
    this.onDown,
    this.onLongPress,
    this.dim = false,
  });

  final Widget child;
  final bool lit;

  /// Trabada: se ve apagada.
  final bool dim;

  /// null = el que eligió el usuario.
  final Color? color;
  final VoidCallback? onTap;

  /// Se llama al apoyar el dedo, con la hora exacta del toque según la pantalla (para el
  /// TAP): si la tablet está ocupada, el aviso llega tarde pero la hora es la buena.
  final ValueChanged<Duration>? onDown;
  final VoidCallback? onLongPress;

  @override
  State<ConsoleKey> createState() => _ConsoleKeyState();
}

class _ConsoleKeyState extends State<ConsoleKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? Skin.accent;
    final lit = widget.lit;
    final st = Skin.style;
    // Neón: la tecla prendida sigue oscura, con el borde y la letra de color.
    final outline = lit && st.outlineLit;
    final glass = outline ? Color.lerp(st.keyOff[0], c, _down ? 0.35 : 0.14)! : null;
    var top = lit ? Color.lerp(c, Colors.white, _down ? 0.6 : 0.25)! : st.keyOff[0];
    var bottom = lit ? Color.lerp(c, Colors.black, 0.35)! : st.keyOff[1];
    if (st.flatKeys) {
      top = bottom = lit
          ? Color.lerp(c, Colors.white, _down ? 0.35 : 0.0)!
          : (_down ? Color.lerp(st.keyOff[0], Colors.white, 0.12)! : st.keyOff[0]);
    }
    if (glass != null) top = bottom = glass;
    final ink = outline ? Color.lerp(c, Colors.white, 0.3)! : (lit ? Skin.black : st.keyInk);
    return Listener(
      onPointerDown: (e) {
        setState(() => _down = true);
        widget.onDown?.call(e.timeStamp);
      },
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Baked(
          child: Container(
            padding: const EdgeInsets.all(2.5),
            foregroundDecoration: widget.dim
                ? BoxDecoration(
                    color: const Color(0x99201F25),
                    borderRadius: BorderRadius.circular(st.keyRadius),
                  )
                : null,
            decoration: BoxDecoration(
              color: Skin.black,
              borderRadius: BorderRadius.circular(st.keyRadius),
              boxShadow: [
                if (lit && st.keyGlow > 0) BoxShadow(color: c.withValues(alpha: st.keyGlow), blurRadius: 12),
                if (!st.flatKeys) const BoxShadow(color: Color(0x33FFFFFF), offset: Offset(0, 1)),
              ],
            ),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(math.max(1, st.keyRadius - 2)),
                border: outline
                    ? Border.all(color: c, width: 1.6)
                    : Border.all(color: Colors.white.withValues(alpha: lit ? 0.45 : st.keyBorder)),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: _down && !lit ? [bottom, top] : [top, bottom],
                ),
              ),
              // Los íconos sin color propio toman el de las letras de la tecla.
              child: IconTheme.merge(
                data: IconThemeData(color: ink),
                child: DefaultTextStyle(
                  style: Skin.label.copyWith(color: ink, fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cómo es la cinta con el nombre de la tira. El color del canal se ve en todas.
enum NameStyle {
  /// Cinta pintada del color del canal (la de siempre).
  solid,

  /// Cinta de papel como la que se pega en las consolas, con una franja del color del canal.
  tape,

  /// Oscura con la letra y una raya abajo del color del canal (pantalla).
  outline,

  /// Placa grabada oscura con letra crema y una franja de color arriba.
  engraved,

  /// Oscura con el borde y la letra del color del canal, brillando.
  neon,
}

/// Lo que cambia de una skin a otra (Personalizar → ASPECTO). Los colores de cinta de cada canal y los
/// del vúmetro son los mismos en todas: dicen algo, no son adorno.
class SkinStyle {
  const SkinStyle({
    this.panel,
    this.brush = 0.05,
    this.screws = false,
    this.edge = const [Color(0x66FFFFFF), Color(0x00000000), Color(0xCC000000)],
    this.neonEdge = false,
    this.neonColor,
    this.keyOff = const [Color(0xFF56545F), Color(0xFF2B2A31)],
    this.keyInk = Skin.ink,
    this.keyBorder = 0.16,
    this.keyRadius = 7,
    this.keyGlow = 0.55,
    this.flatKeys = false,
    this.outlineLit = false,
    this.capBody,
    this.capFlat = false,
    this.capOutline = false,
    this.capRadius = 5,
    this.capTint = true,
    this.slot = Skin.black,
    this.names = NameStyle.solid,
    this.logoDisc = false,
    this.panelInk = Skin.ink,
    this.panelDim = Skin.dim,
  });

  final NameStyle names;

  /// Círculo oscuro detrás del logo (para chapas claras).
  final bool logoDisc;

  /// Letras y marcas impresas sobre la chapa (escala de los faders).
  final Color panelInk;
  final Color panelDim;

  /// Chapa: arriba, medio y abajo. null = la que se eligió en "Chapa".
  final List<Color>? panel;

  /// Fuerza de las vetas del cepillado (0 = lisa).
  final double brush;

  /// Tornillos en todos los paneles grandes.
  final bool screws;

  /// Borde de la chapa: luz arriba, sombra abajo.
  final List<Color> edge;

  /// Borde con el color de las teclas prendidas, que brilla.
  final bool neonEdge;

  /// Color fijo del borde que brilla (si no, el acento elegido).
  final Color? neonColor;

  /// Tecla apagada: arriba y abajo.
  final List<Color> keyOff;
  final Color keyInk;

  /// Opacidad del filo blanco de la tecla apagada.
  final double keyBorder;
  final double keyRadius;

  /// Cuánto brilla alrededor una tecla prendida (0 = nada).
  final double keyGlow;

  /// Teclas sin relieve (un solo color).
  final bool flatKeys;

  /// Tecla prendida: oscura con el borde y la letra de color (neón).
  final bool outlineLit;

  /// Cuerpo de la tapa del fader (de arriba abajo). null = la de siempre.
  final List<Color>? capBody;

  /// Tapa plana: sin estrías ni relieve (digital).
  final bool capFlat;

  /// Tapa negra con el borde del color del canal (neón).
  final bool capOutline;
  final double capRadius;

  /// Teñir la tapa con el color del canal (según "Tapas de los faders"). La analógica va cromada.
  final bool capTint;

  /// Fondo de la ranura del fader.
  final Color slot;

  static const all = [
    // SCARECROW: la de siempre.
    SkinStyle(),
    // ANALÓGICA: aluminio claro cepillado, tornillos, tapas cromadas, teclas de goma negra y cinta de papel.
    SkinStyle(
      panel: [Color(0xFFBEC1C6), Color(0xFFA8ABB1), Color(0xFF8D9097)],
      names: NameStyle.tape,
      logoDisc: true,
      panelInk: Color(0xFF15161A),
      panelDim: Color(0xFF3C3E44),
      brush: 0.11,
      screws: true,
      edge: [Color(0xAAFFFFFF), Color(0x00000000), Color(0xDD000000)],
      keyOff: [Color(0xFF3B3B40), Color(0xFF151517)],
      keyBorder: 0.10,
      keyRadius: 5,
      keyGlow: 0.35,
      capBody: [
        Color(0xFFFFFFFF), Color(0xFFD9DBE0), Color(0xFF8E9198), Color(0xFF55575D), //
        Color(0xFFA4A7AE), Color(0xFFE6E8EC), Color(0xFF7A7D84),
      ],
      capRadius: 3,
      capTint: false,
      slot: Color(0xFF0B0B0C),
    ),
    // DIGITAL: negro plano, filos finos, sin brillos. Es la que menos le cuesta a la tablet.
    SkinStyle(
      panel: [Color(0xFF111114), Color(0xFF0E0E11), Color(0xFF0B0B0D)],
      brush: 0,
      edge: [Color(0x26FFFFFF), Color(0x26FFFFFF), Color(0x26FFFFFF)],
      keyOff: [Color(0xFF1B1B1F), Color(0xFF1B1B1F)],
      keyBorder: 0.14,
      keyRadius: 3,
      keyGlow: 0,
      flatKeys: true,
      capFlat: true,
      capRadius: 2,
      slot: Color(0xFF26262B),
      names: NameStyle.outline,
    ),
    // CLÁSICA: verde gris de consola vieja, teclas color crema.
    SkinStyle(
      panel: [Color(0xFF6A7A73), Color(0xFF55645E), Color(0xFF414D48)],
      brush: 0.035,
      screws: true,
      keyOff: [Color(0xFFEDE5D0), Color(0xFFC6BCA2)],
      keyInk: Color(0xFF26231D),
      keyBorder: 0.35,
      keyRadius: 4,
      keyGlow: 0.25,
      capBody: [
        Color(0xFFF4EEDD), Color(0xFFE3DAC2), Color(0xFFB8AE95), Color(0xFF8E8571), //
        Color(0xFFC2B89F), Color(0xFFE6DDC6), Color(0xFFA39A82),
      ],
      capRadius: 4,
      slot: Color(0xFF1C2320),
      names: NameStyle.engraved,
      panelInk: Color(0xFFF1EAD6),
      panelDim: Color(0xFFC9C0A6),
    ),
    // NEÓN: gris pizarra azulado como X AIR de iPad (pedido de el autor), bordes celeste verdoso que brillan.
    SkinStyle(
      panel: [Color(0xFF2E3940), Color(0xFF242D33), Color(0xFF192024)],
      brush: 0,
      neonEdge: true,
      neonColor: Color(0xFF45C8D0),
      keyOff: [Color(0xFF3B464D), Color(0xFF2F383E)],
      keyBorder: 0.10,
      keyRadius: 6,
      keyGlow: 0.8,
      flatKeys: true,
      outlineLit: true,
      capOutline: true,
      capRadius: 6,
      slot: Color(0xFF12181B),
      names: NameStyle.neon,
    ),
  ];
}
