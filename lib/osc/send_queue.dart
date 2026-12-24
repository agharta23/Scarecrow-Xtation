import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

/// Cola de salida UDP. `send` devuelve 0 cuando el sistema todavía está ocupado
/// con el paquete anterior y ese mensaje se pierde: acá se guarda y se manda
/// apenas el socket avisa que está libre.
class SendQueue {
  SendQueue(this._socket);

  final RawDatagramSocket _socket;
  final Queue<(Uint8List, InternetAddress, int)> _queue = Queue();

  /// Más que esto es que la red no responde: lo más viejo ya no sirve.
  static const int _max = 4000;

  void add(Uint8List data, InternetAddress to, int port) {
    if (_queue.length >= _max) _queue.removeFirst();
    _queue.add((data, to, port));
    drain();
  }

  /// Llamar también cuando el socket avisa [RawSocketEvent.write].
  void drain() {
    while (_queue.isNotEmpty) {
      final (data, to, port) = _queue.first;
      try {
        if (_socket.send(data, to, port) == 0) {
          _socket.writeEventsEnabled = true;
          return;
        }
      } catch (_) {
        // Red caída: se descarta; la reconexión vuelve a pedir los valores.
      }
      _queue.removeFirst();
    }
  }

  void clear() => _queue.clear();
}
