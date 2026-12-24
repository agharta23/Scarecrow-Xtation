import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/ui_config.dart';
import '../x18/strip_ids.dart';
import 'devices_screen.dart';
import 'strip_editor.dart';

/// Editar grupos: nombre y qué canales maneja cada fader.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key, required this.state});
  final AppState state;

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  static const int maxGroups = 24;

  late List<Group> _groups = widget.state.config.groups.map((g) => g.copyWith()).toList();

  void _add() {
    var n = 1;
    while (_groups.any((g) => g.id == 'g$n')) {
      n++;
    }
    setState(() => _groups = [..._groups, Group(id: 'g$n', name: t('Subgrupo $n', 'Subgroup $n'), channels: [])]);
  }

  void _save() {
    widget.state.setGroups(_groups);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.state.devices;
    if (d.locked) {
      return Scaffold(
        appBar: AppBar(title: Text(t('Subgrupos', 'Subgroups'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t('Los subgrupos se arman en ${d.lockedBy}, que es el MAESTRO.\nAcá llegan solos.', 'Subgroups are edited on ${d.lockedBy}, the MASTER.\nThey show up here automatically.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(builder: (_) => DevicesScreen(state: widget.state)),
                  ),
                  child: Text(t('Aparatos y maestro', 'Devices & master')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(t('Subgrupos', 'Subgroups')),
        actions: [TextButton(onPressed: _save, child: Text(t('Guardar', 'Save')))],
      ),
      floatingActionButton: _groups.length >= maxGroups
          ? null
          : FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: Text(t('Subgrupo', 'Subgroup')),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          for (final g in _groups)
            Card(
              key: ValueKey(g.id),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: g.name,
                            decoration: InputDecoration(labelText: t('Nombre', 'Name')),
                            onChanged: (v) => g.name = v,
                          ),
                        ),
                        IconButton(
                          tooltip: t('Borrar subgrupo', 'Delete subgroup'),
                          icon: const Icon(Icons.delete_outline),
                          onPressed: _groups.length <= 1
                              ? null
                              : () => setState(() => _groups = _groups.where((x) => x != g).toList()),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ColorRow(
                      selected: g.color,
                      // Tocar el elegido lo suelta: vuelve a usar el del primer canal.
                      onPick: (c) => setState(() => g.color = g.color == c ? 0 : c),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final ch in present(kInputs))
                          FilterChip(
                            label: Text(
                              isMic(ch)
                                  ? '${int.parse(ch)} ${widget.state.stripName(ch)}'
                                  : widget.state.stripName(ch),
                            ),
                            selected: g.channels.contains(ch),
                            onSelected: (on) => setState(() {
                              // Cada canal va en un solo subgrupo: sale del que estaba.
                              for (final x in _groups) {
                                x.channels = x.channels.where((c) => c != ch).toList();
                              }
                              if (on) g.channels = AppState.withChannel(g.channels, ch);
                            }),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
