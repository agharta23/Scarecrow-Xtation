import '../logic/lang.dart';
import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../skin/skin.dart';
import 'devices_screen.dart';

/// Recién conectada: para qué se va a usar este aparato.
class ModeScreen extends StatefulWidget {
  const ModeScreen({super.key, required this.state});
  final AppState state;

  @override
  State<ModeScreen> createState() => _ModeScreenState();
}

class _ModeScreenState extends State<ModeScreen> {
  AppState get s => widget.state;

  /// null = eligiendo el modo; si no, eligiendo las mezclas de ese modo.
  AccessMode? _picking;

  /// Eligiendo de qué aparato hacer de pantalla.
  bool _screen = false;
  late final Set<int> _chosen = {...s.myMixes};

  List<int> get _mixes => [
    for (final o in s.mixOptions)
      if (o.mix >= 1 && o.mix <= 6) o.mix,
  ];

  Widget _card(AccessMode? mode, IconData icon, String title, String text, Color color) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: ConsoleKey(
        lit: mode != null && s.lastAccess == mode,
        color: color,
        onTap: () => mode == AccessMode.full
            ? s.enter(AccessMode.full)
            : mode == null
            ? setState(() => _screen = true)
            : setState(() => _picking = mode),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: 230,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 46, color: mode != null && s.lastAccess == mode ? null : Skin.onKey(color)),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    softWrap: true,
                    style: const TextStyle(fontSize: 20),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    softWrap: true,
                    style: const TextStyle(fontSize: 14, letterSpacing: 0),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _modes() => LayoutBuilder(
    builder: (context, box) {
      final cards = [
        _card(
          AccessMode.full,
          Icons.tune,
          t('CONSOLA', 'MIXER'),
          t('Todo a mano: mezcla, EQ, efectos y escenas.', 'Everything at hand: mix, EQ, effects and scenes.'),
          Skin.accent,
        ),
        _card(
          AccessMode.personal,
          Icons.headphones,
          t('MONITOREO PERSONAL', 'PERSONAL MIX'),
          t('Una sola mezcla. No puede tocar nada de los demás.', 'One mix only. Can\'t touch anyone else\'s.'),
          Skin.green,
        ),
        _card(
          AccessMode.custom,
          Icons.groups,
          'CUSTOM',
          t('Elegís qué mezclas de monitoreo se manejan desde acá.', 'Choose which monitor mixes are controlled from here.'),
          Skin.amber,
        ),
        // En DEMO no hay otros aparatos.
        if (!s.isDemo)
          _card(
            null,
            Icons.cast,
            t('PANTALLA DE OTRO APARATO', 'DISPLAY OF ANOTHER DEVICE'),
            t('Muestra el EQ, el compresor y lo demás del canal que se toca allá.', 'Shows the EQ, compressor and the rest of the channel selected there.'),
            Skin.x18Color(6),
          ),
      ];
      return box.maxWidth > 620
          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: cards)
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cards);
    },
  );

  Widget _pickScreen() => Column(
    children: [
      Expanded(child: PickPeer(state: s)),
      const SizedBox(height: 6),
      SizedBox(
        height: 54,
        width: double.infinity,
        child: ConsoleKey(
          lit: false,
          onTap: () => setState(() => _screen = false),
          child: Text(t('VOLVER', 'BACK')),
        ),
      ),
    ],
  );

  Widget _pickMixes(AccessMode mode) {
    final single = mode == AccessMode.personal;
    final mixes = _mixes;
    final chosen = _chosen.intersection(mixes.toSet());
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = box.maxWidth > 620 ? 3 : 2;
              final rows = (mixes.length / columns).ceil();
              return Column(
                children: [
                  for (var r = 0; r < rows; r++)
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var c = 0; c < columns; c++)
                            Expanded(
                              child: r * columns + c >= mixes.length
                                  ? const SizedBox()
                                  : Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: _mixKey(mixes[r * columns + c], single, chosen),
                                    ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 54,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ConsoleKey(
                  lit: false,
                  onTap: () => setState(() => _picking = null),
                  child: Text(t('VOLVER', 'BACK')),
                ),
              ),
              if (!single) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: ConsoleKey(
                    lit: chosen.isNotEmpty,
                    color: Skin.amber,
                    onTap: chosen.isEmpty ? null : () => s.enter(mode, chosen),
                    child: Text(chosen.isEmpty ? t('ELEGÍ AL MENOS UNA', 'CHOOSE AT LEAST ONE') : t('ENTRAR', 'ENTER')),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _mixKey(int m, bool single, Set<int> chosen) => ConsoleKey(
    lit: !single && chosen.contains(m),
    color: Skin.x18Color(6),
    onTap: () => single
        ? s.enter(AccessMode.personal, {m})
        : setState(() => _chosen.contains(m) ? _chosen.remove(m) : _chosen.add(m)),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(s.mixName(m), style: const TextStyle(fontSize: 24)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final mode = _picking;
    return Scaffold(
      backgroundColor: Skin.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: MetalPanel(
            screws: true,
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Text(
                  _screen
                      ? t('¿PANTALLA DE CUÁL?', 'DISPLAY OF WHICH ONE?')
                      : switch (mode) {
                          null => t('¿CÓMO LA VAS A USAR?', 'HOW WILL YOU USE IT?'),
                          AccessMode.personal => t('¿CUÁL ES TU MEZCLA?', 'WHICH ONE IS YOUR MIX?'),
                          _ => t('¿QUÉ MEZCLAS?', 'WHICH MIXES?'),
                        },
                  style: Skin.label.copyWith(fontSize: 24, color: Skin.onPanel(Skin.neon)),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: _screen
                      ? _pickScreen()
                      : mode == null
                      ? _modes()
                      : _pickMixes(mode),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
