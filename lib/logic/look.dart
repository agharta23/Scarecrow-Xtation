import 'lang.dart';
import 'package:flutter/foundation.dart';

/// El aspecto de la consola. Lo elige el usuario y se guarda con su configuración.
class Look {
  const Look({this.accent = 5, this.metal = 0, this.caps = 0, this.style = 0});

  /// Color de las teclas prendidas: uno de los 7 de cinta (5 = magenta Scarecrow).
  final int accent;

  /// Chapa (solo en la skin SCARECROW: las demás traen la suya).
  final int metal;
  final int caps;

  /// La skin de toda la app (ver [styles]).
  final int style;

  static const _metals = ['GRAFITO', 'NEGRO', 'ACERO', 'AZUL NOCHE', 'NOGAL'];
  static List<String> get metals => [for (final n in _metals) term(n)];
  static const _capStyles = ['DE COLOR', 'METAL', 'NEGRAS'];
  static List<String> get capStyles => [for (final n in _capStyles) term(n)];

  /// Pedido de el autor (2026-12-20): la de siempre, una más metálica y analógica, una minimalista
  /// digital, una clásica y una de neón.
  static const _styles = ['SCARECROW', 'ANALÓGICA', 'DIGITAL', 'CLÁSICA', 'NEÓN'];
  static List<String> get styles => [for (final n in _styles) term(n)];

  static final ValueNotifier<Look> current = ValueNotifier(const Look());

  Look copyWith({int? accent, int? metal, int? caps, int? style}) => Look(
    accent: accent ?? this.accent,
    metal: metal ?? this.metal,
    caps: caps ?? this.caps,
    style: style ?? this.style,
  );

  Map<String, dynamic> toJson() => {'accent': accent, 'metal': metal, 'caps': caps, 'style': style};

  static Look fromJson(Map<String, dynamic>? j) => j == null
      ? const Look()
      : Look(
          accent: (j['accent'] as int).clamp(1, 7),
          metal: (j['metal'] as int).clamp(0, metals.length - 1),
          caps: (j['caps'] as int).clamp(0, capStyles.length - 1),
          style: (j['style'] as int? ?? 0).clamp(0, styles.length - 1),
        );

  @override
  bool operator ==(Object other) =>
      other is Look &&
      other.accent == accent &&
      other.metal == metal &&
      other.caps == caps &&
      other.style == style;

  @override
  int get hashCode => Object.hash(accent, metal, caps, style);
}
