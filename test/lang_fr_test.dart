import 'package:flutter_test/flutter_test.dart';
import 'package:monitor_x18/logic/lang.dart';

void main() {
  test('l’appli en français', () {
    Lang.code = 'fr';
    expect(t('Guardar', 'Save'), 'Enregistrer');
    const ip = '192.168.1.5';
    expect(t('Conectada a $ip', 'Connected to $ip'), 'Connectée à 192.168.1.5');
    expect(t('Borrar "Voz"', 'Delete "Voz"'), 'Supprimer « Voz »');
    expect(t('Texto que no existe', 'Missing text'), 'Missing text'); // pas traduit : en anglais
    expect(term('GANANCIA'), 'GAIN'); // les noms de réglages restent ceux des consoles
    expect(term('ESCENAS'), 'SCÈNES');
    expect(factoryName('Canales'), 'Voies');
    Lang.code = 'es';
    expect(factoryName('Voies'), 'Canales');
    expect(t('Guardar', 'Save'), 'Guardar');
    Lang.code = 'en';
    expect(factoryName('Voies'), 'Channels');
    expect(t('Guardar', 'Save'), 'Save');
  });
}
