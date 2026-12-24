import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../skin/skin.dart';
import '../x18/strip_ids.dart';

/// Editar una capa: nombre, color, qué tiras tiene y en qué orden.
class LayerEditor extends StatefulWidget {
  const LayerEditor({super.key, required this.state, required this.layerId});
  final AppState state;
  final String layerId;

  @override
  State<LayerEditor> createState() => _LayerEditorState();
}

class _LayerEditorState extends State<LayerEditor> {
  late final TextEditingController _name = TextEditingController(
      text: widget.state.config.layers.firstWhere((l) => l.id == widget.layerId).name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final found = s.config.layers.where((l) => l.id == widget.layerId);
        if (found.isEmpty) return const Scaffold();
        final layer = found.first;
        return Scaffold(
          appBar: AppBar(
            title: Text(t('Editar capa', 'Edit layer')),
            actions: [
              IconButton(
                tooltip: t('Borrar capa', 'Delete layer'),
                icon: const Icon(Icons.delete_outline),
                onPressed: s.config.layers.length <= 1
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        s.removeLayer(layer.id);
                      },
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _addStrips(context),
            icon: const Icon(Icons.add),
            label: Text(t('Tiras', 'Strips')),
          ),
          body: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList.list(
                  children: [
                    TextField(
                      controller: _name,
                      decoration: InputDecoration(
                          labelText: t('Nombre', 'Name'), border: OutlineInputBorder()),
                      onChanged: (v) => s.updateLayer(layer.copyWith(name: v)),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (var c = 1; c <= 7; c++)
                          GestureDetector(
                            onTap: () => s.updateLayer(layer.copyWith(color: c)),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Skin.x18Color(c),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: layer.color == c ? Colors.white : Colors.black,
                                    width: 3),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(t('Al entrar a esta capa, elegir la mezcla:', 'When opening this layer, select mix:')),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in [-1, for (final o in s.mixOptions) o.mix])
                          ChoiceChip(
                            label: Text(m < 0 ? t('La que esté', 'Keep current') : s.mixName(m)),
                            selected: layer.mix == m,
                            onSelected: (_) => s.updateLayer(layer.copyWith(mix: m)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(t('Tiras a la vista en esta capa:', 'Strips on screen in this layer:')),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final n in const [0, 4, 6, 8, 10, 12, 14, 16, 18, 20])
                          ChoiceChip(
                            label: Text(n == 0 ? t('Como las demás', 'Same as others') : '$n'),
                            selected: layer.count == n,
                            onSelected: (_) => s.updateLayer(layer.copyWith(count: n)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(t('Arrastrá de la manija para ordenar.', 'Drag the handle to reorder.')),
                  ],
                ),
              ),
              SliverReorderableList(
                itemCount: layer.strips.length,
                onReorderItem: (from, to) {
                  final list = [...layer.strips];
                  list.insert(to, list.removeAt(from));
                  s.updateLayer(layer.copyWith(strips: list));
                },
                itemBuilder: (context, i) {
                  final id = layer.strips[i];
                  return Material(
                    key: ValueKey('$i-$id'),
                    child: ListTile(
                      leading: ReorderableDragStartListener(
                          index: i, child: const Icon(Icons.drag_handle)),
                      title: Row(
                        children: [
                          if (id != kBlank) ...[
                            Container(
                                width: 6, height: 22, color: Skin.x18Color(s.stripColor(id))),
                            const SizedBox(width: 10),
                          ],
                          Expanded(child: Text(_label(s, id))),
                        ],
                      ),
                      trailing: IconButton(
                        tooltip: t('Quitar tira', 'Remove strip'),
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => s.updateLayer(
                            layer.copyWith(strips: [...layer.strips]..removeAt(i))),
                      ),
                    ),
                  );
                },
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 96)),
            ],
          ),
        );
      },
    );
  }

  static String _label(AppState s, String id) {
    if (id == kBlank) return t('Espacio vacío', 'Empty slot');
    final name = s.stripName(id);
    if (isGroup(id)) return t('$name (subgrupo)', '$name (subgroup)');
    final plain = AppState.defaultStripName(id);
    return name == plain ? name : '$plain · $name';
  }

  void _addStrips(BuildContext context) {
    final s = widget.state;
    final sections = {
      t('Canales', 'Channels'): present(kMicChannels),
      t('Subgrupos', 'Subgroups'): [for (final g in s.config.groups) groupStrip(g.id)],
      t('Aux y retornos de FX', 'Aux & FX returns'): ['aux', 'rtn1', 'rtn2', 'rtn3', 'rtn4'],
      t('Salidas', 'Buses'): [...present(kBuses), ...kFxSends, 'lr'],
      'DCA': kDcas,
    };
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final layer = s.config.layers.firstWhere((l) => l.id == widget.layerId);
          void set(List<String> strips) => s.updateLayer(layer.copyWith(strips: strips));
          return SafeArea(
            child: ConstrainedBox(
              constraints:
                  BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(16),
                children: [
                  for (final e in sections.entries) ...[
                    Text(e.key, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final id in e.value)
                          FilterChip(
                            label: Text(_label(s, id).replaceAll(t(' (subgrupo)', ' (subgroup)'), '')),
                            selected: layer.strips.contains(id),
                            onSelected: (on) => set(on
                                ? [...layer.strips, id]
                                : layer.strips.where((x) => x != id).toList()),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  OutlinedButton(
                    onPressed: () => set([...layer.strips, kBlank]),
                    child: Text(t('Agregar un espacio vacío', 'Add an empty slot')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
