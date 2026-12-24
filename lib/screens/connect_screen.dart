import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../osc/scan.dart';
import '../skin/skin.dart';
import '../x18/x18_client.dart';
import 'outside_key.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, required this.state});
  final AppState state;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  late final TextEditingController _ip =
      TextEditingController(text: widget.state.lastIp);
  bool _busy = false;
  String? _error;
  List<ConsoleInfo> _found = [];

  Future<void> _search() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final list = await widget.state.client.discover(alsoTry: widget.state.lastIp);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _found = list;
      if (list.isEmpty) {
        _error = t('No encontré ninguna consola. Revisá que el teléfono esté en '
            'el Wi-Fi de la consola, o escribí la IP a mano.', 'No mixer found. Make sure this device is on '
            'the mixer\'s Wi-Fi, or type the IP address.');
        if (Scan.ask != null) {
          _error = '$_error ${t('Si el aparato preguntó por la red local, tocá Permitir y buscá otra vez '
              '(también está en Ajustes > Privacidad y seguridad > Red local).', 'If this device asked about the local '
              'network, tap Allow and search again (it is also in Settings > Privacy & Security > Local Network).')}';
        }
      }
    });
  }

  Future<void> _connect(String typed) async {
    // En castellano, el teclado de números del iPhone trae coma y no punto.
    final ip = typed.trim().replaceAll(',', '.');
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.state.connect(ip);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) {
        _error = t('La consola no contestó en $ip. Revisá la IP y el Wi-Fi '
            '(si el teléfono dice "sin internet", elegí mantener la conexión '
            'y apagá los datos móviles).', 'No answer from the mixer at $ip. Check the IP address and the Wi-Fi '
            '(if your phone says "no internet", choose to stay connected '
            'and turn mobile data off).');
      }
    });
  }

  Widget _key(String label, IconData icon, VoidCallback? onTap,
          {bool lit = false, Color? color, double height = 56}) =>
      SizedBox(
        height: height,
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: ConsoleKey(
            lit: lit,
            color: color,
            onTap: onTap,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22),
                const SizedBox(width: 8),
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label))),
              ],
            ),
          ),
        ),
      );

  Widget _logo() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420, maxHeight: 280),
              child: Image.asset('assets/logo_header.png', fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 8),
          Text('SCARECROW',
              style: Skin.label.copyWith(fontSize: 16, color: Skin.panelDim, letterSpacing: 6)),
          Text('XTATION',
              style: Skin.label
                  .copyWith(fontSize: 38, fontWeight: FontWeight.w700, color: Skin.onPanel(Skin.neon))),
        ],
      );

  Widget _controls() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Lo primero que se ve (el autor, 2026-12-23), en los dos idiomas a la vez.
          Row(
            children: [
              for (final (label, code) in const [('ESPAÑOL', 'es'), ('ENGLISH', 'en'), ('FRANÇAIS', 'fr')]) ...[
                if (code != 'es') const SizedBox(width: 10),
                Expanded(
                  child: _key(label, Icons.language, () => widget.state.setLanguage(code),
                      lit: Lang.code == code, color: Skin.x18Color(6)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),
          _key(_busy ? t('BUSCANDO...', 'SEARCHING...') : t('BUSCAR CONSOLA', 'FIND MIXER'), Icons.wifi_find, _busy ? null : _search,
              lit: true, height: 72),
          for (final c in _found) ...[
            const SizedBox(height: 10),
            _key('${c.name.isEmpty ? c.model : c.name} · ${c.ip}', Icons.tune,
                _busy ? null : () => _connect(c.ip),
                lit: true, color: Skin.green),
          ],
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _ip,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: Skin.digits.copyWith(fontSize: 22, color: Skin.amber),
                  decoration: InputDecoration(
                    floatingLabelStyle: Skin.label.copyWith(backgroundColor: Skin.black),
                    labelText: t('IP a mano', 'IP address'),
                    hintText: '192.168.1.1',
                    filled: true,
                    fillColor: Skin.black,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: _key(t('CONECTAR', 'CONNECT'), Icons.link, _busy ? null : () => _connect(_ip.text)),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _key(t('DEMO SIN CONSOLA', 'OFFLINE DEMO'), Icons.play_arrow, _busy ? null : widget.state.connectDemo,
              lit: true, color: Skin.amber),
          const SizedBox(height: 8),
          Text(t('Una banda inventada, para tocar todo. No manda nada a la consola.', 'A made-up band, so you can try everything. Nothing is sent to a mixer.'),
              textAlign: TextAlign.center,
              style: Skin.label.copyWith(fontSize: 14, color: Skin.panelDim)),
          const SizedBox(height: 10),
          Text(
              t('App independiente y gratuita, compatible con consolas X AIR (XR16 y XR12, en prueba). Sin relación con Behringer. Sin garantía: se usa bajo tu responsabilidad.',
                  'Free, independent app, compatible with X AIR mixers (XR16 and XR12 in beta). Not affiliated with Behringer. No warranty: use it at your own risk.'),
              textAlign: TextAlign.center,
              style: Skin.label.copyWith(fontSize: 12, color: Skin.panelDim)),
          if (AppState.keepsOutside && widget.state.outside == null) ...[
            const SizedBox(height: 14),
            OutsideKey(state: widget.state),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: Skin.label.copyWith(fontSize: 15, color: Skin.onPanel(Skin.red))),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Skin.black,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: MetalPanel(
              screws: true,
              padding: const EdgeInsets.all(24),
              child: LayoutBuilder(builder: (context, box) {
                final controls = Center(child: SingleChildScrollView(child: _controls()));
                return box.maxWidth > 620
                    ? Row(children: [
                        Expanded(child: Center(child: _logo())),
                        const SizedBox(width: 32),
                        Expanded(child: controls),
                      ])
                    : Column(children: [
                        Expanded(flex: 2, child: Center(child: _logo())),
                        const SizedBox(height: 16),
                        Expanded(flex: 3, child: controls),
                      ]);
              }),
            ),
          ),
        ),
      );
}
