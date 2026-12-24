import 'dart:io';
import 'dart:typed_data';

import '../logic/scenes.dart';

/// iPhone y iPad no dejan mandar ni escuchar avisos generales (broadcast) sin un permiso especial de Apple, y
/// con Dart un solo envío fallido cierra la conexión. Por eso ahí se le pregunta a cada dirección de la red, una
/// por una, desde el sistema (`AppDelegate.swift`, método "buscar").
class Scan {
  /// null = este sistema usa los avisos generales, como siempre (Android y PC).
  static Future<List<Datagram>> Function(Uint8List packet, List<String> to, int port)? ask;

  static Future<List<Datagram>> native(Uint8List packet, List<String> to, int port) async {
    try {
      final r = await SceneLibrary.channel
          .invokeListMethod<Map<Object?, Object?>>('buscar', {'datos': packet, 'a': to, 'puerto': port});
      return [
        for (final m in r ?? const <Map<Object?, Object?>>[])
          Datagram(m['datos']! as Uint8List, InternetAddress(m['ip']! as String), m['puerto']! as int),
      ];
    } catch (_) {
      return const []; // sin red o sin permiso: como si nadie contestara
    }
  }

  /// Todas las direcciones de la red de [ip] (las redes de casa y de consola son de 254).
  static List<String> neighbours(String ip) {
    if (!ip.contains('.')) return const [];
    final net = ip.substring(0, ip.lastIndexOf('.'));
    return [
      for (var n = 1; n < 255; n++)
        if ('$net.$n' != ip) '$net.$n',
    ];
  }

  /// Las del Wi-Fi (en…) y las de compartir internet (bridge…). Por los datos del teléfono no sale nada.
  static Future<List<String>> everyone() async {
    try {
      return [
        for (final net in await NetworkInterface.list(type: InternetAddressType.IPv4))
          if (net.name.startsWith('en') || net.name.startsWith('bridge'))
            for (final a in net.addresses) ...neighbours(a.address),
      ];
    } catch (_) {
      return const [];
    }
  }
}
