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
  applicationName: 'Xtation 18',
  applicationVersion: t('Versión $appVersion', 'Version $appVersion'),
  applicationIcon: Image.asset('assets/logo_header.png', height: 90),
  applicationLegalese:
      t('Hecha por Scarecrow. Es gratis.\n\n'
      'App independiente, sin relación con Behringer, Midas ni Music Tribe. '
      'Los nombres de consolas son de sus dueños.\n\n'
      'Abajo están las licencias de las piezas de otros que usa.', 'Made by Scarecrow. It\'s free.\n\n'
      'Independent app, not affiliated with Behringer, Midas or Music Tribe. '
      'Mixer names belong to their owners.\n\n'
      'Licenses for the third-party components it uses are listed below.'),
);
