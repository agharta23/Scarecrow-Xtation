import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../skin/skin.dart';
import '../x18/strip_ids.dart';

/// Nombre, color y subgrupos de una tira: se abre dejando apretado su nombre.
Future<void> showStripEditor(BuildContext context, AppState state, String id) => showDialog<void>(
  context: context,
  builder: (_) => _StripEditor(state: state, id: id),
);

/// Los 7 colores de cinta, en una fila.
class ColorRow extends StatelessWidget {
  const ColorRow({super.key, required this.selected, required this.onPick});
  final int? selected;
  final ValueChanged<int>? onPick;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var c = 1; c <= 7; c++)
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPick == null ? null : () => onPick!(c),
            child: Container(
              height: 42,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: Skin.x18Color(c),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: selected == c ? Colors.white : Colors.black,
                  width: selected == c ? 4 : 2,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _StripEditor extends StatefulWidget {
  const _StripEditor({required this.state, required this.id});
  final AppState state;
  final String id;

  @override
  State<_StripEditor> createState() => _StripEditorState();
}

class _StripEditorState extends State<_StripEditor> {
  AppState get s => widget.state;
  String get id => widget.id;

  /// Los subgrupos se arman en el maestro.
  bool get _locked => s.devices.locked;

  late final bool _known = isGroup(id) || s.params.text(nameAddress(id)) != null;
  late final TextEditingController _name = TextEditingController(
    text: isGroup(id) ? s.stripName(id) : s.params.text(nameAddress(id)) ?? '',
  );
  late int _color;
  late final int _before;

  @override
  void initState() {
    super.initState();
    _color = _before = s.stripColor(id);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    s.editStrip(id, name: _name.text, color: _color == _before ? null : _color);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) => AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      title: Text(isGroup(id) ? t('Subgrupo', 'Subgroup') : t('${AppState.defaultStripName(id)} · nombre y color', '${AppState.defaultStripName(id)} · name & color')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              TextField(
                controller: _name,
                enabled: _known && !(isGroup(id) && _locked),
                maxLength: isGroup(id) ? 16 : 12,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: _known ? t('Nombre', 'Name') : t('Esperando a la consola…', 'Waiting for the mixer…'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _done(),
              ),
              ColorRow(
                selected: _color,
                onPick: isGroup(id) && _locked ? null : (c) => setState(() => _color = c),
              ),
              if (_locked)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(t('Los subgrupos se cambian en ${s.devices.lockedBy}, que es el MAESTRO.', 'Subgroups are edited on ${s.devices.lockedBy}, the MASTER.')),
                ),
              if (isInput(id)) ...[
                const SizedBox(height: 14),
                Text(t('Subgrupo (uno solo)', 'Subgroup (one only)')),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final g in s.config.groups)
                      FilterChip(
                        label: Text(g.name),
                        selected: g.channels.contains(id),
                        onSelected: _locked ? null : (_) => s.toggleGroupMember(g.id, id),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('Cancelar', 'Cancel'))),
        FilledButton(onPressed: _done, child: Text(t('Listo', 'Done'))),
      ],
    ),
  );
}
