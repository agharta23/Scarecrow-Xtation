import 'dart:convert';
import 'dart:typed_data';

/// Mensaje OSC mínimo, con lo que usa la X18: argumentos float, int, string y blob.
class OscMessage {
  OscMessage(this.address, [List<Object>? args]) : args = args ?? const [];

  final String address;
  final List<Object> args;

  Uint8List encode() {
    final out = BytesBuilder();
    _writeString(out, address);
    final tags = StringBuffer(',');
    for (final a in args) {
      tags.write(_tagFor(a));
    }
    _writeString(out, tags.toString());
    for (final a in args) {
      final bd = ByteData(4);
      switch (a) {
        case double v:
          bd.setFloat32(0, v);
          out.add(bd.buffer.asUint8List());
        case int v:
          bd.setInt32(0, v);
          out.add(bd.buffer.asUint8List());
        case String v:
          _writeString(out, v);
        case Uint8List v:
          bd.setInt32(0, v.length);
          out.add(bd.buffer.asUint8List());
          out.add(v);
          out.add(List<int>.filled(-v.length & 3, 0));
      }
    }
    return out.toBytes();
  }

  static String _tagFor(Object a) {
    if (a is double) return 'f';
    if (a is int) return 'i';
    if (a is String) return 's';
    if (a is Uint8List) return 'b';
    throw ArgumentError('Tipo OSC no soportado: ${a.runtimeType}');
  }

  /// Strings OSC: bytes UTF-8 + al menos un 0, rellenado a múltiplo de 4.
  static void _writeString(BytesBuilder out, String s) {
    final bytes = utf8.encode(s);
    out.add(bytes);
    final pad = 4 - (bytes.length % 4);
    out.add(List<int>.filled(pad, 0));
  }

  /// Devuelve null si el paquete no es un mensaje OSC válido.
  static OscMessage? decode(Uint8List data) {
    try {
      final r = _Reader(data);
      final address = r.string();
      // La consola contesta los pedidos /node con la dirección 'node', sin barra.
      if (!address.startsWith('/') && address != 'node') return null;
      if (r.done) return OscMessage(address);
      final tags = r.string();
      if (!tags.startsWith(',')) return OscMessage(address);
      final args = <Object>[];
      for (final t in tags.substring(1).split('')) {
        switch (t) {
          case 'f':
            args.add(r.float32());
          case 'i':
            args.add(r.int32());
          case 's':
            args.add(r.string());
          case 'b':
            args.add(r.blob());
          default:
            return OscMessage(address, args);
        }
      }
      return OscMessage(address, args);
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() => '$address $args';
}

class _Reader {
  _Reader(this.data) : bd = ByteData.sublistView(data);

  final Uint8List data;
  final ByteData bd;
  int pos = 0;

  bool get done => pos >= data.length;

  String string() {
    final start = pos;
    var end = start;
    while (end < data.length && data[end] != 0) {
      end++;
    }
    if (end >= data.length) throw const FormatException('string OSC sin terminar');
    final s = utf8.decode(data.sublist(start, end), allowMalformed: true);
    final len = end - start;
    pos = start + ((len ~/ 4) + 1) * 4;
    return s;
  }

  double float32() {
    final v = bd.getFloat32(pos);
    pos += 4;
    return v;
  }

  int int32() {
    final v = bd.getInt32(pos);
    pos += 4;
    return v;
  }

  Uint8List blob() {
    final len = int32();
    final out = Uint8List.sublistView(data, pos, pos + len);
    pos += (len + 3) & ~3;
    return out;
  }
}
