import 'lang.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../x18/fx.dart';
import '../x18/scene.dart';
import '../x18/x18_client.dart';
import 'app_state.dart';

/// Escenas guardadas en la tablet o el teléfono, un archivo .scn cada una.
class SceneLibrary {
  SceneLibrary(this.folder);
  final Directory folder;

  /// Se guardó o se borró un archivo (para la copia de afuera, ver outside.dart).
  void Function(File file)? onChange;

  static const channel = MethodChannel('xtation18/archivos');
  static String get backupPrefix => t('Respaldo ', 'Backup ');
  static const int _backups = 5;

  /// null = en este sistema todavía no hay dónde guardar.
  static Future<SceneLibrary?> open() async {
    try {
      final path = await channel.invokeMethod<String>('carpeta');
      return path == null ? null : SceneLibrary(Directory('$path/escenas'));
    } on MissingPluginException {
      // PC Windows : pas de code natif, les scènes vont dans le dossier de l'utilisateur (AppData).
      final appData = Platform.isWindows ? Platform.environment['APPDATA'] : null;
      if (appData == null || appData.isEmpty) return null;
      return SceneLibrary(Directory('$appData\\Scarecrow Xtation\\escenas'));
    }
  }

  static String cleanName(String name) =>
      name.trim().replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '-').replaceFirst(RegExp(r'^\.+'), '');

  File _file(String name) => File('${folder.path}/${cleanName(name)}.scn');

  /// Los nombres, primero lo último que se guardó.
  List<String> get names {
    if (!folder.existsSync()) return const [];
    final files = folder.listSync().whereType<File>().where((f) => f.path.endsWith('.scn')).toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return [for (final f in files) f.uri.pathSegments.last.replaceFirst(RegExp(r'\.scn$'), '')];
  }

  /// Los subgrupos de la app, al lado de la escena (X AIR no los conoce: van aparte).
  File _groupsFile(String name) => File('${folder.path}/${cleanName(name)}.subgrupos.json');

  bool has(String name) => _file(name).existsSync();
  String read(String name) => _file(name).readAsStringSync();
  DateTime date(String name) => _file(name).lastModifiedSync();
  void delete(String name) {
    _file(name).deleteSync();
    onChange?.call(_file(name));
    if (_groupsFile(name).existsSync()) {
      _groupsFile(name).deleteSync();
      onChange?.call(_groupsFile(name));
    }
  }

  /// null = la escena no trae subgrupos (importada, o guardada antes de esto).
  String? readGroups(String name) =>
      _groupsFile(name).existsSync() ? _groupsFile(name).readAsStringSync() : null;

  /// [groups] null = sin subgrupos: si había, se borran (reemplazar una escena no deja los viejos).
  void save(String name, String text, {String? groups}) {
    folder.createSync(recursive: true);
    _file(name).writeAsStringSync(text, flush: true);
    final g = _groupsFile(name);
    if (groups != null) {
      g.writeAsStringSync(groups, flush: true);
    } else if (g.existsSync()) {
      g.deleteSync();
    }
    onChange?.call(_file(name));
    onChange?.call(g);
  }

  /// Cómo estaba la consola antes de cargar algo. Quedan los últimos.
  String backup(String text, DateTime now, {String? groups}) {
    String two(int n) => '$n'.padLeft(2, '0');
    final name = '$backupPrefix${two(now.day)}-${two(now.month)} '
        '${two(now.hour)}.${two(now.minute)}.${two(now.second)}';
    save(name, text, groups: groups);
    names.where((n) => n.startsWith('Respaldo ') || n.startsWith('Backup ')).skip(_backups).forEach(delete);
    return name;
  }

  /// Abre el selector de archivos de Android. null = se canceló.
  static Future<({String name, String text})?> import() async {
    final r = await channel.invokeMapMethod<String, String>('abrir');
    return r == null ? null : (name: r['nombre']!, text: r['texto']!);
  }

  /// false = se canceló.
  static Future<bool> export(String name, String text) async =>
      await channel.invokeMethod<bool>('guardar', {'nombre': '$name.scn', 'texto': text}) ?? false;
}

/// Los nodos de una escena, en el orden en que los guarda X-AIR Edit.
Future<List<String>> sceneNodes() async => [
      for (final line in (await rootBundle.loadString('assets/demo.scn')).split('\n'))
        if (line.startsWith('/')) line.split(' ').first,
    ];

/// Lee y escribe escenas enteras en la consola.
class SceneTransfer {
  SceneTransfer(this.state);
  final AppState state;

  X18Client get _client => state.client;

  /// Pide [nodes] a la consola. Devuelve el texto .scn, o null si no llegó todo.
  Future<String?> read(List<String> nodes, {void Function(double)? onProgress}) async {
    final lines = <String, String>{};
    final missing = nodes.toSet();
    final sub = _client.incoming.listen((inc) {
      final m = inc.message;
      if (inc.from.address != _client.host?.address) return;
      if ((m.address != 'node' && m.address != '/node') || m.args.isEmpty) return;
      final line = '${m.args.first}'.replaceAll(RegExp(r'[\r\n]+'), '');
      final node = '/${line.split(' ').first.replaceFirst('/', '')}';
      if (missing.remove(node)) lines[node] = line.startsWith('/') ? line : '/$line';
    });
    try {
      for (var round = 0; round < 6 && missing.isNotEmpty; round++) {
        final ask = missing.toList();
        for (var i = 0; i < ask.length; i += 8) {
          if (state.console == null) return null;
          for (final n in ask.skip(i).take(8)) {
            _client.queryNode(n.substring(1));
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
          onProgress?.call(lines.length / nodes.length);
        }
        // Lo que falta puede estar viniendo.
        for (var t = 0; t < 10 && missing.isNotEmpty; t++) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
      }
    } finally {
      await sub.cancel();
    }
    if (missing.isNotEmpty) return null;
    return '${[for (final n in nodes) lines[n]!].join('\n')}\n';
  }

  /// Escribe [changes] y vuelve a leer para comprobar. Devuelve las direcciones que no
  /// quedaron como se pidió, o null si se cortó la conexión.
  Future<List<String>?> write(Map<String, Object> changes, List<String> nodes,
      {void Function(double)? onProgress}) async {
    var pending = changes;
    for (var round = 0; round < 3 && pending.isNotEmpty; round++) {
      final stages = [<String>[], <String>[], <String>[]];
      for (final a in pending.keys) {
        stages[sceneOrder(a)].add(a);
      }
      var done = 0;
      for (final (stage, list) in stages.indexed) {
        for (final a in list) {
          if (state.console == null) return null;
          state.params.set(a, pending[a]!);
          if (++done % 12 == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 24));
            onProgress?.call(0.9 * done / pending.length);
          }
        }
        if (list.isEmpty) continue;
        // Cambiar un efecto le lleva un momento, y arranca con sus valores de fábrica.
        await Future<void>.delayed(Duration(milliseconds: stage == 1 ? 500 : 80));
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final text = await read(nodes);
      if (text == null) return null;
      // La consola redondea a sus propios pasos: eso no cuenta como distinto.
      final now = Scene(text).values;
      pending = {
        for (final e in pending.entries)
          if (!sameOnConsole(e.key, now[e.key], e.value)) e.key: e.value,
      };
    }
    onProgress?.call(1);
    return pending.keys.toList();
  }

}

/// ¿La consola tiene [b] en [address], o lo más cerca que admite? El Q del EQ y el corte de
/// graves van a saltos (un Q de 2.0 queda en 2.1): eso no es un error. el autor, 2026-12-17:
/// cargando una escena de Mixing Station avisaba "53 valores no quedaron" y eran todos así.
bool sameOnConsole(String address, Object? a, Object b) {
  if (a is! double || b is! double) return a == b;
  final steps = address.endsWith('/q') || address.endsWith('/hpf');
  return (a - b).abs() < (steps ? 0.03 : 0.008);
}

/// ¿Está puesto en esta escena el efecto de la ranura [slot]?
String sceneEffect(Scene scene, int slot) =>
    fxTypeAt(scene.values[fxTypeAddress(slot)] as int?)?.name ?? '?';
