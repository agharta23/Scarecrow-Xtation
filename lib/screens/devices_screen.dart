import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/devices.dart';
import '../skin/skin.dart';
import '../x18/channel_params.dart';
import 'detail_screen.dart';

/// Los aparatos con la app en esta consola: quién es el maestro de los subgrupos y cómo se llama cada uno.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, required this.state});
  final AppState state;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  AppState get s => widget.state;
  Devices get d => s.devices;
  late final _name = TextEditingController(text: d.name);
  bool _busy = false;
  String _said = '';

  @override
  void dispose() {
    // El nombre queda aunque no se toque "listo" en el teclado.
    if (_name.text.trim() != d.name) d.rename(_name.text);
    _name.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _busy = true;
      _said = t('Buscando al maestro…', 'Looking for the master…');
    });
    final said = await d.rescan();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = said;
    });
  }

  Future<void> _setMaster(bool on) async {
    if (!on) return d.quitMaster();
    final other = d.master;
    var own = false;
    if (other != null || d.hasOwn) {
      final pick = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(t('¿Que este sea el MAESTRO?', 'Make this device the MASTER?')),
          content: Text(
            [
              if (other != null)
                t('Ahora el maestro es ${other.name}: va a pasar a recibir los subgrupos de este aparato.', 'The master is now ${other.name}: it will start receiving the subgroups from this device.'),
              if (d.hasOwn) t('Este aparato tenía otros subgrupos antes de recibir los del maestro.', 'This device had its own subgroups before receiving the master\'s.'),
            ].join('\n\n'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Cancelar', 'Cancel'))),
            if (d.hasOwn)
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(t('Sí, con los de antes', 'Yes, with my old ones')),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(d.hasOwn ? t('Sí, con los de ahora', 'Yes, with the current ones') : t('Sí', 'Yes')),
            ),
          ],
        ),
      );
      if (pick == null) return;
      own = pick;
    }
    d.becomeMaster(own: own);
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(text, style: Skin.label.copyWith(fontSize: 16, color: Skin.neon)),
  );

  Widget _note(String text) => Text(text, style: Skin.label.copyWith(fontSize: 14, color: Skin.dim));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('Aparatos y maestro', 'Devices & master'))),
    body: ListenableBuilder(
      listenable: Listenable.merge([s, d]),
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          TextField(
            controller: _name,
            maxLength: 24,
            textInputAction: TextInputAction.done,
            onSubmitted: d.rename,
            decoration: InputDecoration(
              labelText: t('Nombre de este aparato', 'Name of this device'),
              helperText: t('Así lo ven los demás.', 'This is how other devices see it.'),
              border: OutlineInputBorder(),
            ),
          ),
          _title(t('SUBGRUPOS', 'SUBGROUPS')),
          if (!d.running)
            _note(t('En DEMO no se comparten: conectate a la consola.', 'Not shared in DEMO: connect to the mixer.'))
          else ...[
            if (s.access == AccessMode.full || d.isMaster)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('Este aparato es el MAESTRO', 'This device is the MASTER')),
                subtitle: Text(
                  t('Es el único que arma los subgrupos. Los demás los reciben solos y no los cambian.', 'It\'s the only one that edits subgroups. The others get them automatically and can\'t change them.'),
                ),
                value: d.isMaster,
                onChanged: _setMaster,
              ),
            if (!d.isMaster) ...[
              _note(
                d.locked
                    ? t('Los subgrupos de este aparato vienen de ${d.lockedBy}.'
                          '${d.master == null ? ' Ahora no está: se usan los últimos que llegaron.' : ''}', 'This device\'s subgroups come from ${d.lockedBy}.'
                          '${d.master == null ? ' It\'s offline now: using the last ones received.' : ''}')
                    : t('Todavía no llegaron subgrupos de ningún maestro: se usan los de este aparato.', 'No subgroups received from a master yet: using this device\'s own.'),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 52,
                child: ConsoleKey(
                  lit: !_busy,
                  onTap: _busy ? null : _search,
                  child: Text(_busy ? t('BUSCANDO…', 'SEARCHING…') : t('VOLVER A BUSCAR SUBGRUPOS', 'GET SUBGROUPS AGAIN')),
                ),
              ),
              if (_said.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_said, style: Skin.label.copyWith(fontSize: 16, color: Skin.amber)),
              ],
            ],
            _title(t('APARATOS EN ESTA CONSOLA', 'DEVICES ON THIS MIXER')),
            _row(d.tag.isEmpty ? d.name : '${d.name} · ${term(d.tag)}', t('este', 'this one'), true),
            for (final p in d.peers) _row(p.label, p.watch == d.id ? t('pantalla de este', 'display of this one') : '', p.master),
            if (d.peers.isEmpty) _note(t('No hay otro aparato con la app abierta en esta consola.', 'No other device has the app open on this mixer.')),
          ],
        ],
      ),
    ),
  );

  Widget _row(String name, String note, bool lit) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Led(color: Skin.green, on: lit),
        const SizedBox(width: 10),
        Expanded(child: Text(name, style: const TextStyle(fontSize: 17))),
        Text(note, style: Skin.label.copyWith(fontSize: 14, color: Skin.dim)),
      ],
    ),
  );
}

/// La lista para elegir de qué aparato hacer de pantalla.
class PickPeer extends StatelessWidget {
  const PickPeer({super.key, required this.state, this.onPicked});
  final AppState state;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state.devices,
    builder: (context, _) {
      final peers = state.devices.peers.where((p) => p.tag != 'PANTALLA').toList();
      return ListView(
        children: [
          for (final p in peers)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SizedBox(
                height: 60,
                child: ConsoleKey(
                  lit: false,
                  color: Skin.x18Color(6),
                  onTap: () {
                    state.watch(p);
                    onPicked?.call();
                  },
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(p.label, style: const TextStyle(fontSize: 22)),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              peers.isEmpty
                  ? t('Buscando… Abrí la app en el otro aparato y conectalo a esta misma consola: aparece solo.', 'Searching… Open the app on the other device and connect it to this same mixer: it will show up by itself.')
                  : t('Al tocar un canal en ese aparato, acá se ve su EQ, su compresor y lo demás.', 'When you tap a channel on that device, its EQ, compressor and the rest show up here.'),
              textAlign: TextAlign.center,
              style: Skin.label.copyWith(fontSize: 16, color: Skin.dim),
            ),
          ),
        ],
      );
    },
  );
}

/// Este aparato es la pantalla de otro: muestra el canal que se toca allá.
class SecondScreen extends StatelessWidget {
  const SecondScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([state.followed, state.devices]),
    builder: (context, _) {
      final peer = state.devices.peers.where((p) => p.id == state.watching).firstOrNull;
      final (strip, tab) = state.followed.value;
      return DetailScreen(
        state: state,
        id: hasDetail(strip) ? strip : '01',
        tab: DetailTab.values.asNameMap()[tab] ?? DetailTab.eq,
        follow: Following(
          name: peer?.name ?? state.watchingName,
          tab: tab,
          lost: peer == null,
          // La pantalla de un músico tampoco toca lo de los demás.
          readOnly: peer?.restricted ?? true,
          onLeave: state.stopWatching,
        ),
      );
    },
  );
}
