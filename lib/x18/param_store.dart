import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'x18_client.dart';

/// Copia local de los parámetros de la consola: dirección OSC -> valor.
///
/// Pide los valores de a tandas (para no saturar el Wi-Fi) y vuelve a pedir los
/// que no llegaron.
class ParamStore extends ChangeNotifier {
  ParamStore(this.client);

  static const int _perTick = 16;
  static const int _maxAttempts = 4;
  static const Duration _tick = Duration(milliseconds: 20);

  final X18Client client;
  final Map<String, Object> _values = {};
  final Queue<String> _queue = Queue();
  final Map<String, int> _attempts = {};
  Timer? _pump;
  Timer? _retry;
  Timer? _notify;

  Map<String, Object?>? _log;

  /// Corre [body] anotando en [log] cada valor que lee, para saber después si hace
  /// falta volver a armar lo mismo (ver [unchanged]).
  T tracked<T>(Map<String, Object?> log, T Function() body) {
    final before = _log;
    _log = log;
    try {
      return body();
    } finally {
      _log = before;
    }
  }

  final Map<String, (Map<String, Object?>, Object?)> _memo = {};

  /// Recuerda una cuenta larga (la curva de un EQ) mientras no cambie nada de lo que leyó.
  T remember<T>(String key, T Function() body) {
    final old = _memo[key];
    if (old != null && unchanged(old.$1)) {
      _log?.addAll(old.$1);
      return old.$2 as T;
    }
    final log = <String, Object?>{};
    final value = tracked(log, body);
    _log?.addAll(log);
    _memo[key] = (log, value);
    return value;
  }

  bool unchanged(Map<String, Object?> log) {
    for (final e in log.entries) {
      if (_values[e.key] != e.value) return false;
    }
    return true;
  }

  Object? _read(String address) {
    final v = _values[address];
    _log?[address] = v;
    return v;
  }

  double? number(String address) {
    final v = _read(address);
    return v is double ? v : null;
  }

  int? integer(String address) {
    final v = _read(address);
    return v is int ? v : null;
  }

  String? text(String address) {
    final v = _read(address);
    return v is String ? v : null;
  }

  /// Valor recibido de la consola.
  void receive(String address, Object value) {
    _attempts.remove(address);
    if (_values[address] == value) return;
    _values[address] = value;
    _notifySoon();
  }

  /// Cambia un valor acá y en la consola.
  void setNumber(String address, double value) {
    _values[address] = value;
    client.setFloat(address, value);
    _notifyNow();
  }

  void setInteger(String address, int value) {
    _values[address] = value;
    client.setInt(address, value);
    _notifyNow();
  }

  void setText(String address, String value) {
    _values[address] = value;
    client.setText(address, value);
    _notifyNow();
  }

  /// Olvida valores que dejaron de servir (cambió el efecto): hasta que la consola
  /// conteste de nuevo no se pueden tocar.
  void forget(Iterable<String> addresses) {
    addresses.forEach(_values.remove);
    _notifySoon();
  }

  /// Valor tal cual, sin importar el tipo.
  Object? raw(String address) => _read(address);

  /// Cambia un valor conservando su tipo.
  void set(String address, Object value) {
    switch (value) {
      case double v:
        setNumber(address, v);
      case int v:
        setInteger(address, v);
      case String v:
        setText(address, v);
    }
  }

  /// Pide valores. Con [first] se adelantan a lo que ya estaba en la cola.
  void request(Iterable<String> addresses, {bool first = false}) {
    final list = addresses.toList();
    for (final a in list) {
      _attempts[a] = 1;
    }
    if (first) {
      list.reversed.forEach(_queue.addFirst);
    } else {
      _queue.addAll(list);
    }
    _start();
  }

  void _start() {
    if (_queue.isEmpty) return;
    _retry?.cancel();
    if (_pump != null) return;
    _pump = Timer.periodic(_tick, (_) => _sendBatch());
    _sendBatch(); // la primera tanda sale ya, sin esperar
  }

  void _sendBatch() {
    for (var i = 0; i < _perTick && _queue.isNotEmpty; i++) {
      client.query(_queue.removeFirst());
    }
    if (_queue.isNotEmpty) return;
    _pump?.cancel();
    _pump = null;
    _retry = Timer(const Duration(milliseconds: 500), _askMissing);
  }

  void _askMissing() {
    _attempts.removeWhere((_, n) => n >= _maxAttempts);
    _attempts.updateAll((_, n) => n + 1);
    _queue.addAll(_attempts.keys);
    for (final a in _later) {
      if (_attempts.containsKey(a)) continue;
      _attempts[a] = 1;
      _queue.add(a);
    }
    _later = const [];
    _start();
  }

  List<String> _later = const [];

  /// Para pedir de fondo, después de lo pedido y de repetir lo que se haya perdido.
  void requestLater(Iterable<String> addresses) => _later = addresses.toList();

  /// Lo que se mueve con el dedo se ve en el cuadro siguiente, y una sola vez.
  /// En una microtarea: puede llamarse mientras se está armando una pantalla.
  void _notifyNow() {
    if (_now) return;
    _now = true;
    scheduleMicrotask(() {
      _now = false;
      if (_gone) return;
      _notify?.cancel();
      _notify = null;
      notifyListeners();
    });
  }

  bool _now = false;
  bool _gone = false;

  /// Junta muchos cambios en un solo redibujo.
  void _notifySoon() {
    _notify ??= Timer(const Duration(milliseconds: 16), () {
      _notify = null;
      notifyListeners();
    });
  }

  void stop() {
    _pump?.cancel();
    _pump = null;
    _retry?.cancel();
    _queue.clear();
    _attempts.clear();
    _later = const [];
  }

  void clear() {
    stop();
    _values.clear();
  }

  @override
  void dispose() {
    _gone = true;
    stop();
    _notify?.cancel();
    super.dispose();
  }
}
