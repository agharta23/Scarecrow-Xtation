import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../osc/osc_message.dart';
import '../osc/scan.dart';
import '../osc/send_queue.dart';
import 'demo_console.dart';

/// Paquete recibido de la red, con la IP de quien lo mandó.
class Incoming {
  Incoming(this.message, this.from);
  final OscMessage message;
  final InternetAddress from;
}

/// Niveles de todos los canales. Se piden con /meters y la consola los manda unos
/// 10 segundos, así que se renuevan junto con /xremote.
const String kMeterBank = '/meters/1';

/// Reducción de puertas y compresores: 16 puertas, 16 compresores de canal, 6 de
/// bus y el de LR.
const String kDynBank = '/meters/6';

/// Espectro (RTA) de la fuente elegida en [kRtaSource].
const String kRtaBank = '/meters/4';
const String kRtaSource = '/-stat/rta/source';

/// Desde dónde se mide: 0 = PRE (leído en la X18 de el autor), 1 = POST.
const String kRtaPos = '/-stat/rta/pos';

class ConsoleInfo {
  ConsoleInfo({required this.ip, required this.name, required this.model, required this.version});
  final String ip;
  final String name;
  final String model;
  final String version;

  /// Respuesta a /xinfo: [ip, nombre, modelo, versión].
  static ConsoleInfo? fromXinfo(Incoming inc) {
    final m = inc.message;
    if (m.address != '/xinfo' || m.args.length < 3) return null;
    String s(int i) => i < m.args.length ? '${m.args[i]}' : '';
    return ConsoleInfo(ip: inc.from.address, name: s(1), model: s(2), version: s(3));
  }

  @override
  String toString() => '$name ($model) · $ip';
}

/// Habla OSC por UDP con la X18 (puerto 10024).
class X18Client {
  /// Solo las pruebas lo cambian (cada archivo usa el suyo, para poder correr juntos).
  static int port = 10024;

  RawDatagramSocket? _socket;
  SendQueue? _out;
  InternetAddress? _host;
  final _incoming = StreamController<Incoming>.broadcast();
  Timer? _keepAlive;
  DateTime _lastRx = DateTime.fromMillisecondsSinceEpoch(0);

  final Map<String, DateTime> _lastSentAt = {};
  final Map<String, OscMessage> _pending = {};
  Timer? _flushTimer;

  DemoConsole? _demo;
  Timer? _demoFrames;
  bool get isDemo => _demo != null;

  /// Se conecta a la consola de mentira: desde acá nada sale a la red.
  ConsoleInfo connectDemo(DemoConsole demo) {
    disconnect();
    _demo = demo;
    _host = InternetAddress.loopbackIPv4;
    _lastRx = DateTime.now();
    _startKeepAlive();
    _demoFrames = Timer.periodic(DemoConsole.frame, (_) => demo.nextFrame().forEach(_fromDemo));
    return ConsoleInfo(ip: '', name: 'DEMO', model: 'X18', version: '');
  }

  void _fromDemo(OscMessage m) {
    _lastRx = DateTime.now();
    _incoming.add(Incoming(m, InternetAddress.loopbackIPv4));
  }

  Stream<Incoming> get incoming => _incoming.stream;
  InternetAddress? get host => _host;

  /// true si la consola dio señales hace poco.
  bool get isAlive => _host != null && DateTime.now().difference(_lastRx) < lostAfter;

  /// Abre una conexión nueva y tira la anterior. Si se cayó el Wi-Fi o se apagó la consola,
  /// la vieja puede quedar trabada para siempre: buscar con esa no encuentra nada.
  Future<void> _freshSocket() async {
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final old = _socket;
    _socket = null;
    _out?.clear();
    old?.close();
    s.broadcastEnabled = true;
    final out = SendQueue(s);
    s.listen((event) {
      if (event == RawSocketEvent.write) out.drain();
      if (event != RawSocketEvent.read) return;
      while (true) {
        final d = s.receive();
        if (d == null) break;
        final m = OscMessage.decode(d.data);
        if (m == null) continue;
        if (_host != null && d.address.address == _host!.address) {
          _lastRx = DateTime.now();
        }
        if (!_incoming.isClosed) _incoming.add(Incoming(m, d.address));
      }
    }, onError: (Object _) {}); // la vigilancia la rearma
    _socket = s;
    _out = out;
  }

  /// Busca consolas en la red mandando /xinfo por broadcast.
  /// También le pregunta directo a [alsoTry] (la última IP usada).
  Future<List<ConsoleInfo>> discover({
    Duration timeout = const Duration(milliseconds: 1500),
    String alsoTry = '',
  }) async {
    await _freshSocket();
    final found = <String, ConsoleInfo>{};
    final sub = incoming.listen((inc) {
      final info = ConsoleInfo.fromXinfo(inc);
      if (info != null) found[info.ip] = info;
    });
    final packet = OscMessage('/xinfo').encode();
    final known = InternetAddress.tryParse(alsoTry.trim());
    if (Scan.ask != null) {
      await _scan(packet, known?.address);
      await sub.cancel();
      return found.values.toList();
    }
    for (var i = 0; i < 2; i++) {
      // Algunas redes no dejan hacer broadcast: queda la IP manual.
      for (final to in [...await _everyone(), ?known]) {
        _out?.add(packet, to, port);
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    await Future<void>.delayed(timeout);
    await sub.cancel();
    return found.values.toList();
  }

  /// En iPhone: pregunta dirección por dirección y pasa las respuestas como si hubieran llegado solas.
  Future<void> _scan(Uint8List packet, String? also) async {
    final to = {?also, ...await Scan.everyone()}.toList();
    for (final d in await Scan.ask!(packet, to, port)) {
      final m = OscMessage.decode(d.data);
      if (m != null && !_incoming.isClosed) _incoming.add(Incoming(m, d.address));
    }
    await Future<void>.delayed(Duration.zero); // que las lean antes de seguir
  }

  /// A quién preguntarle para llegar a toda la red. Con varias redes a la vez (Wi-Fi y
  /// datos), 255.255.255.255 puede salir por la que no es: se suma la de cada una.
  static Future<List<InternetAddress>> _everyone() async {
    final all = {'255.255.255.255'};
    try {
      for (final net in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in net.addresses) {
          all.add('${a.address.substring(0, a.address.lastIndexOf('.'))}.255');
        }
      }
    } catch (_) {}
    return [for (final a in all) InternetAddress(a)];
  }

  /// Se conecta a la IP dada. Devuelve null si la consola no contesta.
  Future<ConsoleInfo?> connect(String ip) async {
    await _freshSocket();
    final addr = InternetAddress.tryParse(ip.trim());
    if (addr == null) return null;
    _host = addr;
    final done = Completer<ConsoleInfo?>();
    final sub = incoming.listen((inc) {
      if (inc.from.address != addr.address) return;
      final info = ConsoleInfo.fromXinfo(inc);
      if (info != null && !done.isCompleted) done.complete(info);
    });
    for (var i = 0; i < 3 && !done.isCompleted; i++) {
      sendNow(OscMessage('/xinfo'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    final info = await done.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
    await sub.cancel();
    if (info == null) {
      _host = null;
      return null;
    }
    _info = info;
    _startKeepAlive();
    _startWatch();
    return info;
  }

  // ---------- si se pierde la consola ----------

  ConsoleInfo? _info;
  Timer? _watch;
  bool _lost = false;
  bool _mending = false;
  StreamSubscription<Incoming>? _finder;

  /// Volvió la consola (se había apagado, o se cortó el Wi-Fi). Puede tener otra IP.
  void Function(ConsoleInfo info)? onBack;

  void _startWatch() {
    _watch?.cancel();
    _finder?.cancel();
    _lost = false;
    _finder = incoming.listen(_lookForConsole);
    _watch = Timer.periodic(watchEvery, (_) => _check());
  }

  static Duration watchEvery = const Duration(seconds: 3);

  /// Sin noticias por este tiempo se da por perdida. Conectada, manda vúmetros sin parar.
  static Duration lostAfter = const Duration(seconds: 9);

  Future<void> _check() async {
    if (_host == null || isAlive || _mending) return;
    _lost = true;
    _mending = true;
    try {
      await _freshSocket();
      if (_host == null) return;
      final ask = OscMessage('/xinfo').encode();
      _out!.add(ask, _host!, port);
      if (Scan.ask != null) return await _scan(ask, _host!.address);
      // Por si el router le dio otra dirección.
      for (final to in await _everyone()) {
        _out?.add(ask, to, port);
      }
    } catch (_) {
      // Sin red todavía: se prueba de nuevo en un rato.
    } finally {
      _mending = false;
    }
  }

  void _lookForConsole(Incoming inc) {
    if (!_lost || _host == null) return;
    final info = ConsoleInfo.fromXinfo(inc);
    if (info == null) return;
    final same = info.ip == _host!.address || (info.name.isNotEmpty && info.name == _info?.name);
    if (!same) return;
    _lost = false;
    _host = inc.from;
    _info = info;
    _lastRx = DateTime.now();
    _pending.clear(); // lo que se tocó sin consola no se manda de golpe ahora
    _startKeepAlive();
    onBack?.call(info);
  }

  void _stopWatch() {
    _watch?.cancel();
    _watch = null;
    _finder?.cancel();
    _finder = null;
    _lost = false;
    _info = null;
  }

  /// /xremote hace que la consola nos avise de cambios por ~10 s; se renueva cada 8 s.
  void _startKeepAlive() {
    _keepAlive?.cancel();
    _renew();
    _keepAlive = Timer.periodic(const Duration(seconds: 8), (_) {
      _renew();
      sendNow(OscMessage('/xinfo'));
    });
  }

  void _renew() {
    sendNow(OscMessage('/xremote'));
    for (final bank in [kMeterBank, kDynBank, if (_rta || keepRta) kRtaBank]) {
      sendNow(OscMessage('/meters', [bank]));
    }
  }

  bool _rta = false;

  /// L'anti-larsen a besoin du RTA en permanence, même quand aucun écran ne le montre.
  bool keepRta = false;

  /// Prende el pedido del espectro. Al apagarlo, la consola deja de mandarlo sola.
  void watchRta(bool on) {
    if (on && !_rta) sendNow(OscMessage('/meters', [kRtaBank]));
    _rta = on;
  }

  /// Pide un nodo en texto, por ejemplo '-stat/rta' -> 'Ch01 PRE'.
  void queryNode(String path) {
    _flush(); // que conteste con los cambios recién hechos, no con lo de antes
    sendNow(OscMessage('/node', [path]));
  }

  Future<void> resume() async {
    if (_host == null) return;
    // Con la pantalla apagada Android puede haber cortado la conexión vieja.
    if (!isDemo) {
      try {
        await _freshSocket();
      } catch (_) {}
    }
    if (_host != null) _startKeepAlive();
  }

  void sendNow(OscMessage m) {
    final demo = _demo;
    if (demo != null) {
      demo.handle(m).forEach(_fromDemo);
      return;
    }
    if (_lost) return; // no hay a quién: al volver se lee todo de nuevo
    final h = _host;
    if (h != null) _out?.add(m.encode(), h, port);
  }

  /// Pide el valor actual de un parámetro (mandar la dirección sin argumentos).
  void query(String address) => sendNow(OscMessage(address));

  /// Envía un float, juntando los cambios rápidos (cada 20 ms como máximo).
  void setFloat(String address, double value) => _set(address, value);

  void setInt(String address, int value) => _set(address, value);

  void setText(String address, String value) => _set(address, value);

  void _set(String address, Object value) {
    _pending[address] = OscMessage(address, [value]);
    _lastSentAt[address] = DateTime.now();
    _flushTimer ??= Timer(const Duration(milliseconds: 20), _flush);
  }

  void _flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    final msgs = _pending.values.toList();
    _pending.clear();
    for (final m in msgs) {
      sendNow(m);
    }
  }

  /// Para ignorar el "eco" de cambios que mandamos nosotros mismos.
  bool recentlySent(String address) {
    final t = _lastSentAt[address];
    return t != null && DateTime.now().difference(t) < const Duration(milliseconds: 600);
  }

  void disconnect() {
    _stopWatch();
    _keepAlive?.cancel();
    _keepAlive = null;
    // Lo último que se movió sale ahora, y no después hacia otra consola.
    _flush();
    _demoFrames?.cancel();
    _demo = null;
    _out?.clear();
    _host = null;
  }

  void dispose() {
    disconnect();
    _flushTimer?.cancel();
    _socket?.close();
    _socket = null;
    _incoming.close();
  }
}
