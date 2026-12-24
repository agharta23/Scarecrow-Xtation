import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/app_state.dart';
import '../logic/lang.dart';
import '../skin/skin.dart';
import '../x18/strip_ids.dart';

/// El grabador de pendrive de las XR16 y XR12: estéreo, WAV de 16 bits, FAT32, hasta 2 GB (unas 3 horas) por archivo.
/// Estados según el documento del protocolo; X AIR Edit usa las mismas direcciones. SIN PROBAR en una consola real.
const kTapeState = '/-stat/tape/state';
const kTapeFile = '/-stat/tape/file';
const kTapeElapsed = '/-stat/tape/etime';
const kTapeRemaining = '/-stat/tape/rtime';
const kUsbMounted = '/-stat/usbmounted';
const kUsbCount = '/-stat/usb/count';
const kUsbPath = '/-stat/usb/path';

const kTapeStop = 0, kTapePlayPause = 1, kTapePlay = 2, kTapeRecPause = 3, kTapeRec = 4;

bool isRecording(AppState s) => switch (s.params.integer(kTapeState)) {
  kTapeRec || kTapeRecPause => true,
  _ => false,
};

String tapeTime(int seconds) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${seconds ~/ 3600}:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}';
}

class RecorderPage extends StatefulWidget {
  const RecorderPage({super.key, required this.state, required this.onRouting});
  final AppState state;

  /// Abre RUTEO para elegir otra fuente.
  final VoidCallback onRouting;

  @override
  State<RecorderPage> createState() => _RecorderPageState();
}

class _RecorderPageState extends State<RecorderPage> {
  AppState get s => widget.state;
  Timer? _poll;
  int? _listed;
  bool _wasRecording = false;

  @override
  void initState() {
    super.initState();
    s.params.request([
      kTapeState, kTapeFile, kTapeElapsed, kTapeRemaining, kUsbMounted, kUsbCount, kUsbPath, //
      for (final n in const ['01', '02']) '/routing/usb/$n/src',
    ], first: true);
    s.params.addListener(_changed);
    // El reloj no llega solo; de paso, si la consola no hizo caso a una tecla, la pantalla vuelve a decir la verdad.
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      if (s.console == null) return;
      s.params.request(const [kTapeState, kTapeFile, kTapeElapsed, kTapeRemaining, kUsbMounted, kUsbCount]);
    });
    _changed();
  }

  @override
  void dispose() {
    _poll?.cancel();
    s.params.removeListener(_changed);
    super.dispose();
  }

  static String _entry(int n, String leaf) => '/-stat/usb/${'$n'.padLeft(3, '0')}/$leaf';

  void _changed() {
    final recording = isRecording(s);
    final finished = _wasRecording && !recording;
    _wasRecording = recording;
    final count = s.params.integer(kUsbCount);
    if (count == null || (count == _listed && !finished)) return;
    _listed = count;
    s.params.request([
      for (var n = 1; n <= count.clamp(0, 200); n++) ...[_entry(n, 'type'), _entry(n, 'name')],
    ]);
  }

  void _set(int state) => s.params.setInteger(kTapeState, state);

  /// Grabando, STOP pregunta (el autor, 2026-12-23: "no sea que se haya tocado por accidente"). Mientras, sigue grabando.
  Future<void> _stop() async {
    if (!isRecording(s)) return _set(kTapeStop);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('¿Parar la grabación?', 'Stop recording?')),
        content: Text(t('Todavía está grabando.', 'Recording is still in progress.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(t('Parar', 'Stop'))),
          FilledButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(t('Seguir grabando', 'Keep recording')),
          ),
        ],
      ),
    );
    if (ok == true && isRecording(s)) _set(kTapeStop);
  }

  void _open(int n, String name) {
    if (s.params.integer(_entry(n, 'type')) == 1) {
      final path = s.params.text(kUsbPath);
      if (path == null) return;
      final up = path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
      s.params.setText(kUsbPath, name == '..' ? up : '${path.endsWith('/') ? path : '$path/'}$name');
      _listed = null;
      return;
    }
    if (s.params.text(kTapeFile) != null) s.params.setText(kTapeFile, name);
  }

  Widget _button(IconData icon, String label, Color color, bool lit, VoidCallback? onTap) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: SizedBox(
        height: 74,
        child: ConsoleKey(
          lit: lit,
          color: color,
          onTap: onTap,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(icon, size: 30), Text(label, style: const TextStyle(fontSize: 15))],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _source(String label, int left) {
    final now = s.params.integer('/routing/usb/01/src');
    final right = s.params.integer('/routing/usb/02/src');
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: SizedBox(
          height: 46,
          child: ConsoleKey(
            lit: now == left && right == left + 1,
            color: Skin.green,
            // Grabando no: cortaría la mezcla en el medio.
            onTap: now == null || right == null || isRecording(s)
                ? null
                : () {
                    s.params.setInteger('/routing/usb/01/src', left);
                    s.params.setInteger('/routing/usb/02/src', left + 1);
                  },
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = s.params;
    final state = p.integer(kTapeState);
    final mounted = p.integer(kUsbMounted);
    final file = (p.text(kTapeFile) ?? '').split(RegExp(r'[/\\]')).last;
    final recording = state == kTapeRec || state == kTapeRecPause;
    final playing = state == kTapePlay || state == kTapePlayPause;
    final ready = state != null && mounted == 1;
    final left = p.integer(kTapeRemaining) ?? -1;
    final status = switch ((mounted, state)) {
      (null, _) || (_, null) => t('Esperando a la consola…', 'Waiting for the mixer…'),
      (0, _) => t('Poné un pendrive (FAT32) en la consola', 'Insert a USB drive (FAT32) in the mixer'),
      (_, kTapeRec) => t('GRABANDO', 'RECORDING'),
      (_, kTapeRecPause) => t('GRABACIÓN EN PAUSA', 'RECORDING PAUSED'),
      (_, kTapePlay) => t('REPRODUCIENDO', 'PLAYING'),
      (_, kTapePlayPause) => t('EN PAUSA', 'PAUSED'),
      _ => t('LISTO PARA GRABAR', 'READY TO RECORD'),
    };
    final note = Skin.panelLabel.copyWith(fontSize: 13, color: Skin.panelDim);
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: Skin.black, borderRadius: BorderRadius.circular(5)),
          child: Column(
            children: [
              Text(status,
                  textAlign: TextAlign.center,
                  style: Skin.label.copyWith(fontSize: 17, color: recording ? Skin.red : Skin.ink)),
              Text(tapeTime(p.integer(kTapeElapsed) ?? 0),
                  style: Skin.label.copyWith(fontSize: 42, color: recording ? Skin.red : Skin.green)),
              Text(
                [
                  if (file.isNotEmpty) file,
                  if (left > 0) t('quedan ${tapeTime(left)}', '${tapeTime(left)} left'),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Skin.label.copyWith(fontSize: 14, color: Skin.dim),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _button(Icons.fiber_manual_record, t('GRABAR', 'REC'), Skin.red, recording,
                ready && state == kTapeStop ? () => _set(kTapeRec) : null),
            _button(Icons.stop, 'STOP', Skin.amber, false, ready && state != kTapeStop ? _stop : null),
            _button(
              Icons.pause,
              t('PAUSA', 'PAUSE'),
              Skin.amber,
              state == kTapePlayPause || state == kTapeRecPause,
              switch (state) {
                kTapePlay when ready => () => _set(kTapePlayPause),
                kTapePlayPause when ready => () => _set(kTapePlay),
                kTapeRec when ready => () => _set(kTapeRecPause),
                kTapeRecPause when ready => () => _set(kTapeRec),
                _ => null,
              },
            ),
            _button(Icons.play_arrow, 'PLAY', Skin.green, playing,
                ready && !recording && state != kTapePlay && file.isNotEmpty ? () => _set(kTapePlay) : null),
          ],
        ),
        const SizedBox(height: 10),
        Text(t('QUÉ GRABA', 'RECORD SOURCE'), style: Skin.panelLabel),
        const SizedBox(height: 4),
        Row(
          children: [
            _source('MAIN LR', 36),
            for (var b = 1; b < ConsoleModel.current.buses; b += 2) _source('MIX $b-${b + 1}', 25 + b),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: SizedBox(
                  height: 46,
                  child: ConsoleKey(
                    lit: false,
                    onTap: recording ? null : widget.onRouting,
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(t('OTRA…', 'OTHER…'))),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          t(
            'Graba en estéreo (WAV), hasta unas 3 horas por archivo. Lo que se reproduce entra por el canal USB: subí su '
                'fader. No saques el pendrive con la luz roja de la consola prendida.',
            'Records in stereo (WAV), up to about 3 hours per file. Playback comes in on the USB channel: raise its '
                'fader. Do not remove the drive while the red light on the mixer is on.',
          ),
          style: note,
        ),
        const SizedBox(height: 4),
        Text(
          t('EN PRUEBA: hacé una grabación cortita y escuchala antes de confiarle un show.',
              'BETA: make a short test recording and play it back before relying on it for a show.'),
          style: note.copyWith(color: Skin.onPanel(Skin.amber)),
        ),
      ],
    );
    final count = mounted == 1 ? (p.integer(kUsbCount) ?? 0).clamp(0, 200) : 0;
    final files = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t('EN EL PENDRIVE', 'ON THE DRIVE'), style: Skin.panelLabel),
        const SizedBox(height: 4),
        if (count == 0) Text(t('Todavía no hay archivos.', 'No files yet.'), style: note),
        for (var n = 1; n <= count; n++)
          if (p.text(_entry(n, 'name')) case final name? when name.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SizedBox(
                height: 44,
                child: ConsoleKey(
                  lit: name == file,
                  color: Skin.green,
                  // Primero parar: cambiar de archivo en el medio cortaría lo que suena o se graba.
                  onTap: ready && state == kTapeStop ? () => _open(n, name) : null,
                  child: Row(
                    children: [
                      const SizedBox(width: 10),
                      Icon(p.integer(_entry(n, 'type')) == 1 ? Icons.folder : Icons.audiotrack, size: 20),
                      const SizedBox(width: 10),
                      Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 700
          ? ListView(children: [controls, const SizedBox(height: 12), files])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: SingleChildScrollView(child: controls)),
                const SizedBox(width: 14),
                Expanded(flex: 2, child: SingleChildScrollView(child: files)),
              ],
            ),
    );
  }
}
