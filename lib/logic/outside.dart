import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'scenes.dart';

/// Carpeta FUERA de la app, solo en iPhone y iPad (pedido de el autor, 2026-12-24): si la app se borra, las escenas y
/// los ajustes siguen ahí. La persona la elige una vez (iCloud Drive o "En mi iPhone") y la app la recuerda.
///
/// Se trabaja con la copia de adentro, que es rápida y anda sin internet, y las dos se mantienen iguales. Leer
/// derecho de iCloud podría trabar la pantalla.
class Outside {
  Outside(this.folder);
  final Directory folder;

  static const String own = 'Scarecrow Xtation';

  /// Lo que es de cada aparato y no tiene que pasar a otro.
  static const _personal = {
    'deviceId', 'deviceName', 'master', 'masterTerm', 'groupsRev', 'groupsSent', 'groupsCopies', 'groupsOwn',
  };

  /// La que se eligió antes. null = todavía ninguna, o ya no está.
  static Future<Outside?> reopen() => _from('afuera');

  /// Abre el selector de carpetas. null = se canceló.
  static Future<Outside?> pick() => _from('elegirAfuera');

  static Future<Outside?> _from(String method) async {
    final path = await SceneLibrary.channel.invokeMethod<String>(method);
    if (path == null) return null;
    // Si eligió un lugar general, adentro se hace una carpeta con el nombre de la app.
    final last = path.replaceAll(RegExp(r'/+$'), '').split('/').last;
    final dir = Directory(last == own ? path : '$path/$own');
    await dir.create(recursive: true);
    return Outside(dir);
  }

  /// De a una cosa por vez, en orden.
  Future<void> _line = Future.value();
  Future<T> _next<T>(Future<T> Function() job) {
    final done = _line.then((_) => job());
    _line = done.then((_) {}, onError: (_) {});
    return done;
  }

  static bool _isScene(String name) =>
      !name.startsWith('.') && (name.endsWith('.scn') || name.endsWith('.subgrupos.json'));

  static Future<Map<String, File>> _scenesIn(Directory d) async => !await d.exists()
      ? {}
      : {
          await for (final f in d.list())
            if (f is File && _isScene(f.path.split(RegExp(r'[\\/]')).last)) f.path.split(RegExp(r'[\\/]')).last: f,
        };

  static Future<void> _copy(File from, File to) async {
    final date = await from.lastModified();
    await to.writeAsBytes(await from.readAsBytes(), flush: true);
    await to.setLastModified(date);
  }

  /// Deja las dos carpetas iguales: lo que falta se copia, y de lo que está en las dos queda lo más nuevo.
  /// Devuelve cuántas escenas llegaron de afuera.
  Future<int> sync(Directory inside) => _next(() async {
    await inside.create(recursive: true);
    final here = await _scenesIn(inside), there = await _scenesIn(folder);
    var arrived = 0;
    for (final name in {...here.keys, ...there.keys}) {
      final a = here[name], b = there[name];
      final gap = a == null || b == null
          ? Duration.zero
          : (await a.lastModified()).difference(await b.lastModified());
      if (a == null || gap < const Duration(seconds: -2)) {
        await _copy(b!, File('${inside.path}/$name'));
        if (a == null && name.endsWith('.scn')) arrived++;
      } else if (b == null || gap > const Duration(seconds: 2)) {
        await _copy(a, File('${folder.path}/$name'));
      }
    }
    return arrived;
  });

  /// Se borró o se reemplazó una escena adentro: que afuera quede igual.
  Future<void> mirror(File inside) => _next(() async {
    final out = File('${folder.path}/${inside.path.split(RegExp(r'[\\/]')).last}');
    if (await inside.exists()) {
      await _copy(inside, out);
    } else if (await out.exists()) {
      await out.delete();
    }
  });

  // ---------- ajustes ----------

  File _settings(String device) => File('${folder.path}/Ajustes ${SceneLibrary.cleanName(device)}.json');
  String _written = '';

  Future<void> saveSettings(SharedPreferences prefs, String device) => _next(() async {
    final text = jsonEncode({
      for (final k in prefs.getKeys())
        if (!_personal.contains(k)) k: prefs.get(k),
    });
    if (text == _written) return;
    await _settings(device).writeAsString(text, flush: true);
    _written = text;
  });

  /// null = no hay ajustes guardados de un aparato como este.
  Future<Map<String, dynamic>?> readSettings(String device) => _next(() async {
    final f = _settings(device);
    if (!await f.exists()) return null;
    try {
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } on FormatException {
      return null;
    }
  });

  static Future<void> restore(SharedPreferences prefs, Map<String, dynamic> saved) async {
    for (final MapEntry(key: k, value: v) in saved.entries) {
      if (_personal.contains(k)) continue;
      await switch (v) {
        bool() => prefs.setBool(k, v),
        int() => prefs.setInt(k, v),
        double() => prefs.setDouble(k, v),
        String() => prefs.setString(k, v),
        List() => prefs.setStringList(k, v.cast<String>()),
        _ => Future.value(),
      };
    }
  }
}
