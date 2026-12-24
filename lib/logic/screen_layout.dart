import 'lang.dart';
import 'dart:math' as math;

/// Qué puede ir en un bloque de la pantalla principal.
enum BlockKind {
  mixer('MIXER', 'Los faders de la capa elegida.', removable: false),
  keys('TECLAS', 'Todas las teclas juntas: mezclas, capas, FINO, TAP…'),
  eq('EQ GRANDE', 'El EQ del último canal que tocaste, para moverlo con el dedo.'),
  rta('ESPECTRO', 'Lo que suena en el último canal que tocaste.'),
  shortcuts('BOTONES', 'La fila de botones de atajo.', minH: 1),
  dyn('PUERTA Y COMP', 'La puerta y el compresor del último canal que tocaste, en grande.'),
  tap('TAP GRANDE', 'Un botón TAP enorme para marcar el tempo del delay.', minH: 1),
  // Las TECLAS sueltas (el autor, 2026-12-21: "que se pueda poner todo en cualquier lado").
  mixes('MEZCLAS', 'Las teclas de las mezclas: LR, Mix 1-6, envíos a efectos y GAIN.', minH: 1),
  layers('CAPAS', 'Las teclas de las capas de canales.', minH: 1),
  controls('CONTROLES', 'FINO, MUTE, VER, GRUPOS, EFECTOS y TAP.', minH: 1),
  menu(
    'LOGO Y MENÚ',
    'El espantapájaros y el menú de tres puntos (desde ahí se vuelve a este editor).',
    minH: 1,
  );

  const BlockKind(this._label, this._help, {this.removable = true, this.minH = 2});

  /// Alto mínimo en casillas (la fila de botones es baja).
  final int minH;
  final String _label;
  String get label => term(_label);
  final String _help;
  String get help => term(_help);
  final bool removable;
}

/// Un bloque: en qué casilla empieza y cuántas ocupa.
class Block {
  const Block(this.kind, this.x, this.y, this.w, this.h);
  final BlockKind kind;
  final int x, y, w, h;

  int get right => x + w;
  int get bottom => y + h;

  Block at(int nx, int ny) => Block(kind, nx, ny, w, h);
  Block sized(int nx, int ny, int nw, int nh) => Block(kind, nx, ny, nw, nh);

  bool overlaps(Block o) => x < o.right && o.x < right && y < o.bottom && o.y < bottom;
  bool covers(int cx, int cy) => cx >= x && cx < right && cy >= y && cy < bottom;

  Map<String, dynamic> toJson() => {'k': kind.name, 'x': x, 'y': y, 'w': w, 'h': h};

  static Block? fromJson(Map<String, dynamic> j) {
    final kind = BlockKind.values.asNameMap()[j['k']];
    if (kind == null) return null;
    return Block(kind, j['x'] as int, j['y'] as int, j['w'] as int, j['h'] as int);
  }

  @override
  bool operator ==(Object other) =>
      other is Block && other.kind == kind && other.x == x && other.y == y && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(kind, x, y, w, h);
}

/// La pantalla principal armada con bloques sobre una cuadrícula (como los layouts de
/// Mixing Station, pero con casillas: los bloques quedan siempre alineados).
class ScreenLayout {
  const ScreenLayout(this.cols, this.rows, this.blocks);

  /// Acostada: 24 x 12 casillas. Parada: 12 x 24.
  factory ScreenLayout.empty({required bool wide}) => ScreenLayout(wide ? 24 : 12, wide ? 12 : 24, const []);

  final int cols, rows;
  final List<Block> blocks;

  static const int minSize = 2;

  Block? of(BlockKind k) {
    for (final b in blocks) {
      if (b.kind == k) return b;
    }
    return null;
  }

  /// El menú tiene que quedar en algún lado (TECLAS lo trae; si no, LOGO Y MENÚ): sin él no se vuelve al editor.
  bool canRemove(Block b) =>
      b.kind.removable &&
      !(b.kind == BlockKind.keys && of(BlockKind.menu) == null) &&
      !(b.kind == BlockKind.menu && of(BlockKind.keys) == null);

  bool fits(Block b) =>
      b.x >= 0 &&
      b.y >= 0 &&
      b.right <= cols &&
      b.bottom <= rows &&
      b.w >= minSize &&
      b.h >= b.kind.minH &&
      !blocks.any((o) => o.kind != b.kind && o.overlaps(b));

  ScreenLayout replace(Block b) =>
      ScreenLayout(cols, rows, [for (final o in blocks) o.kind == b.kind ? b : o]);

  ScreenLayout without(BlockKind k) => ScreenLayout(cols, rows, [
    for (final o in blocks)
      if (o.kind != k) o,
  ]);

  /// Casillas sin bloque.
  int get emptyCells {
    var n = 0;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        if (!blocks.any((b) => b.covers(x, y))) n++;
      }
    }
    return n;
  }

  /// Agranda los bloques hasta tapar los huecos (la pantalla no queda con lugar vacío).
  ScreenLayout filled() {
    var list = [...blocks];
    bool free(Block b, int i) =>
        b.x >= 0 &&
        b.y >= 0 &&
        b.right <= cols &&
        b.bottom <= rows &&
        !list.indexed.any((e) => e.$1 != i && e.$2.overlaps(b));
    var changed = true;
    while (changed) {
      changed = false;
      for (var i = 0; i < list.length; i++) {
        final b = list[i];
        for (final grow in [
          b.sized(b.x, b.y, b.w + 1, b.h),
          b.sized(b.x - 1, b.y, b.w + 1, b.h),
          b.sized(b.x, b.y, b.w, b.h + 1),
          b.sized(b.x, b.y - 1, b.w, b.h + 1),
        ]) {
          if (free(grow, i)) {
            list[i] = grow;
            changed = true;
            break;
          }
        }
      }
    }
    return ScreenLayout(cols, rows, list);
  }

  /// Suma un bloque: en el hueco más grande, o partiendo al bloque más grande.
  ScreenLayout add(BlockKind k) {
    if (of(k) != null) return this;
    final hole = _biggestHole();
    if (hole != null) return ScreenLayout(cols, rows, [...blocks, hole._as(k)]);
    final big = blocks.reduce((a, b) => a.w * a.h >= b.w * b.h ? a : b);
    // Se parte por el lado más largo (en casillas que se ven: una casilla es casi cuadrada).
    if (big.w >= big.h) {
      final take = math.max(minSize, big.w ~/ 3);
      if (big.w - take < minSize) return this;
      return replace(
        big.sized(big.x, big.y, big.w - take, big.h),
      )._plus(Block(k, big.right - take, big.y, take, big.h));
    }
    final take = math.max(minSize, big.h ~/ 3);
    if (big.h - take < minSize) return this;
    return replace(
      big.sized(big.x, big.y + take, big.w, big.h - take),
    )._plus(Block(k, big.x, big.y, big.w, take));
  }

  ScreenLayout _plus(Block b) => ScreenLayout(cols, rows, [...blocks, b]);

  Block? _biggestHole() {
    Block? best;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        for (var h = minSize; y + h <= rows; h++) {
          for (var w = minSize; x + w <= cols; w++) {
            final b = Block(BlockKind.eq, x, y, w, h);
            if (blocks.any((o) => o.overlaps(b))) break;
            if (best == null || w * h > best.w * best.h) best = b;
          }
        }
      }
    }
    return best;
  }

  Map<String, dynamic> toJson() => {
    'c': cols,
    'r': rows,
    'b': [for (final b in blocks) b.toJson()],
  };

  static ScreenLayout? fromJson(Object? j) {
    if (j is! Map) return null;
    final blocks = [
      for (final e in j['b'] as List? ?? const [])
        if (Block.fromJson((e as Map).cast<String, dynamic>()) case final b?) b,
    ];
    if (!blocks.any((b) => b.kind == BlockKind.mixer)) return null;
    if (!blocks.any((b) => b.kind == BlockKind.keys || b.kind == BlockKind.menu)) return null;
    return ScreenLayout(j['c'] as int, j['r'] as int, blocks);
  }

  // ---------- diseños listos ----------

  /// Como venía la app (teclas al costado o arriba).
  static ScreenLayout standard({required bool wide, bool panelLeft = false, bool shortcuts = false}) {
    if (wide) {
      final h = shortcuts ? 11 : 12;
      final mixerX = panelLeft ? 5 : 0;
      return ScreenLayout(24, 12, [
        Block(BlockKind.mixer, mixerX, 0, 19, h),
        Block(BlockKind.keys, panelLeft ? 0 : 19, 0, 5, h),
        if (shortcuts) const Block(BlockKind.shortcuts, 0, 11, 24, 1),
      ]);
    }
    return ScreenLayout(12, 24, [
      const Block(BlockKind.keys, 0, 0, 12, 4),
      Block(BlockKind.mixer, 0, 4, 12, shortcuts ? 18 : 20),
      if (shortcuts) const Block(BlockKind.shortcuts, 0, 22, 12, 2),
    ]);
  }

  /// El EQ del canal tocado, grande arriba de los faders.
  static ScreenLayout eqOnTop({required bool wide, bool panelLeft = false}) {
    if (wide) {
      final mixerX = panelLeft ? 5 : 0;
      return ScreenLayout(24, 12, [
        Block(BlockKind.eq, mixerX, 0, 19, 4),
        Block(BlockKind.mixer, mixerX, 4, 19, 8),
        Block(BlockKind.keys, panelLeft ? 0 : 19, 0, 5, 12),
      ]);
    }
    return const ScreenLayout(12, 24, [
      Block(BlockKind.keys, 0, 0, 12, 4),
      Block(BlockKind.eq, 0, 4, 12, 6),
      Block(BlockKind.mixer, 0, 10, 12, 14),
    ]);
  }

  /// EQ y espectro lado a lado, arriba.
  static ScreenLayout eqAndRta({required bool wide, bool panelLeft = false}) {
    if (wide) {
      final mixerX = panelLeft ? 5 : 0;
      return ScreenLayout(24, 12, [
        Block(BlockKind.eq, mixerX, 0, 10, 4),
        Block(BlockKind.rta, mixerX + 10, 0, 9, 4),
        Block(BlockKind.mixer, mixerX, 4, 19, 8),
        Block(BlockKind.keys, panelLeft ? 0 : 19, 0, 5, 12),
      ]);
    }
    return const ScreenLayout(12, 24, [
      Block(BlockKind.keys, 0, 0, 12, 4),
      Block(BlockKind.eq, 0, 4, 6, 5),
      Block(BlockKind.rta, 6, 4, 6, 5),
      Block(BlockKind.mixer, 0, 9, 12, 15),
    ]);
  }
}

extension on Block {
  Block _as(BlockKind k) => Block(k, x, y, w, h);
}
