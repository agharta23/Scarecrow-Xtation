import '../logic/lang.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/shortcuts.dart';
import '../skin/skin.dart';
import '../x18/fx.dart';
import '../x18/strip_ids.dart';
import 'detail_screen.dart';
import 'fx_screen.dart';
import 'param_controls.dart';
import 'strip_editor.dart';

/// Barra de botones rápidos, siempre a la vista debajo de los faders.
class ShortcutBar extends StatelessWidget {
  const ShortcutBar({super.key, required this.state, this.taps = true});
  final AppState state;

  /// En la tablet el TAP va en la columna de teclas, no acá.
  final bool taps;

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final s in state.config.shortcuts)
        if (taps || s.kind != ShortcutKind.tap) s,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        // Botones de ~110 px.
        const gap = 6.0;
        // Si sobran columnas, se agrandan los botones para llenar el ancho.
        final columns = math.min((box.maxWidth / 110).floor(), shown.length).clamp(1, 12);
        final unit = ((box.maxWidth - gap * (columns - 1)) / columns).floorToDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final s in shown)
              SizedBox(
                width: unit,
                height: 48,
                child: s.kind == ShortcutKind.tap
                    ? TapButton(key: ValueKey(s.id), state: state, shortcut: s)
                    : _ActionButton(state: state, shortcut: s),
              ),
          ],
        );
      },
    );
  }
}

class TapButton extends StatefulWidget {
  const TapButton({super.key, required this.state, required this.shortcut});
  final AppState state;
  final Shortcut shortcut;

  @override
  State<TapButton> createState() => _TapButtonState();
}

class _TapButtonState extends State<TapButton> {
  /// La luz del botón titila al tempo marcado. Con un reloj y no con una animación:
  /// una animación obliga a redibujar toda la pantalla 60 veces por segundo.
  Timer? _beat;
  Duration? _period;
  final ValueNotifier<bool> _light = ValueNotifier(false);

  void _blink(bool on) {
    _light.value = on;
    _beat = Timer(_period! * (on ? 0.25 : 0.75), () => _blink(!on));
  }

  void _syncBeat(double? beatMs) {
    if (beatMs == null) {
      _beat?.cancel();
      _period = null;
      return;
    }
    // Nunca más de ~3 destellos por segundo.
    var ms = beatMs;
    while (ms < 333) {
      ms *= 2;
    }
    final period = Duration(milliseconds: ms.round());
    if (_period == period) return;
    _period = period;
    _beat?.cancel();
    // Fuera del armado de la pantalla, que es desde donde se llama.
    _beat = Timer(Duration.zero, () => _blink(true));
  }

  @override
  void dispose() {
    _beat?.cancel();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.shortcut;
    final ms = widget.state.delayMs(s.number);
    final beatMs = ms == null ? null : ms / s.note.factor;
    _syncBeat(beatMs);
    final String detail;
    if (beatMs != null) {
      detail = '${(60000 / beatMs).round()} bpm\n${ms!.round()} ms';
    } else if (widget.state.fxType(s.number) != null) {
      detail = t('FX ${s.target}: no es delay', 'FX ${s.target}: not a delay');
    } else {
      detail = '…';
    }
    return ConsoleKey(
      lit: ms != null,
      color: s.color == 0 ? null : Skin.x18Color(s.color),
      onDown: (at) => widget.state.tap(s, nowMs: at.inMilliseconds),
      onLongPress: () => showTapOptions(context, widget.state, s.id),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder(
                  valueListenable: _light,
                  builder: (_, on, __) => Led(color: Colors.white, on: ms != null && on, size: 9),
                ),
                const SizedBox(width: 7),
                Text(s.label.isEmpty ? 'TAP ${s.note.label}' : s.label, style: const TextStyle(fontSize: 16, height: 1.15)),
              ],
            ),
            Text(detail,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(fontFamily: 'ShareTechMono', fontSize: 13, height: 1.15)),
          ],
        ),
      ),
    );
  }
}

/// Elegir en qué FX está el delay y la figura musical.
Future<void> showTapOptions(BuildContext context, AppState state, String id) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final i = state.config.shortcuts.indexWhere((x) => x.id == id);
        if (i < 0) return const SizedBox.shrink();
        final s = state.config.shortcuts[i];
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t('¿En qué FX está el delay?', 'Which FX slot has the delay?')),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var n = 1; n <= kFxSlots; n++)
                      ChoiceChip(
                        label: Text(state.isDelay(n) ? 'FX $n · delay' : 'FX $n'),
                        selected: s.number == n,
                        onSelected: (_) => state.updateShortcut(s.copyWith(target: '$n')),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(t('Nombre y color', 'Name & color')),
                const SizedBox(height: 8),
                _NameAndColor(state: state, shortcut: s),
                const SizedBox(height: 16),
                Text(t('Figura (1/4 = una repetición por toque)', 'Note value (1/4 = one repeat per tap)')),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final n in NoteValue.values)
                      ChoiceChip(
                        label: Text(n.label),
                        selected: s.note == n,
                        onSelected: (_) => state.updateShortcut(s.copyWith(note: n)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Nombre y color propios de un botón.
class _NameAndColor extends StatelessWidget {
  const _NameAndColor({required this.state, required this.shortcut});
  final AppState state;
  final Shortcut shortcut;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.edit, size: 18),
            label: Text(shortcut.label.isEmpty ? t('Nombre automático', 'Automatic name') : shortcut.label),
            onPressed: () async {
              final name = await askText(
                  context, t('Nombre del botón', 'Button name'), t('Vacío = automático', 'Empty = automatic'), initial: shortcut.label);
              if (name != null) state.updateShortcut(shortcut.copyWith(label: name.trim()));
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ColorRow(
              selected: shortcut.color,
              onPick: (c) => state
                  .updateShortcut(shortcut.copyWith(color: c == shortcut.color ? 0 : c)),
            ),
          ),
        ],
      );
}

/// Editar un botón cualquiera (los TAP tienen además sus opciones).
Future<void> showShortcutOptions(BuildContext context, AppState state, String id) {
  final found = state.config.shortcuts.where((x) => x.id == id);
  if (found.isEmpty) return Future.value();
  if (found.first.kind == ShortcutKind.tap) return showTapOptions(context, state, id);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => ListenableBuilder(
      listenable: state,
      builder: (_, __) {
        final i = state.config.shortcuts.indexWhere((x) => x.id == id);
        if (i < 0) return const SizedBox.shrink();
        final s = state.config.shortcuts[i];
        void move(int step) {
          final list = [...state.config.shortcuts];
          final to = (i + step).clamp(0, list.length - 1);
          list.insert(to, list.removeAt(i));
          state.setShortcuts(list);
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t('Botón: ${state.shortcutLabel(s)}', 'Button: ${state.shortcutLabel(s)}')),
                const SizedBox(height: 12),
                _NameAndColor(state: state, shortcut: s),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                        onPressed: i == 0 ? null : () => move(-1),
                        icon: const Icon(Icons.chevron_left),
                        label: Text(t('Mover', 'Move'))),
                    OutlinedButton.icon(
                        onPressed:
                            i == state.config.shortcuts.length - 1 ? null : () => move(1),
                        icon: const Icon(Icons.chevron_right),
                        label: Text(t('Mover', 'Move'))),
                    OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(sheet).pop();
                          state.setShortcuts(
                              state.config.shortcuts.where((x) => x.id != id).toList());
                        },
                        icon: const Icon(Icons.delete_outline),
                        label: Text(t('Quitar', 'Remove'))),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Elegir qué botón agregar.
void addShortcut(BuildContext context, AppState state) {
  Map<String, String> mutes(Iterable<String> ids) =>
      {for (final id in ids) stripBase(id): state.stripName(id)};
  final slots = [for (var n = 1; n <= kFxSlots; n++) n];
  final sections = <(String, ShortcutKind, Map<String, String>)>[
    ('TAP delay', ShortcutKind.tap, {for (final n in slots) '$n': 'FX $n'}),
    (
      t('Mute de un subgrupo', 'Subgroup mute'),
      ShortcutKind.subgroupMute,
      {for (final g in state.config.groups) g.id: g.name}
    ),
    (t('Mute de un canal', 'Channel mute'), ShortcutKind.mute, mutes([...present(kMicChannels), 'aux'])),
    (t('Mute de un efecto', 'Effect mute'), ShortcutKind.mute, mutes(kInputs.where((i) => i.startsWith('rtn')))),
    (t('Mute de una salida o DCA', 'Output or DCA mute'), ShortcutKind.mute, mutes(['lr', ...present(kBuses), ...kDcas])),
    (t('Grupo de mute', 'Mute group'), ShortcutKind.muteGroup, {for (var n = 1; n <= 4; n++) '$n': t('Grupo $n', 'Group $n')}),
    (
      t('Abrir un efecto', 'Open an effect'),
      ShortcutKind.effects,
      {for (final n in slots) '$n': 'FX $n · ${state.fxEffect(n)?.name ?? '…'}'}
    ),
    (
      t('Abrir un canal (EQ, compresor…)', 'Open a channel (EQ, comp…)'),
      ShortcutKind.channel,
      {for (final id in [...present(kMicChannels), 'aux', ...present(kBuses), 'lr']) id: state.stripName(id)}
    ),
    (
      t('Ir a una mezcla', 'Go to a mix'),
      ShortcutKind.bus,
      {for (final o in state.mixOptions) '${o.mix}': state.mixName(o.mix)}
    ),
    (t('Ir a una capa', 'Go to a layer'), ShortcutKind.layer, {for (final l in state.config.layers) l.id: l.name}),
    (t('Quitar todos los solos', 'Clear all solos'), ShortcutKind.soloOff, {'': t('Agregar', 'Add')}),
    (t('Ajuste fino', 'Fine adjust'), ShortcutKind.fine, {'': t('Agregar', 'Add')}),
    (
      t('Cargar una disposición guardada', 'Load a saved preset'),
      ShortcutKind.setup,
      {for (final n in state.setupNames) n: n}
    ),
  ];
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (title, kind, options) in sections)
              if (options.isNotEmpty)
                ExpansionTile(
                  title: Text(title),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in options.entries)
                          ActionChip(
                            label: Text(e.value),
                            onPressed: () {
                              final list = state.config.shortcuts;
                              var n = 1;
                              while (list.any((s) => s.id == 's$n')) {
                                n++;
                              }
                              Navigator.of(sheet).pop();
                              state.setShortcuts(
                                  [...list, Shortcut(id: 's$n', kind: kind, target: e.key)]);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
          ],
        ),
      ),
    ),
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.state, required this.shortcut});
  final AppState state;
  final Shortcut shortcut;

  @override
  Widget build(BuildContext context) {
    final s = shortcut;
    void open(Widget screen) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    final muted = switch (s.kind) {
      ShortcutKind.mute || ShortcutKind.muteGroup => state.isMuted(s),
      ShortcutKind.subgroupMute => state.groupMuted(groupStrip(s.target)),
      _ => null,
    };
    final (String detail, bool lit, Color color, VoidCallback onTap) = switch (s.kind) {
      ShortcutKind.mute || ShortcutKind.muteGroup || ShortcutKind.subgroupMute => (
          muted == null
              ? '…'
              : muted
                  ? 'MUTE'
                  : (s.kind == ShortcutKind.muteGroup ? t('Libre', 'Off') : t('Sonando', 'Unmuted')),
          muted == true,
          Skin.red,
          s.kind == ShortcutKind.subgroupMute
              ? () => state.toggleGroupMute(groupStrip(s.target))
              : () => state.toggleMute(s),
        ),
      ShortcutKind.bus =>
        (t('Mezcla', 'Mix'), state.mix == s.number, Skin.amber, () => state.tapMix(s.number)),
      ShortcutKind.layer =>
        (t('Capa', 'Layer'), state.layer.id == s.target, Skin.amber, () => state.selectLayer(s.target)),
      ShortcutKind.effects =>
        ('FX ${s.target}', false, Skin.amber, () => open(FxScreen(state: state, slot: s.number))),
      ShortcutKind.channel =>
        (t('Abrir', 'Open'), false, Skin.amber, () => open(DetailScreen(state: state, id: s.target))),
      ShortcutKind.soloOff => (
          state.anySolo ? t('Hay solos puestos', 'Solos are on') : t('Ninguno', 'None'),
          state.anySolo,
          const Color(0xFFFFD640),
          state.clearSolos
        ),
      ShortcutKind.fine => (t('Faders lentos', 'Slow faders'), state.fine, Skin.green, state.toggleFine),
      ShortcutKind.setup => (t('Disposición', 'Preset'), false, Skin.amber, () => state.loadSetup(s.target)),
      ShortcutKind.tap => ('', false, Skin.amber, () {}),
    };
    return ConsoleKey(
      lit: lit,
      color: s.color == 0 ? color : Skin.x18Color(s.color),
      onTap: onTap,
      onLongPress: () => showShortcutOptions(context, state, s.id),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(state.shortcutLabel(s), style: const TextStyle(fontSize: 16, height: 1.2)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (muted == false && s.kind != ShortcutKind.muteGroup) ...[
                  const Led(color: Skin.green, on: true, size: 6),
                  const SizedBox(width: 6),
                ],
                Text(detail,
                    style:
                        const TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w500)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
