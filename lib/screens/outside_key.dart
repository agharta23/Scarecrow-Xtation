import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/app_state.dart';
import '../logic/lang.dart';
import '../logic/outside.dart';
import '../skin/skin.dart';
import 'param_controls.dart';

/// iPhone y iPad: elegir la carpeta fuera de la app donde quedan las escenas y los ajustes.
class OutsideKey extends StatefulWidget {
  const OutsideKey({super.key, required this.state, this.onChanged});
  final AppState state;
  final VoidCallback? onChanged;

  @override
  State<OutsideKey> createState() => _OutsideKeyState();
}

class _OutsideKeyState extends State<OutsideKey> {
  bool _busy = false;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(persist: false, content: Text(text), duration: const Duration(seconds: 6)));
  }

  Future<void> _pick() async {
    final s = widget.state;
    if (!await askYes(
      context,
      t('Tus escenas, a salvo', 'Keep your scenes safe'),
      t(
        'Elegí un lugar fuera de la app, por ejemplo iCloud Drive o "En mi iPhone", y tocá Abrir. Ahí se arma la '
            'carpeta "${Outside.own}" con tus escenas y ajustes. Si algún día se borra la app, volvés a elegir el mismo '
            'lugar y aparece todo.',
        'Choose a place outside the app, such as iCloud Drive or "On My iPhone", and tap Open. A folder called '
            '"${Outside.own}" will hold your scenes and settings. If the app is ever deleted, choose the same place '
            'again and everything comes back.',
      ),
      t('Elegir', 'Choose'),
    )) {
      return;
    }
    setState(() => _busy = true);
    try {
      final folder = await Outside.pick();
      if (folder == null) return;
      final saved = await folder.readSettings(s.devices.model);
      var bring = false;
      if (saved != null && mounted) {
        bring = await askYes(
          context,
          t('Encontré ajustes guardados', 'Saved settings found'),
          t('¿Traer también los subgrupos y la pantalla como los tenías? Reemplazan a los de ahora.',
              'Bring back your subgroups and screen setup too? They replace the current ones.'),
          t('Traer', 'Bring back'),
        );
      }
      final arrived = await s.useOutside(folder, settings: bring ? saved : null);
      widget.onChanged?.call();
      _say(arrived == 0
          ? t('Listo: lo que guardes queda también en esa carpeta.', 'Done. Everything you save is also kept in that folder.')
          : t('Listo: volvieron $arrived escenas.', 'Done. $arrived scenes are back.'));
    } on PlatformException catch (e) {
      _say(t('No se pudo usar esa carpeta: ${e.message}', 'Couldn\'t use that folder: ${e.message}'));
    } catch (_) {
      _say(t('No se pudo usar esa carpeta. Probá con otra.', 'Couldn\'t use that folder. Try another one.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.state.outside != null;
    return SizedBox(
      height: 46,
      child: ConsoleKey(
        lit: !on,
        color: on ? null : Skin.amber,
        onTap: _busy ? null : _pick,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            on
                ? t('CARPETA FUERA DE LA APP: LISTA', 'FOLDER OUTSIDE THE APP: ON')
                : t('GUARDAR FUERA DE LA APP (ELEGIR CARPETA)', 'KEEP OUTSIDE THE APP (CHOOSE FOLDER)'),
            style: const TextStyle(fontSize: 16),
          ),
        ),
      ),
    );
  }
}
