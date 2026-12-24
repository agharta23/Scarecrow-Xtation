import 'lang.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../osc/scan.dart';
import '../osc/send_queue.dart';
import 'app_state.dart';
import 'scenes.dart';
import 'ui_config.dart';

/// Otro aparato con la app abierta en la misma consola.
class Peer {
  Peer(this.id);
  final String id;
  String name = '';

  /// MAESTRO, COMPLETO, Mix 3… (vacío: todavía no eligió el modo).
  String tag = '';
  bool master = false;
  int term = 0;

  /// De qué maestro son sus subgrupos y de qué número de cambio.
  String from = '';
  int rev = 0;

  /// A qué aparato le hace de pantalla ('' = a ninguno).
  String watch = '';
  bool restricted = false;
  late InternetAddress address;
  late int port;
  DateTime seen = DateTime.now();

  String get label => tag.isEmpty ? name : '$name · ${tagName(tag)}';
}

/// Los subgrupos recibidos del maestro, para una consola.
class GroupsCopy {
  const GroupsCopy(this.from, this.name, this.rev, this.groups);
  final String from;
  final String name;
  final int rev;
  final List<Group> groups;

  Map<String, dynamic> toJson() => {
    'from': from,
    'name': name,
    'rev': rev,
    'groups': [for (final g in groups) Devices.shared(g)],
  };

  static GroupsCopy fromJson(Map<String, dynamic> j) => GroupsCopy(
    j['from'] as String,
    j['name'] as String? ?? '',
    j['rev'] as int,
    [for (final g in j['groups'] as List) Group.fromJson(g as Map<String, dynamic>)],
  );
}

/// Los aparatos se hablan entre ellos por el Wi-Fi de la consola, sin internet (pedido de el autor,
/// 2026-12-21). El MAESTRO es el único que arma los subgrupos; los demás los copian solos y se guardan lo
/// último que recibieron. Nada de esto le escribe a la consola.
class Devices extends ChangeNotifier {
  Devices(this.s);
  final AppState s;

  static const int port = 10118;
  static Duration every = const Duration(seconds: 4);
  static Duration get _gone => every * 3.5;

  /// Solo para las pruebas: a quién avisarle en vez de a toda la red.
  static List<(InternetAddress, int)>? onlyTo;

  String id = '';
  String _model = t('Este aparato', 'This device');
  String _ownName = '';
  String get model => _model;
  String get name => _ownName.isEmpty ? _model : _ownName;

  bool isMaster = false;

  /// Sube cada vez que alguien se declara maestro: manda el último.
  int _term = 0;
  int _rev = 0;
  String _sent = '';

  SharedPreferences? _prefs;
  RawDatagramSocket? _socket;
  SendQueue? _out;
  Timer? _timer;
  String _console = '';
  int _starts = 0;
  DateTime _started = DateTime.now();
  DateTime _asked = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<String, Peer> _peers = {};
  GroupsCopy? copy;

  /// Le avisa al mixer que otro aparato pasó a ser el maestro.
  final ValueNotifier<String?> notice = ValueNotifier(null);

  bool get running => _console.isNotEmpty;

  List<Peer> get peers {
    final now = DateTime.now();
    return [
      for (final p in _peers.values)
        if (now.difference(p.seen) < _gone) p,
    ]..sort((a, b) => a.label.compareTo(b.label));
  }

  Peer? get master => peers.where((p) => p.master).firstOrNull;

  /// Los subgrupos vienen del maestro: acá se usan, no se cambian.
  bool get locked => running && !isMaster && copy != null;

  String get lockedBy => copy == null ? '' : (_peers[copy!.from]?.name ?? copy!.name);

  /// Viaja a los demás aparatos en español; cada uno lo muestra en su idioma con [term].
  String get tag {
    if (isMaster) return 'MAESTRO';
    if (s.watching.isNotEmpty) return 'PANTALLA';
    return switch (s.access) {
      null => '',
      AccessMode.full => 'COMPLETO',
      _ => 'Mix ${(s.myMixes.toList()..sort()).join('+')}',
    };
  }

  // ---------- quién es este aparato ----------

  void load(SharedPreferences prefs) {
    _prefs = prefs;
    id = prefs.getString('deviceId') ?? '';
    if (id.isEmpty) {
      final r = Random();
      id = [for (var i = 0; i < 12; i++) r.nextInt(16).toRadixString(16)].join();
      unawaited(prefs.setString('deviceId', id));
    }
    _ownName = prefs.getString('deviceName') ?? '';
    isMaster = prefs.getBool('master') ?? false;
    _term = prefs.getInt('masterTerm') ?? 0;
    _rev = prefs.getInt('groupsRev') ?? 0;
    _sent = prefs.getString('groupsSent') ?? '';
    unawaited(_readModel());
  }

  /// Aparte, para que abrir la app no espere a esto.
  Future<void> _readModel() async {
    try {
      final model = await SceneLibrary.channel.invokeMethod<String>('aparato');
      if (model != null && model.trim().isNotEmpty) _model = model.trim();
    } on MissingPluginException {
      if (!Platform.isAndroid && !Platform.isIOS) _model = Platform.localHostname;
    } on PlatformException {
      // Se queda con el nombre genérico; se puede escribir uno.
    }
  }

  void rename(String text) {
    _ownName = text.trim();
    _prefs?.setString('deviceName', _ownName);
    changed();
  }

  // ---------- prender y apagar ----------

  /// [console] es el nombre de la consola: los subgrupos son de esa.
  Future<void> start(String console) async {
    stop();
    _console = console;
    copy = _readCopy();
    _started = DateTime.now();
    if (locked) s.useSharedGroups(copy!.groups);
    await _open();
  }

  Future<void> _open() async {
    _ticks = 0;
    final turn = ++_starts;
    RawDatagramSocket? socket;
    for (final p in [if (onlyTo == null) port, 0]) {
      try {
        socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, p);
        break;
      } catch (_) {
        // Puerto ocupado: con otro igual avisa y le contestan.
      }
    }
    if (socket == null) return;
    if (turn != _starts || !running) return socket.close();
    final sock = socket;
    sock.broadcastEnabled = true;
    final out = SendQueue(sock);
    sock.listen((event) {
      if (event == RawSocketEvent.write) out.drain();
      if (event != RawSocketEvent.read) return;
      for (var d = sock.receive(); d != null; d = sock.receive()) {
        _read(d);
      }
    }, onError: (Object _) {});
    _socket = sock;
    _out = out;
    hello();
    _timer = Timer.periodic(every, (_) => _tick());
  }

  @visibleForTesting
  int get localPort => _socket?.port ?? 0;

  void _close() {
    _starts++;
    _timer?.cancel();
    _timer = null;
    _out?.clear();
    _out = null;
    _socket?.close();
    _socket = null;
  }

  void stop() {
    _close();
    _console = '';
    _peers.clear();
    copy = null;
  }

  /// Al volver a la app: Android pudo haber cortado la conexión con la pantalla apagada.
  Future<void> resume() async {
    if (!running) return;
    _close();
    await _open();
  }

  int _alive = 0;
  void _tick() {
    hello();
    // La lista en pantalla se rehace sola cuando alguien se va.
    final now = peers.length;
    if (now != _alive) {
      _alive = now;
      notifyListeners();
    }
  }

  // ---------- mandar ----------

  Uint8List _pack(Map<String, dynamic> m) =>
      utf8.encode(jsonEncode({'xt18': 1, 'id': id, 'con': _console, ...m}));

  void _send(Map<String, dynamic> m, InternetAddress to, int port) => _out?.add(_pack(m), to, port);

  void _sendTo(Peer p, Map<String, dynamic> m) => _send(m, p.address, p.port);

  Map<String, dynamic> _hello() => {
    't': 'hi',
    'name': name,
    'tag': tag,
    'master': isMaster,
    'term': _term,
    'from': isMaster ? id : (copy?.from ?? ''),
    'rev': isMaster ? _rev : (copy?.rev ?? 0),
    'watch': s.watching,
    'restricted': s.restricted,
  };

  /// Avisa a toda la red que este aparato está. Con [sweep] le toca la puerta a cada dirección, por si el
  /// router o el teléfono no dejan pasar los avisos generales.
  void hello({bool sweep = false}) {
    if (!running || _out == null) return;
    _checkGroups();
    final m = _hello();
    final test = onlyTo;
    if (test != null) {
      for (final (a, p) in test) {
        _send(m, a, p);
      }
    } else {
      // Solo en la red de la consola: por los datos del teléfono no sale nada.
      final ip = s.client.host?.address ?? '';
      final net = ip.contains('.') ? ip.substring(0, ip.lastIndexOf('.')) : '';
      if (Scan.ask != null) {
        if (sweep || _ticks++ % 5 == 0) unawaited(_knock(m, ip));
      } else {
        _send(m, InternetAddress('255.255.255.255'), port);
      }
      if (net.isNotEmpty && Scan.ask == null) {
        _send(m, InternetAddress('$net.255'), port);
        for (var n = 1; sweep && n < 255; n++) {
          _send(m, InternetAddress('$net.$n'), port);
        }
      }
    }
    // Y a cada uno derecho: hay teléfonos que con ahorro de batería no escuchan los avisos generales.
    for (final p in peers) {
      _sendTo(p, m);
    }
  }

  int _ticks = 0;
  bool _knocking = false;

  /// En iPhone no llegan los avisos generales: cada 20 s se busca a los que todavía no se conocen.
  Future<void> _knock(Map<String, dynamic> m, String console) async {
    if (_knocking || console.isEmpty) return;
    _knocking = true;
    final turn = _starts;
    try {
      final known = {console, for (final p in peers) p.address.address};
      final own = {
        for (final net in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in net.addresses) a.address,
      };
      final to = [
        for (final ip in Scan.neighbours(console))
          if (!known.contains(ip) && !own.contains(ip)) ip,
      ];
      final answers = await Scan.ask!(_pack(m), to, port);
      if (turn != _starts) return;
      answers.forEach(_read);
    } catch (_) {
      // Sin red: se prueba en la próxima vuelta.
    } finally {
      _knocking = false;
    }
  }

  /// Cambió algo de este aparato (nombre, modo, subgrupos): que los demás se enteren ya.
  void changed() {
    hello();
    notifyListeners();
  }

  // ---------- recibir ----------

  void _read(Datagram d) {
    try {
      final m = jsonDecode(utf8.decode(d.data));
      if (m is Map<String, dynamic> && m['xt18'] == 1) _onMessage(m, d);
    } catch (_) {
      // Un paquete roto o de otro programa.
    }
  }

  void _onMessage(Map<String, dynamic> m, Datagram d) {
    final from = m['id'] as String;
    if (from == id || m['con'] != _console) return;
    final fresh = !_peers.containsKey(from) || !peers.contains(_peers[from]);
    if (fresh && m['t'] != 'hi') return;
    final p = _peers.putIfAbsent(from, () => Peer(from))
      ..address = d.address
      ..port = d.port
      ..seen = DateTime.now();
    switch (m['t']) {
      case 'hi':
        _onHello(p, m, fresh);
      case 'get':
        _sendGroups(p);
      case 'groups':
        _onGroups(p, m);
      case 'state':
        _onState(m);
      case 'look':
        if (p.id == s.watching) s.lookAt(m['strip'] as String, m['tab'] as String, m['mix'] as int?);
    }
  }

  void _onHello(Peer p, Map<String, dynamic> m, bool fresh) {
    final before = (p.name, p.tag, p.master, p.watch, p.restricted);
    p
      ..name = m['name'] as String? ?? '?'
      ..tag = m['tag'] as String? ?? ''
      ..master = m['master'] == true
      ..term = m['term'] as int? ?? 0
      ..from = m['from'] as String? ?? ''
      ..rev = m['rev'] as int? ?? 0
      ..restricted = m['restricted'] == true
      ..watch = m['watch'] as String? ?? '';
    if (fresh) _sendTo(p, _hello());
    if (p.watch == id && (fresh || before.$4 != id)) sendLook(only: p);
    if (p.master && isMaster) {
      final theirs = p.term > _term || (p.term == _term && p.id.compareTo(id) > 0);
      if (theirs) {
        _stepDown(p);
      } else {
        _sendTo(p, _hello()); // que se entere de que el maestro es este
      }
    }
    _askIfNeeded(p);
    if (fresh || before != (p.name, p.tag, p.master, p.watch, p.restricted)) {
      _alive = peers.length;
      notifyListeners();
    }
  }

  /// Le pide los subgrupos a [p] si los suyos son más nuevos que los de acá.
  void _askIfNeeded(Peer p) {
    if (isMaster || p.from.isEmpty) return;
    final c = copy;
    if (p.master) {
      if (c != null && c.from == p.id && c.rev == p.rev) return;
    } else {
      // El maestro no está: otro que ya los tiene los puede pasar.
      if (master != null || DateTime.now().difference(_started) < every * 1.5) return;
      if (c != null && (c.from != p.from || c.rev >= p.rev)) return;
      // Sin haber recibido nunca, no se pisa lo que alguien haya armado acá.
      if (c == null && s.config.groups.any((g) => g.channels.isNotEmpty)) return;
    }
    final now = DateTime.now();
    if (now.difference(_asked) < const Duration(milliseconds: 700)) return;
    _asked = now;
    _sendTo(p, {'t': 'get'});
  }

  // ---------- subgrupos ----------

  /// Lo que comparte cada subgrupo. Si está o no en el mixer es cosa de cada aparato.
  static Map<String, dynamic> shared(Group g) => {
    'id': g.id,
    'name': g.name,
    'channels': g.channels,
    'color': g.color,
  };

  /// El maestro numera cada cambio, así los demás saben si están al día.
  bool _checkGroups({bool force = false}) {
    if (!isMaster || !running) return false;
    final now = '$_console ${jsonEncode([for (final g in s.config.groups) shared(g)])}';
    if (now == _sent && !force) return false;
    _sent = now;
    _rev++;
    _prefs?.setString('groupsSent', _sent);
    _prefs?.setInt('groupsRev', _rev);
    return true;
  }

  /// La configuración se guardó: si cambiaron los subgrupos, avisar ya.
  void groupsMaybeChanged({bool force = false}) {
    if (_checkGroups(force: force)) hello();
  }

  void _sendGroups(Peer p) {
    final c = copy;
    if (!isMaster && c == null) return;
    final mine = isMaster ? GroupsCopy(id, name, _rev, s.config.groups) : c!;
    _sendTo(p, {'t': 'groups', ...mine.toJson()});
    for (final (mix, group, state) in s.groupStates()) {
      _sendTo(p, {'t': 'state', 'mix': mix, 'group': group, 'state': state});
    }
  }

  void _onGroups(Peer p, Map<String, dynamic> m) {
    if (isMaster) return;
    final got = GroupsCopy.fromJson(m);
    final c = copy;
    if (c != null && c.from == got.from && c.rev == got.rev) return;
    // Con el maestro presente, solo vale lo suyo.
    if (!p.master && (master != null || (c != null && c.from != got.from))) return;
    if (c == null) _keepOwn();
    copy = got;
    _writeCopy();
    s.useSharedGroups(got.groups);
    notifyListeners();
  }

  void _onState(Map<String, dynamic> m) {
    final group = m['group'] as String;
    if (!s.config.groups.any((g) => g.id == group)) return;
    s.useGroupState(m['mix'] as int, group, m['state'] as Map<String, dynamic>, live: m['live'] == true);
  }

  /// Se movió acá el fader de un subgrupo: que en los demás quede en el mismo lugar.
  /// [live] = todavía se está moviendo.
  void sendState(int mix, String group, Map<String, dynamic> state, {bool live = false}) {
    if (!isMaster && copy == null) return;
    for (final p in peers) {
      if (p.from == (isMaster ? id : copy!.from)) {
        _sendTo(p, {'t': 'state', 'mix': mix, 'group': group, 'state': state, if (live) 'live': true});
      }
    }
  }

  Map<String, dynamic> _json(String key) {
    final raw = _prefs?.getString(key);
    return raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
  }

  GroupsCopy? _readCopy() {
    try {
      final j = _json('groupsCopies')[_console];
      return j == null ? null : GroupsCopy.fromJson(j as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void _writeCopy() {
    final all = _json('groupsCopies');
    copy == null ? all.remove(_console) : all[_console] = copy!.toJson();
    _prefs?.setString('groupsCopies', jsonEncode(all));
  }

  /// Los subgrupos hechos acá antes de recibir los del maestro no se pierden.
  void _keepOwn() {
    if (s.config.groups.every((g) => g.channels.isEmpty)) return;
    _prefs?.setString('groupsOwn', s.sceneGroups());
  }

  bool get hasOwn => _prefs?.containsKey('groupsOwn') ?? false;

  // ---------- maestro ----------

  /// [own]: vuelve a los subgrupos que tenía este aparato antes de recibir los de otro.
  void becomeMaster({bool own = false}) {
    if (isMaster) return;
    _term = [_term, for (final p in _peers.values) p.term].reduce(max) + 1;
    isMaster = true;
    copy = null;
    _writeCopy();
    if (own && hasOwn) s.applySceneGroups(_prefs!.getString('groupsOwn')!);
    _prefs?.remove('groupsOwn');
    _saveMaster();
    _checkGroups(force: true);
    s.refresh();
    changed();
  }

  /// Nadie más manda: cada uno se queda con lo que tiene.
  void quitMaster() {
    isMaster = false;
    _saveMaster();
    s.refresh();
    changed();
  }

  void _stepDown(Peer p) {
    _keepOwn();
    isMaster = false;
    _term = p.term;
    // Sus subgrupos entran como copia; los de acá quedan guardados.
    copy = GroupsCopy(p.id, p.name, -1, s.config.groups);
    _saveMaster();
    notice.value = t('Ahora el MAESTRO de los subgrupos es ${p.name}.', 'The subgroup MASTER is now ${p.name}.');
    s.refresh();
  }

  void _saveMaster() {
    _prefs?.setBool('master', isMaster);
    _prefs?.setInt('masterTerm', _term);
  }

  /// La tecla VOLVER A BUSCAR SUBGRUPOS. Devuelve qué pasó, en palabras.
  Future<String> rescan() async {
    if (!running) return t('Primero conectate a la consola.', 'Connect to the mixer first.');
    final had = copy;
    // Se vuelve a pedir todo aunque diga que está al día. Lo de antes sigue en uso hasta que llegue.
    if (had != null) copy = GroupsCopy(had.from, had.name, -1, had.groups);
    _asked = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await resume();
      hello(sweep: true);
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!running) return t('Se cortó la conexión con la consola.', 'Lost connection to the mixer.');
        final c = copy;
        if (c != null && c.rev >= 0) return t('Subgrupos recibidos de ${lockedBy.isEmpty ? c.name : lockedBy}.', 'Subgroups received from ${lockedBy.isEmpty ? c.name : lockedBy}.');
        if (i % 5 == 4) {
          if (master case final m?) _askIfNeeded(m);
        }
      }
      if (master case final m?) return t('${m.name} está, pero no contestó. Probá otra vez.', '${m.name} is online but didn\'t answer. Try again.');
      return t('No encuentro al maestro. ¿Está abierta la app en ese aparato, en el mismo Wi-Fi?'
          '${had == null ? '' : ' Siguen los últimos subgrupos que llegaron.'}', 'Can\'t find the master. Is the app open on that device, on the same Wi-Fi?'
          '${had == null ? '' : ' Keeping the last subgroups received.'}');
    } finally {
      if (copy != null && copy!.rev < 0 && had != null) copy = had;
      notifyListeners();
    }
  }

  // ---------- segunda pantalla ----------

  (String, String)? _look;

  /// En este aparato se tocó [strip]: las pantallas que lo siguen lo muestran.
  void look(String strip, String tab) {
    if (_look == (strip, tab)) return;
    _look = (strip, tab);
    sendLook();
  }

  void sendLook({Peer? only}) {
    final now = _look;
    if (now == null) return;
    for (final p in only == null ? peers : [only]) {
      if (p.watch == id) _sendTo(p, {'t': 'look', 'strip': now.$1, 'tab': now.$2, 'mix': s.mix});
    }
  }

  /// Para las capturas: otros aparatos de mentira, sin red.
  void pretend(String console, List<Peer> others, {GroupsCopy? from}) {
    _console = console;
    copy = from;
    for (final p in others) {
      _peers[p.id] = p..seen = DateTime(2100);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    notice.dispose();
    super.dispose();
  }
}
