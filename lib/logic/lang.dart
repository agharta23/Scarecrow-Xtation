/// Español o inglés. Lo elige el usuario en la pantalla de entrada o en el menú.
///
/// En las pantallas: `t('Guardar', 'Save')`. Los nombres que viven en constantes (perillas, efectos,
/// pestañas) están escritos en español y salen por [term]. En inglés van las palabras de X AIR Edit y
/// de Mixing Station, no traducciones (el autor, 2026-12-23: "no quiero traducciones tontas").
library;

import 'package:flutter/foundation.dart';

part 'lang_fr.dart';

abstract final class Lang {
  /// 'es', 'en' o 'fr'. Al cambiar se arma de nuevo toda la app (ver `main.dart`): no queda nada en el otro idioma.
  static final ValueNotifier<String> current = ValueNotifier('es');
  static String get code => current.value;
  static set code(String c) => current.value = (c == 'en' || c == 'fr') ? c : 'es';
  static bool get english => current.value == 'en';
  static bool get french => current.value == 'fr';
  static set english(bool on) => current.value = on ? 'en' : 'es';

  /// El de fábrica, según el idioma del aparato.
  static String codeFor(String languageCode) => switch (languageCode) {
    'es' => 'es',
    'fr' => 'fr',
    _ => 'en',
  };
  static bool isEnglishFor(String languageCode) => codeFor(languageCode) == 'en';
}

String t(String es, String en) => Lang.french ? _french(es, en) : (Lang.english ? en : es);

final Map<String, String> _frCache = {};
List<(RegExp, String)>? _frPatterns;

/// El texto en francés: directo, o por su molde ('Conectada a {0}' -> 'Connectée à {0}'). Si no está, va en inglés.
String _french(String es, String en) {
  final exact = _frExact[es];
  if (exact != null) return exact;
  final cached = _frCache[es];
  if (cached != null) return cached;
  final patterns = _frPatterns ??= [
    for (final (from, to) in _frTemplates)
      (
        RegExp('^${from.split(RegExp(r'\{\d+\}')).map(RegExp.escape).join('(.*?)')}\$', dotAll: true),
        to,
      ),
  ];
  var out = en;
  for (final (re, to) in patterns) {
    final m = re.firstMatch(es);
    if (m == null) continue;
    out = to.replaceAllMapped(RegExp(r'\{(\d+)\}'), (x) {
      final i = int.parse(x[1]!) + 1;
      return i <= m.groupCount ? (m[i] ?? '') : '';
    });
    break;
  }
  if (_frCache.length > 3000) _frCache.clear();
  _frCache[es] = out;
  return out;
}

/// El nombre en el idioma elegido. [path] distingue los que cambian según el control.
String term(String es, [String path = '']) {
  if (Lang.french) {
    return frenchTerms['$path|$es'] ?? frenchTerms[es] ?? englishTerms['$path|$es'] ?? englishTerms[es] ?? es;
  }
  return Lang.english ? englishTerms['$path|$es'] ?? englishTerms[es] ?? es : es;
}

/// Lo mismo que [term], para donde ese nombre ya está usado.
String tagName(String tag) => term(tag);

/// Nombres de fábrica (capas y subgrupos) que se cambian solos al cambiar de idioma, si nadie los renombró.
const factoryNames = {
  'Canales': 'Channels',
  'Subgrupos': 'Subgroups',
  'Salidas': 'Buses',
  'Todos': 'All',
  'Grupo 1': 'Group 1',
  'Grupo 2': 'Group 2',
  'Grupo 3': 'Group 3',
  'Grupo 4': 'Group 4',
};

String factoryName(String name) {
  for (final e in factoryNames.entries) {
    final fr = frenchFactoryNames[e.key];
    if (name == e.key || name == e.value || name == fr) {
      return Lang.french ? (fr ?? e.key) : (Lang.english ? e.value : e.key);
    }
  }
  return name;
}

const englishTerms = {
  // Previo, puerta y compresor
  'GANANCIA': 'GAIN',
  'MODO': 'MODE',
  'UMBRAL': 'THRESH',
  'RANGO': 'RANGE',
  'ATAQUE': 'ATTACK',
  'FILTRO': 'FILTER',
  'FRECUENCIA': 'FREQ',
  'LA ABRE': 'KEY SOURCE',
  'PROPIO': 'SELF',
  'PICO': 'PEAK',
  'CURVA': 'ENV',
  'RODILLA': 'KNEE',
  'dyn/mgain|SALIDA': 'GAIN',
  'MEZCLA': 'MIX',
  'TIPO': 'TYPE',
  'TIPO DE EQ': 'EQ MODE',
  'PARAMÉTRICO': 'PEQ',
  'GRÁFICO': 'GEQ',
  'TRUE EQ': 'TEQ',
  'Low cut': 'Low Cut',
  'Puerta': 'Gate',
  'Compresor': 'Comp',
  'EQ gráfico': 'Graphic EQ',
  'Envíos': 'Sends',
  'NINGUNO': 'NONE',
  // Efectos
  'MODULACIÓN': 'MODULATION',
  'COMBINADOS': 'COMBINED',
  'COMPRESORES Y DINÁMICA': 'DYNAMICS',
  'ECUALIZADORES': 'EQUALIZERS',
  'COLOR Y SATURACIÓN': 'COLOR & SATURATION',
  'TIEMPO': 'TIME',
  'LOW CUT': 'LOW CUT',
  'HIGH CUT': 'HIGH CUT',
  'NIVEL': 'LEVEL',
  'FASE': 'PHASE',
  'SALIDA': 'OUTPUT',
  'ENTRADA': 'INPUT',
  'ACTIVO': 'ON',
  'TAMAÑO': 'SIZE',
  'DAMPING': 'DAMP',
  'DIFUSIÓN': 'DIFF',
  'MULT GRAVE': 'BASS MULT',
  'MULT AGUDO': 'HI MULT',
  'APERTURA': 'SPREAD',
  'FORMA': 'SHAPE',
  'MOD VEL': 'MOD SPEED',
  'MOD PROF': 'MOD DEPTH',
  'COLA': 'TAIL GAIN',
  'CRUCE': 'XOVER',
  'POSICIÓN': 'POSITION',
  'DENSIDAD': 'DENSITY',
  'CONGELAR': 'FREEZE',
  'SUBIDA': 'RISE',
  'ECO IZQ': 'ECHO L',
  'ECO DER': 'ECHO R',
  'FEED ECO IZQ': 'ECHO FEED L',
  'FEED ECO DER': 'ECHO FEED R',
  'REFL IZQ': 'REFL L',
  'REFL DER': 'REFL R',
  'NIVEL REFL': 'ER LEVEL',
  'NIVEL REFL I': 'REFL GAIN L',
  'NIVEL REFL D': 'REFL GAIN R',
  'VELOCIDAD': 'SPEED',
  'PROFUNDIDAD': 'DEPTH',
  'ONDA': 'WAVE',
  'FIGURA': 'PATTERN',
  'FIGURA IZQ': 'FACTOR L',
  'FIGURA DER': 'FACTOR R',
  'FIGURA A': 'FACTOR A',
  'FIGURA B': 'FACTOR B',
  'FIGURA C': 'FACTOR C',
  'OFFSET I/D': 'OFFSET L/R',
  'FEEDBACK IZQ': 'FEED L',
  'FEEDBACK DER': 'FEED R',
  'CRUZADO': 'X-FEED',
  'SECO': 'DRY',
  'PANEO': 'PAN',
  'PANEO A': 'PAN A',
  'PANEO B': 'PAN B',
  'GAN A': 'GAIN A',
  'GAN B': 'GAIN B',
  'GAN C': 'GAIN C',
  'PROF IZQ': 'WIDTH L',
  'PROF DER': 'WIDTH R',
  'DELAY IZQ': 'DELAY L',
  'DELAY DER': 'DELAY R',
  'RESONANCIA': 'RESO',
  'ETAPAS': 'STAGES',
  'ENVOLVENTE': 'ENV MOD',
  'TECLA 1': 'MODE 1',
  'TECLA 2': 'MODE 2',
  'TECLA 3': 'MODE 3',
  'TECLA 4': 'MODE 4',
  'POLOS': 'POLES',
  'VEL LENTA': 'LO SPEED',
  'VEL RÁPIDA': 'HI SPEED',
  'ACELERACIÓN': 'ACCEL',
  'DISTANCIA': 'DISTANCE',
  'GIRA': 'RUN',
  'PARADO': 'STOP',
  'LENTA': 'SLOW',
  'RÁPIDA': 'FAST',
  'ENV VEL': 'ENV SPEED',
  'ENV PROF': 'ENV DEPTH',
  'SEÑAL': 'DIRECT',
  'OCTAVA -1': 'OCT 1',
  'OCTAVA -2': 'OCT 2',
  'RUTEO': 'ROUTING',
  'TODO': 'MASTER',
  'SOLO BANDA': 'BAND SOLO',
  'AUTO REL': 'AUTO REL',
  'SBC VEL': 'SBC SPEED',
  'CRUCES': 'XOVER',
  'PENDIENTE': 'SLOPE',
  'MEDIDOR': 'METER',
  'UMB GRAVE': 'THR LOW',
  'UMB M GRAVE': 'THR LO-MID',
  'UMB MEDIO': 'THR MID',
  'UMB M AGUDO': 'THR HI-MID',
  'UMB AGUDO': 'THR HIGH',
  'GAN GRAVE': 'LO GAIN',
  'GAN M GRAVE': 'GAIN LO-MID',
  'GAN MEDIO': 'GAIN MID',
  'GAN M AGUDO': 'GAIN HI-MID',
  'GAN AGUDO': 'HI GAIN',
  'TRABA GRAVE': 'LOCK LOW',
  'TRABA M GRAVE': 'LOCK LO-MID',
  'TRABA MEDIO': 'LOCK MID',
  'TRABA M AGUDO': 'LOCK HI-MID',
  'TRABA AGUDO': 'LOCK HIGH',
  'REALCE GRAVE': 'LO BOOST',
  'FREC GRAVE': 'LO FREQ',
  'ATEN GRAVE': 'LO ATT',
  'ANCHO AGUDO': 'HI WIDTH',
  'REALCE AGUDO': 'HI BOOST',
  'FREC AGUDO': 'HI FREQ',
  'ATEN AGUDO': 'HI ATT',
  'FREC ATEN': 'ATT FREQ',
  'TRAFO': 'TRANSFORMER',
  'FREC MEDIO': 'MID FREQ',
  'CORTE MEDIO': 'MID CUT',
  'REDUCCIÓN': 'PEAK REDUCTION',
  'GRAVES': 'BASS',
  'MEDIOS': 'MID',
  'Q MEDIO': 'MID Q',
  'AGUDOS': 'HIGH',
  'AFINACIÓN': 'TUNE',
  'RELLENO': 'ZERO FILL',
  'TIMBRE': 'TIMBRE',
  'ARMÓNICOS': 'HARMONICS',
  'PROCESO': 'PROCESS',
  'CAJA': 'CABINET',
  'PARES': 'EVEN',
  'IMPARES': 'ODD',
  'SEMITONOS': 'SEMITONES',
  'GRAVE A': 'LO A',
  'AGUDO A': 'HI A',
  'GRAVE B': 'LO B',
  'AGUDO B': 'HI B',
  'VOZ A': 'VOICE A',
  'VOZ B': 'VOICE B',
  'VOZ': 'VOICE',
  'MASC': 'MALE',
  'GRAVE I/M': 'LO L/M',
  'AGUDO I/M': 'HI L/M',
  'GRAVE D/S': 'LO R/S',
  'AGUDO D/S': 'HI R/S',
  'LINK ST': 'STEREO LINK',
  'PANEO MONO': 'MONO PAN',
  'PANEO ST': 'STEREO PAN',
  'SHELF GAN': 'SHELF GAIN',
  'SHELF FREC': 'SHELF FREQ',
  'APERTURA ST': 'ST SPREAD',
  'APERTURA LMF': 'LMF SPREAD',
  'DIST CENTRO': 'CENTER DIST',
  // Aspecto
  'GRAFITO': 'GRAPHITE',
  'NEGRO': 'BLACK',
  'ACERO': 'STEEL',
  'AZUL NOCHE': 'MIDNIGHT BLUE',
  'NOGAL': 'WALNUT',
  'DE COLOR': 'COLORED',
  'NEGRAS': 'BLACK',
  'ANALÓGICA': 'ANALOG',
  'CLÁSICA': 'CLASSIC',
  'NEÓN': 'NEON',
  // Bloques de la pantalla
  'Los faders de la capa elegida.': 'Faders of the selected layer.',
  'TECLAS': 'BUTTONS',
  'Todas las teclas juntas: mezclas, capas, FINO, TAP…': 'All the buttons together: mixes, layers, FINE, TAP…',
  'EQ GRANDE': 'BIG EQ',
  'El EQ del último canal que tocaste, para moverlo con el dedo.':
      'EQ of the selected channel, to adjust with your finger.',
  'ESPECTRO': 'RTA',
  'Lo que suena en el último canal que tocaste.': 'What is playing on the selected channel.',
  'BOTONES': 'SHORTCUTS',
  'La fila de botones de atajo.': 'The row of shortcut buttons.',
  'PUERTA Y COMP': 'GATE & COMP',
  'La puerta y el compresor del último canal que tocaste, en grande.':
      'Gate and compressor of the selected channel, big.',
  'TAP GRANDE': 'BIG TAP',
  'Un botón TAP enorme para marcar el tempo del delay.': 'A huge TAP button to set the delay tempo.',
  'MEZCLAS': 'MIXES',
  'Las teclas de las mezclas: LR, Mix 1-6, envíos a efectos y GAIN.': 'Mix buttons: LR, Mix 1-6, FX sends and GAIN.',
  'CAPAS': 'LAYERS',
  'Las teclas de las capas de canales.': 'Channel layer buttons.',
  'CONTROLES': 'CONTROLS',
  'FINO, MUTE, VER, GRUPOS, EFECTOS y TAP.': 'FINE, MUTE, VIEW, GROUPS, FX and TAP.',
  'LOGO Y MENÚ': 'LOGO & MENU',
  'El espantapájaros y el menú de tres puntos (desde ahí se vuelve a este editor).':
      'The scarecrow and the three-dot menu (it takes you back to this editor).',
  'MOVER Y TAMAÑO': 'MOVE & RESIZE',
  'SOLO MOVER': 'MOVE ONLY',
  'SOLO TAMAÑO': 'RESIZE ONLY',
  // Tira y teclas
  'Ganancia': 'Gain',
  'Paneo': 'Pan',
  'FINO: faders más lentos': 'FINE: slower faders',
  'MUTE: traba los mutes': 'MUTE: locks the mutes',
  'GRUPOS: muestra u oculta los subgrupos en el mixer': 'GROUPS: shows or hides subgroups in the mixer',
  'VER: cantidad de tiras': 'VIEW: number of strips',
  'GAIN: los faders pasan a ser ganancias': 'GAIN: gain on faders',
  'EFECTOS: panel de los 4 efectos': 'FX: panel with the 4 effects',
  // Pestañas y escenas
  'GRABAR': 'RECORDER',
  'ESCENAS': 'SCENES',
  'PREVIO': 'PREAMP',
  'PUERTA': 'GATE',
  'ENVÍOS': 'SENDS',
  'CANAL': 'CHANNEL',
  'PESO': 'WEIGHT',
  'NOMBRES': 'NAMES',
  'GANANCIAS Y 48V': 'GAIN & 48V',
  'EQ, COMP, PUERTA': 'EQ, COMP, GATE',
  'FADERS Y ENVÍOS': 'FADERS & SENDS',
  'EFECTOS': 'EFFECTS',
  'LINKS Y AUTOMIX': 'LINKS & AUTOMIX',
  // Qué es cada aparato
  'MAESTRO': 'MASTER',
  'PANTALLA': 'DISPLAY',
  'COMPLETO': 'FULL',
  // Avisos que vienen de Android o de Windows
  'Este aparato no tiene selector de archivos.': 'This device has no file picker.',
  'El archivo es demasiado grande.': 'The file is too large.',
  'Windows no dejó leer el archivo.': 'Windows couldn\'t read the file.',
  'Windows no dejó guardar ahí.': 'Windows couldn\'t save there.',
};
