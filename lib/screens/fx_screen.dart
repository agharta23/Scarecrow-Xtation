import '../logic/lang.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/shortcuts.dart';
import '../skin/skin.dart';
import '../x18/fx.dart';
import '../x18/fx_types.dart';
import 'fx_face.dart';
import 'param_controls.dart';
import 'shortcut_bar.dart';
import 'strip_editor.dart';
import 'strip_view.dart';

/// Panel de los 4 efectos: cuál está puesto, cambiarlo, todos sus parámetros y sus presets.
class FxScreen extends StatefulWidget {
  const FxScreen({super.key, required this.state, this.slot = 1, this.embedded = false});

  /// Adentro de la pantalla de PC: sin VOLVER ni las tiras, que ya están abajo.
  final bool embedded;
  final AppState state;
  final int slot;

  @override
  State<FxScreen> createState() => _FxScreenState();
}

class _FxScreenState extends State<FxScreen> {
  late int _slot = widget.slot;

  /// En los efectos dobles, cuál de los dos se está viendo.
  bool _second = false;

  AppState get s => widget.state;

  @override
  void didUpdateWidget(FxScreen old) {
    super.didUpdateWidget(old);
    if (old.slot == widget.slot) return;
    _slot = widget.slot;
    _second = false;
  }

  Widget _embedded() => ListenableBuilder(
        listenable: s,
        builder: (context, _) => Column(
          children: [
            _header(true),
            const SizedBox(height: 3),
            Expanded(
              child: MetalPanel(
                radius: 5,
                padding: const EdgeInsets.all(5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _effectBar(true),
                    const SizedBox(height: 6),
                    Expanded(child: _params()),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => widget.embedded ? _embedded() : Scaffold(
        backgroundColor: Skin.black,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: s,
            builder: (context, _) => LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 700;
                return Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    children: [
                      _header(wide),
                      const SizedBox(height: 3),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (wide) ...[
                              for (final id in ['fxs$_slot', 'rtn$_slot'])
                                SizedBox(
                                  width: 88,
                                  child: Column(
                                    children: [
                                      Expanded(
                                        child: StripView(
                                          key: ValueKey(id),
                                          state: s,
                                          id: id,
                                          compact: true,
                                          onHold: () => showStripEditor(context, s, id),
                                        ),
                                      ),
                                      // El retorno sigue a la mezcla elegida, como todo fader.
                                      SizedBox(
                                        height: 20,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            id.startsWith('rtn')
                                                ? t('VUELVE A ${s.mixName(s.mix)}', 'RETURN TO ${s.mixName(s.mix)}')
                                                : t('ENVÍO TOTAL', 'SEND MASTER'),
                                            style: Skin.label.copyWith(fontSize: 11),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(width: 2),
                            ],
                            Expanded(
                              child: MetalPanel(
                                radius: 5,
                                padding: const EdgeInsets.all(5),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    _effectBar(wide),
                                    const SizedBox(height: 8),
                                    Expanded(child: _params()),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );

  Widget _pad(Widget child, {double? width, int flex = 1}) {
    final padded =
        Padding(padding: const EdgeInsets.symmetric(horizontal: 1.5), child: child);
    return width == null
        ? Expanded(flex: flex, child: padded)
        : SizedBox(width: width, child: padded);
  }

  /// Los 4 efectos, con el nombre del que tiene puesto cada uno.
  Widget _header(bool wide) => MetalPanel(
        radius: 5,
        padding: const EdgeInsets.all(4),
        child: SizedBox(
          height: widget.embedded ? 40 : 48,
          child: Row(
            children: [
              if (!widget.embedded) _pad(
                ConsoleKey(
                  lit: false,
                  onTap: () => Navigator.of(context).pop(),
                  child: const Icon(Icons.arrow_back, size: 20),
                ),
                width: 46,
              ),
              for (var n = 1; n <= kFxSlots; n++)
                _pad(ConsoleKey(
                  lit: n == _slot,
                  color: Skin.x18Color(4),
                  onTap: () => setState(() {
                    _slot = n;
                    _second = false;
                  }),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('FX $n', style: const TextStyle(fontSize: 12, height: 1.1)),
                        Text(_name(n), style: const TextStyle(fontSize: 16, height: 1.2)),
                      ],
                    ),
                  ),
                )),
              if (wide)
                _pad(
                    FineKey(state: s),
                    width: 62),
            ],
          ),
        ),
      );

  String _name(int slot) {
    final type = s.fxType(slot);
    if (type == null) return '…';
    return s.fxEffect(slot)?.name ?? t('Efecto $type', 'Effect $type');
  }

  Widget _effectBar(bool wide) {
    final fx = s.fxEffect(_slot);
    final tap = fx?.timeIndex == null
        ? null
        : s.config.shortcuts.firstWhere(
            (x) => x.kind == ShortcutKind.tap && x.number == _slot,
            orElse: () => Shortcut(id: 'fx$_slot', kind: ShortcutKind.tap, target: '$_slot'),
          );
    final change = ConsoleKey(
      lit: true,
      onTap: s.fxType(_slot) == null ? null : _pickEffect,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_name(_slot).toUpperCase(), style: const TextStyle(fontSize: 17)),
            const SizedBox(width: 10),
            Text(t('CAMBIAR', 'CHANGE'), style: TextStyle(fontSize: 11)),
            const Icon(Icons.expand_more, size: 18),
          ],
        ),
      ),
    );
    final others = [
      if (fx?.dual == true)
        for (final second in [false, true])
          _pad(
              ConsoleKey(
                lit: _second == second,
                color: Skin.amber,
                onTap: () => setState(() => _second = second),
                child: Text(fx!.code == 'FAC1M'
                    ? (second ? 'SIDE' : 'MID')
                    : (second ? 'B' : 'A')),
              ),
              width: 52),
      if (tap != null) _pad(TapButton(key: ValueKey(tap.id), state: s, shortcut: tap), flex: 2),
      _pad(
          ConsoleKey(
            lit: s.mix == 6 + _slot,
            color: Skin.x18Color(4),
            onTap: () {
              s.selectMix(6 + _slot);
              if (!widget.embedded) Navigator.of(context).pop();
            },
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('ENVÍOS', 'SENDS'))),
          ),
          flex: 2),
      _pad(
          ConsoleKey(
            lit: false,
            onTap: fx == null ? null : _presets,
            child: const FittedBox(fit: BoxFit.scaleDown, child: Text('PRESETS')),
          ),
          flex: 2),
    ];
    if (!wide) {
      return Column(
        children: [
          SizedBox(height: 44, child: Row(children: [_pad(change)])),
          const SizedBox(height: 4),
          SizedBox(height: 44, child: Row(children: others)),
        ],
      );
    }
    return SizedBox(height: 44, child: Row(children: [_pad(change, flex: 5), ...others]));
  }

  // ---------- parámetros ----------

  Widget _params() {
    final fx = s.fxEffect(_slot);
    if (fx == null) {
      return Center(
        child: Text(
          s.fxType(_slot) == null
              ? t('Esperando a la consola…', 'Waiting for the mixer…')
              : t('No conozco este efecto. Podés cambiarlo por otro.', 'Unknown effect. You can change it to another one.'),
          style: Skin.label.copyWith(fontSize: 16, color: Skin.panelDim),
        ),
      );
    }
    final half = fx.params.length ~/ 2;
    final from = fx.dual && _second ? half : 0;
    return FxFace(
        key: ValueKey((_slot, fx.code, _second)),
        state: s,
        fx: fx,
        slot: _slot,
        from: from,
        to: fx.dual ? from + half : fx.params.length);
  }

  // ---------- cambiar de efecto ----------

  Future<void> _pickEffect() async {
    final slot = _slot;
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF17161B),
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.88,
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final c in FxCategory.values) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 6),
                  child: Text(c.label, style: Skin.label.copyWith(fontSize: 14, color: Skin.dim)),
                ),
                LayoutBuilder(
                  builder: (_, box) {
                    final columns = math.max(2, (box.maxWidth / 165).floor());
                    return Wrap(
                      children: [
                        for (final (i, f) in kFxTypes.indexed)
                          if (f.category == c)
                            Container(
                              width: (box.maxWidth / columns).floorToDouble(),
                              height: 48,
                              padding: const EdgeInsets.all(2),
                              child: ConsoleKey(
                                lit: s.fxType(slot) == i,
                                color: Skin.x18Color(4),
                                onTap: () => Navigator.of(sheet).pop(i),
                                child: FittedBox(fit: BoxFit.scaleDown, child: Text(f.name)),
                              ),
                            ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (picked == null || picked == s.fxType(slot) || !mounted) return;
    final ok = await askYes(
      context,
      t('¿Poner ${kFxTypes[picked].name} en el FX $slot?', 'Load ${kFxTypes[picked].name} into FX $slot?'),
      t('Reemplaza a ${_name(slot)}. El nuevo arranca con los valores de fábrica, y los ajustes '
          'actuales se pierden si no los guardaste en PRESETS.', 'It replaces ${_name(slot)}. The new one starts with default values, and the current '
          'settings are lost unless you saved them in PRESETS.'),
      t('Cambiar', 'Change'),
    );
    if (!ok || !mounted) return;
    setState(() => _second = false);
    s.setFxType(slot, picked);
  }

  // ---------- presets del usuario ----------

  void _presets() {
    final slot = _slot;
    final fx = s.fxEffect(slot)!;
    void say(String text, {Map<String, Object>? undo}) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(text),
        action: undo == null || undo.isEmpty
            ? null
            : SnackBarAction(
                label: t('Deshacer', 'Undo'),
                onPressed: () {
                  if (s.fxEffect(slot) == fx) s.restore(undo);
                }),
      ));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => ListenableBuilder(
        listenable: s,
        builder: (sheet, _) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(16),
              children: [
                Text(t('Presets de ${fx.name}', '${fx.name} presets')),
                ListTile(
                  leading: const Icon(Icons.save_outlined),
                  title: Text(t('Guardar lo que está sonando', 'Save current settings')),
                  onTap: () async {
                    Navigator.of(sheet).pop();
                    final name =
                        (await askText(context, t('Guardar preset', 'Save preset'), t('Ej.: Hall para voces', 'E.g. Vocal hall')))?.trim();
                    if (name == null || name.isEmpty || !mounted) return;
                    final ok = s.fxEffect(slot) == fx && s.saveFxPreset(name, slot);
                    say(ok
                        ? t('Guardado: $name', 'Saved: $name')
                        : t('No se pudo guardar. Probá con otro nombre, o esperá a que carguen los valores.', 'Couldn\'t save. Try another name, or wait for the values to load.'));
                  },
                ),
                for (final n in s.fxPresetNames(fx.code))
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: Text(n),
                    onTap: () {
                      Navigator.of(sheet).pop();
                      say(n, undo: s.loadFxPreset(n, slot));
                    },
                    trailing: IconButton(
                      tooltip: t('Borrar preset', 'Delete preset'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (await askYes(sheet, t('¿Borrar "$n"?', 'Delete "$n"?'), t('No se puede deshacer.', 'This can\'t be undone.'), t('Borrar', 'Delete'))) {
                          s.deleteFxPreset(n);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
