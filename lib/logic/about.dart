import 'lang.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// La misma que en pubspec.yaml (hay una prueba que lo controla).
const appVersion = '1.0.0';

/// Las letras de la app no vienen en los paquetes: su licencia se agrega a mano.
void addFontLicenses() => LicenseRegistry.addLicense(() async* {
  final ofl = await rootBundle.loadString('assets/licencias/OFL.txt');
  yield LicenseEntryWithLineBreaks(
    [t('Oswald (letra)', 'Oswald (font)')],
    'Copyright 2016 The Oswald Project Authors (https://github.com/googlefonts/OswaldFont)\n\n$ofl',
  );
  yield LicenseEntryWithLineBreaks(
    [t('Share Tech Mono (letra)', 'Share Tech Mono (font)')],
    'Copyright (c) 2012, Carrois Type Design, Ralph du Carrois (www.carrois.com), '
        "with Reserved Font Name 'Share'\n\n$ofl",
  );
});

void showAbout(BuildContext context) => showLicensePage(
  context: context,
  applicationName: 'Scarecrow Xtation',
  applicationVersion: t('Versión $appVersion', 'Version $appVersion'),
  applicationIcon: Image.asset('assets/logo_header.png', height: 90),
  applicationLegalese:
      t('Basado en Scarecrow Xtation, de Scarecrow. Versión modificada: se le agregó un antilarsen '
      '(Aux 1 a 4 y Main), portado del programa de Guillaume Celicourt.\n\n'
      'Hecha por Scarecrow. Es gratis.\n\n'
      'App independiente, sin relación con Behringer, Midas ni Music Tribe. '
      'Los nombres de consolas son de sus dueños.\n\n'
      'Se usa bajo tu responsabilidad y sin garantía: el autor no responde por daños a equipos, parlantes o audición, ni por pérdidas de datos.\n\n'
      'Abajo están las licencias de las piezas de otros que usa.', 'Based on Scarecrow Xtation, by Scarecrow. Modified '
      'version: an anti-feedback module (Aux 1-4 and Main) was added, ported from Guillaume Celicourt\'s program.\n\n'
      'Made by Scarecrow. It\'s free.\n\n'
      'Independent app, not affiliated with Behringer, Midas or Music Tribe. '
      'Mixer names belong to their owners.\n\n'
      'Use it at your own risk, with no warranty: the author is not liable for damage to equipment, speakers or hearing, or for loss of data.\n\n'
      'Licenses for the third-party components it uses are listed below.'),
);
