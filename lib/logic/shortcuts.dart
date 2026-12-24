/// Tipos de botón que se pueden poner en la barra de atajos.
enum ShortcutKind {
  tap,
  mute,
  muteGroup,
  bus,
  layer,
  subgroupMute,
  effects,
  channel,
  soloOff,
  fine,
  setup,
}

/// Figura musical del delay con respecto al toque (negra).
enum NoteValue {
  half('1/2', 2),
  quarter('1/4', 1),
  dottedEighth('1/8.', 0.75),
  eighth('1/8', 0.5),
  eighthTriplet('1/8T', 1 / 3),
  sixteenth('1/16', 0.25);

  const NoteValue(this.label, this.factor);
  final String label;
  final double factor;
}

/// Un botón de la barra de atajos.
///
/// [target] depende del tipo:
/// - tap: número de FX ('1'..'4')
/// - mute: dirección base ('/ch/01', '/rtn/3', '/bus/1', '/dca/1', '/lr')
/// - muteGroup: número de grupo de mute ('1'..'4')
/// - bus: número de mezcla (0 = LR, 1..6 buses, 7..10 envios a FX)
/// - layer: id de la capa
/// - subgroupMute: id del subgrupo de la app
/// - effects: número de FX; channel: id de la tira; setup: nombre de la configuración
class Shortcut {
  const Shortcut({
    required this.id,
    required this.kind,
    required this.target,
    this.note = NoteValue.quarter,
    this.label = '',
    this.color = 0,
  });

  final String id;
  final ShortcutKind kind;
  final String target;
  final NoteValue note;

  /// Nombre puesto por el usuario; vacío = automático.
  final String label;

  /// Color de cinta cuando está prendido; 0 = el de siempre.
  final int color;

  int get number => int.parse(target);

  /// Dirección OSC del encendido/apagado, o null si el botón no silencia nada.
  String? get muteAddress => switch (kind) {
        ShortcutKind.mute => target.startsWith('/dca/') ? '$target/on' : '$target/mix/on',
        ShortcutKind.muteGroup => '/config/mute/$target',
        _ => null,
      };

  Shortcut copyWith({String? target, NoteValue? note, String? label, int? color}) => Shortcut(
      id: id,
      kind: kind,
      target: target ?? this.target,
      note: note ?? this.note,
      label: label ?? this.label,
      color: color ?? this.color);

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'target': target,
        'note': note.name,
        'label': label,
        'color': color,
      };

  static Shortcut fromJson(Map<String, dynamic> j) => Shortcut(
        id: j['id'] as String,
        kind: ShortcutKind.values.byName(j['kind'] as String),
        target: j['target'] as String,
        note: NoteValue.values.byName(j['note'] as String? ?? NoteValue.quarter.name),
        label: j['label'] as String? ?? '',
        color: j['color'] as int? ?? 0,
      );
}

List<Shortcut> defaultShortcuts() =>
    const [Shortcut(id: 's1', kind: ShortcutKind.tap, target: '2')];
