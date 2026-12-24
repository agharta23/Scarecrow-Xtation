import 'package:flutter/material.dart';

import 'skin.dart';

/// Cómo es la cara de cada efecto: chapa, letras, perillas y dibujo de la tapa. Cada una
/// recuerda a la clase de aparato que imita, con dibujos propios (sin marcas ni logos).
enum Plate { brushed, painted, hammered, tolex, wood }

enum KnobShape { round, skirt, chicken, fluted, flat }

enum KnobScale { leds, ticks, numbers }

/// Dibujo de la tapa.
enum FxArt {
  hall,
  air,
  plate,
  room,
  chamber,
  gate,
  reverse,
  taps,
  echo,
  wave,
  jet,
  phase, //
  filter,
  rotor,
  pan,
  keys,
  eq,
  deess,
  transient,
  limit,
  bands,
  tubes,
  harmonics, //
  field,
  speaker,
  tubeEq,
}

/// Cómo se acomodan los controles.
enum FxPlan { grid, levers, buttons, opto, fet }

class KnobLook {
  const KnobLook(this.shape, this.body, this.line, {this.cap, this.scale = KnobScale.ticks});
  final KnobShape shape;
  final Color body;

  /// Color de la raya que marca la posición.
  final Color line;

  /// Tapa del centro, si es de otro color.
  final Color? cap;
  final KnobScale scale;
}

const _black = KnobLook(KnobShape.round, Color(0xFF2A2A2E), Colors.white);
const _bakelite = KnobLook(KnobShape.skirt, Color(0xFF17171A), Colors.white, scale: KnobScale.numbers);
const _chrome = KnobLook(KnobShape.round, Color(0xFFC6C9D0), Color(0xFF15151A));
const _silverCap = KnobLook(KnobShape.fluted, Color(0xFF1B1B1E), Colors.white, cap: Color(0xFFC9CCD3));
const _cream = KnobLook(KnobShape.chicken, Color(0xFFEBDDB8), Color(0xFF6B4A22), scale: KnobScale.numbers);
const _pointer = KnobLook(KnobShape.chicken, Color(0xFF1D1D20), Colors.white, scale: KnobScale.numbers);
const _leds = KnobLook(KnobShape.round, Color(0xFF33343B), Colors.white, scale: KnobScale.leds);

KnobLook _capped(Color cap) => KnobLook(KnobShape.fluted, const Color(0xFF1B1B1E), Colors.white, cap: cap);
KnobLook _flat(Color body) => KnobLook(KnobShape.flat, body, Colors.white);

class FxLook {
  const FxLook(
    this.top,
    this.bottom,
    this.art, {
    this.plate = Plate.brushed,
    this.ink = const Color(0xFFEDEBF2),
    this.led = Skin.amber,
    this.accent = Skin.amber,
    this.knob = _black,
    this.plan = FxPlan.grid,
    this.needle = false,
    this.screen = false,
    this.toggles = false,
    this.woodEars = false,
    this.second,
  });

  final Color top;
  final Color bottom;
  final FxArt art;

  /// Los combinados tienen dos dibujos.
  final FxArt? second;
  final Plate plate;

  /// Letras impresas en la chapa.
  final Color ink;

  /// Números de las pantallitas.
  final Color led;

  /// Color de los detalles.
  final Color accent;
  final KnobLook knob;
  final FxPlan plan;

  /// Con instrumento de aguja (muestra el nivel de la vuelta del efecto).
  final bool needle;

  /// El nombre va en una pantalla, como en los aparatos digitales.
  final bool screen;

  /// Los ON/OFF son llaves de palanca con lamparita piloto, como en los aparatos de válvulas.
  final bool toggles;

  /// Costados de madera en vez de orejas de rack (los sintetizadores y pedales de estudio).
  final bool woodEars;
}

const _dark = Color(0xFF1B1A1E);
const _red = Color(0xFFFF4A3D);
const _green = Color(0xFF6BFF8E);
const _cyan = Color(0xFF6FE3FF);

const _reverbs = {
  'HALL': FxLook(
    Color(0xFF4A4036),
    Color(0xFF2C251F),
    FxArt.hall,
    plate: Plate.painted,
    led: _red,
    accent: Color(0xFFE8B872),
    screen: true,
  ),
  'AMBI': FxLook(
    Color(0xFF3F5560),
    Color(0xFF223038),
    FxArt.air,
    plate: Plate.painted,
    led: _cyan,
    accent: Color(0xFFA7E2F2),
    screen: true,
  ),
  'RPLT': FxLook(
    Color(0xFF8C8F98),
    Color(0xFF5B5E67),
    FxArt.plate,
    ink: _dark,
    led: _cyan,
    accent: Color(0xFF9CC9E6),
    knob: _silverCap,
  ),
  'ROOM': FxLook(
    Color(0xFF40503F),
    Color(0xFF243024),
    FxArt.room,
    plate: Plate.painted,
    led: _green,
    accent: Color(0xFFBFE3A6),
    screen: true,
  ),
  'CHAM': FxLook(
    Color(0xFF59442F),
    Color(0xFF33261A),
    FxArt.chamber,
    plate: Plate.hammered,
    accent: Color(0xFFF0C98B),
    knob: _bakelite,
    toggles: true,
  ),
  // Placa de chapa de los 60: caja gris martillada.
  'PLAT': FxLook(
    Color(0xFFB4B7BC),
    Color(0xFF83868D),
    FxArt.plate,
    plate: Plate.hammered,
    ink: _dark,
    accent: Color(0xFFFFA48F),
    knob: _bakelite,
    toggles: true,
  ),
  'VREV': FxLook(
    Color(0xFF2E5277),
    Color(0xFF183049),
    FxArt.air,
    plate: Plate.painted,
    led: _red,
    accent: Color(0xFFFF5340),
    plan: FxPlan.levers,
  ),
  'VRM': FxLook(
    Color(0xFFD5CFBF),
    Color(0xFFA9A28F),
    FxArt.room,
    plate: Plate.painted,
    ink: _dark,
    led: _green,
    accent: Color(0xFF8FC0F5),
    screen: true,
  ),
  'GATE': FxLook(
    Color(0xFF222227),
    Color(0xFF121215),
    FxArt.gate,
    led: _red,
    accent: _red,
    knob: _leds,
    screen: true,
  ),
  'RVRS': FxLook(
    Color(0xFF2B2238),
    Color(0xFF171120),
    FxArt.reverse,
    led: Color(0xFFD9A4FF),
    accent: Color(0xFFC07BFF),
    knob: _leds,
    screen: true,
  ),
};

const _delays = {
  'DLY': FxLook(Color(0xFF1F3B4A), Color(0xFF101F28), FxArt.echo, led: _green, accent: _green, screen: true),
  '3TAP': FxLook(
    Color(0xFF54383A),
    Color(0xFF301D1F),
    FxArt.taps,
    plate: Plate.painted,
    led: _red,
    accent: Color(0xFFFF9C7A),
    screen: true,
  ),
  '4TAP': FxLook(
    Color(0xFF3A3A58),
    Color(0xFF1F1F34),
    FxArt.taps,
    plate: Plate.painted,
    led: _cyan,
    accent: Color(0xFF9DB4FF),
    screen: true,
  ),
  'MODD': FxLook(
    Color(0xFF28454A),
    Color(0xFF142629),
    FxArt.echo,
    second: FxArt.wave,
    plate: Plate.painted,
    accent: Color(0xFF7FE8D2),
    screen: true,
  ),
};

final _modulation = {
  'CRS': FxLook(
    const Color(0xFF3C7FB8),
    const Color(0xFF1F4C78),
    FxArt.wave,
    plate: Plate.hammered,
    led: Colors.white,
    accent: const Color(0xFFCDEBFF),
    knob: _capped(const Color(0xFFDDE6EE)),
  ),
  'FLNG': const FxLook(
    Color(0xFF7A5AA8),
    Color(0xFF463068),
    FxArt.jet,
    plate: Plate.hammered,
    led: Colors.white,
    accent: Color(0xFFEBD3FF),
  ),
  'PHAS': const FxLook(
    Color(0xFFE08A2C),
    Color(0xFFAE5E12),
    FxArt.phase,
    plate: Plate.hammered,
    ink: _dark,
    led: Colors.white,
    accent: Color(0xFFFFB25A),
  ),
  'DIMC': const FxLook(
    Color(0xFFB9BDC3),
    Color(0xFF888D96),
    FxArt.wave,
    ink: _dark,
    led: _red,
    accent: Color(0xFFA9C4F2),
    plan: FxPlan.buttons,
  ),
  // Filtro analógico de estudio: frente negro con costados de madera.
  'FILT': const FxLook(
    Color(0xFF26262A),
    Color(0xFF151517),
    FxArt.filter,
    plate: Plate.painted,
    accent: Color(0xFFF2EAD8),
    knob: _silverCap,
    toggles: true,
    woodEars: true,
  ),
  'ROTA': const FxLook(
    Color(0xFF7A4A26),
    Color(0xFF472812),
    FxArt.rotor,
    plate: Plate.wood,
    accent: Color(0xFFE9C893),
    knob: _cream,
    toggles: true,
  ),
  'PAN': const FxLook(
    Color(0xFF4F6F5E),
    Color(0xFF2F493A),
    FxArt.pan,
    plate: Plate.tolex,
    led: Colors.white,
    accent: Color(0xFFF4EBCB),
    knob: _cream,
    toggles: true,
  ),
  'SUB': const FxLook(
    Color(0xFF6A4632),
    Color(0xFF3C261A),
    FxArt.keys,
    plate: Plate.hammered,
    accent: Color(0xFFF2A54C),
  ),
  'PIT': const FxLook(
    Color(0xFF2C2F36),
    Color(0xFF16181D),
    FxArt.keys,
    led: _cyan,
    accent: _cyan,
    knob: _chrome,
    screen: true,
  ),
};

const _combos = {
  'D/RV': FxLook(
    Color(0xFF2B4257),
    Color(0xFF17242F),
    FxArt.echo,
    second: FxArt.chamber,
    led: _green,
    accent: Color(0xFF9BE7FF),
    screen: true,
  ),
  'CR/R': FxLook(
    Color(0xFF2D5A80),
    Color(0xFF173148),
    FxArt.wave,
    second: FxArt.chamber,
    led: _cyan,
    accent: Color(0xFFCDEBFF),
    screen: true,
  ),
  'FL/R': FxLook(
    Color(0xFF523F74),
    Color(0xFF2B2040),
    FxArt.jet,
    second: FxArt.chamber,
    led: Color(0xFFD9A4FF),
    accent: Color(0xFFEBD3FF),
    screen: true,
  ),
  'D/CR': FxLook(
    Color(0xFF1F5658),
    Color(0xFF102F30),
    FxArt.echo,
    second: FxArt.wave,
    led: _green,
    accent: Color(0xFF9FF5E3),
    screen: true,
  ),
  'D/FL': FxLook(
    Color(0xFF4A3560),
    Color(0xFF271B34),
    FxArt.echo,
    second: FxArt.jet,
    led: Color(0xFFFFB0E6),
    accent: Color(0xFFFFC7EE),
    screen: true,
  ),
};

const _eqs = {
  'GEQ': FxLook(Color(0xFF34343A), Color(0xFF1C1C20), FxArt.eq),
  'TEQ': FxLook(Color(0xFF2A4468), Color(0xFF15243A), FxArt.eq, led: _cyan, accent: _cyan),
  // EQ de programa de válvulas de los 50: gris azulado martillado, perillas de baquelita y llaves.
  'P1A': FxLook(
    Color(0xFF7690A0),
    Color(0xFF526876),
    FxArt.tubeEq,
    plate: Plate.hammered,
    led: Colors.white,
    accent: Color(0xFFF1F5F8),
    knob: _bakelite,
    toggles: true,
  ),
  'PQ5': FxLook(
    Color(0xFF718C99),
    Color(0xFF4E6570),
    FxArt.tubeEq,
    plate: Plate.hammered,
    led: Colors.white,
    accent: Color(0xFFF1F5F8),
    knob: _bakelite,
    toggles: true,
  ),
};

final _dynamics = {
  'DES': const FxLook(
    Color(0xFF41464F),
    Color(0xFF23262C),
    FxArt.deess,
    led: _cyan,
    accent: _cyan,
    knob: _chrome,
  ),
  'WAVD': FxLook(
    const Color(0xFF2B2D31),
    const Color(0xFF151619),
    FxArt.transient,
    knob: _capped(const Color(0xFF8E939D)),
  ),
  'LIM': const FxLook(
    Color(0xFF39506B),
    Color(0xFF1D2B3C),
    FxArt.limit,
    plate: Plate.painted,
    led: _cyan,
    accent: Color(0xFFA9D4FF),
    knob: _chrome,
    needle: true,
  ),
  'CMB': FxLook(
    const Color(0xFF33363C),
    const Color(0xFF1A1C20),
    FxArt.bands,
    led: _green,
    accent: _green,
    knob: _capped(const Color(0xFF3E6FB5)),
  ),
  // Compresor de válvulas variable-mu: gris oscuro martillado, perillas grandes y aguja.
  'FAC': const FxLook(
    Color(0xFF5E6266),
    Color(0xFF3A3D41),
    FxArt.tubes,
    plate: Plate.hammered,
    accent: Color(0xFFFFB86B),
    knob: _bakelite,
    needle: true,
    toggles: true,
  ),
  // Óptico: frente de aluminio, aguja al medio, dos perillas grandes y la llave COMP/LIMIT.
  'LEC': const FxLook(
    Color(0xFFC3C5C8),
    Color(0xFF96999E),
    FxArt.tubes,
    ink: _dark,
    accent: Color(0xFFFFB86B),
    knob: _bakelite,
    plan: FxPlan.opto,
    needle: true,
    toggles: true,
  ),
  // FET de frente negro: perillas de aluminio, botones de ratio y aguja a la derecha.
  'ULC': const FxLook(
    Color(0xFF2D2E33),
    Color(0xFF17181B),
    FxArt.limit,
    accent: Color(0xFF7FB0F5),
    knob: _chrome,
    plan: FxPlan.fet,
    needle: true,
    toggles: true,
  ),
};

final _color = {
  'ENH': FxLook(
    const Color(0xFF24365A),
    const Color(0xFF121C31),
    FxArt.harmonics,
    led: _cyan,
    accent: const Color(0xFF8FB8FF),
    knob: _flat(const Color(0xFF4A6FB0)),
  ),
  'EXC': FxLook(
    const Color(0xFF26262A),
    const Color(0xFF121214),
    FxArt.harmonics,
    led: const Color(0xFFFF8A2B),
    accent: const Color(0xFFFF8A2B),
    knob: _flat(const Color(0xFFD9701C)),
  ),
  'IMG': FxLook(
    const Color(0xFF3B4A52),
    const Color(0xFF1E282D),
    FxArt.field,
    led: _green,
    accent: const Color(0xFF9FF5E3),
    knob: _flat(const Color(0xFF55707C)),
  ),
  'EDI': const FxLook(
    Color(0xFF1C3A66),
    Color(0xFF0E1F39),
    FxArt.field,
    accent: Color(0xFFFFD27A),
    knob: _silverCap,
  ),
  'SON': FxLook(
    const Color(0xFF1E1E21),
    const Color(0xFF0F0F11),
    FxArt.transient,
    led: _red,
    accent: const Color(0xFFE4E6EB),
    knob: _capped(const Color(0xFFB33A2E)),
  ),
  'AMP': const FxLook(
    Color(0xFFCBA75F),
    Color(0xFF99763A),
    FxArt.speaker,
    plate: Plate.tolex,
    ink: Color(0xFF241807),
    knob: _pointer,
    toggles: true,
  ),
  'DRV': const FxLook(
    Color(0xFF5A2A22),
    Color(0xFF311410),
    FxArt.tubes,
    plate: Plate.hammered,
    accent: Color(0xFFFFB86B),
    knob: _cream,
    toggles: true,
  ),
};

/// Por código de efecto (ver kFxTypes). Los dobles usan la misma cara que el simple.
final Map<String, FxLook> kFxLooks = () {
  final all = {
    ..._reverbs, ..._delays, ..._modulation, ..._combos, ..._eqs, ..._dynamics, ..._color, //
  };
  return {
    ...all,
    for (final (code, like) in const [
      ('GEQ2', 'GEQ'), ('TEQ2', 'TEQ'), ('DES2', 'DES'), ('P1A2', 'P1A'), ('PQ5S', 'PQ5'), //
      ('CMB2', 'CMB'), ('FAC1M', 'FAC'), ('FAC2', 'FAC'), ('LEC2', 'LEC'), ('ULC2', 'ULC'), //
      ('ENH2', 'ENH'), ('EXC2', 'EXC'), ('AMP2', 'AMP'), ('DRV2', 'DRV'), ('PIT2', 'PIT'), //
    ])
      code: all[like]!,
  };
}();

/// Lo que haya adentro toma las perillas y los colores de esta cara.
class FxTheme extends InheritedWidget {
  const FxTheme({super.key, required this.look, required super.child});
  final FxLook look;

  static FxLook? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FxTheme>()?.look;

  @override
  bool updateShouldNotify(FxTheme old) => old.look != look;
}
