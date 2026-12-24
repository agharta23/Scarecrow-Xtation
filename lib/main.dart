import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'logic/app_state.dart';
import 'logic/frame_stats.dart';
import 'logic/lang.dart';
import 'logic/look.dart';
import 'logic/ui_config.dart';
import 'osc/scan.dart';
import 'screens/connect_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/mix_screen.dart';
import 'screens/mode_screen.dart';
import 'skin/baked.dart';
import 'logic/about.dart';
import 'skin/pixel_scroll.dart';
import 'skin/skin.dart';
import 'x18/x18_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Pantalla completa: las barras de Android se comen un 13 % del alto de la tablet.
  // Vuelven deslizando desde el borde.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  FrameStats.start();
  addFontLicenses();
  UiConfig.pc = Platform.isWindows;
  if (Platform.isIOS) Scan.ask = Scan.native;
  final state = AppState(X18Client());
  Lang.english = Lang.isEnglishFor(PlatformDispatcher.instance.locale.languageCode);
  state.config = UiConfig.defaults(); // de fábrica, en ese idioma
  await state.load();
  runApp(MonitorApp(state: state));
}

class MonitorApp extends StatefulWidget {
  const MonitorApp({super.key, required this.state});
  final AppState state;

  @override
  State<MonitorApp> createState() => _MonitorAppState();
}

class _MonitorAppState extends State<MonitorApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Otra skin u otro color: las imágenes guardadas de chapas, teclas y tapas se rehacen.
    Look.current.addListener(Baked.refreshAll);
    Lang.current.addListener(Baked.refreshAll);
  }

  @override
  void dispose() {
    Look.current.removeListener(Baked.refreshAll);
    Lang.current.removeListener(Baked.refreshAll);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Al volver de bloquear el teléfono, renovar la conexión y releer valores.
    if (s == AppLifecycleState.paused) widget.state.saveOutside();
    if (s != AppLifecycleState.resumed) return;
    Baked.refreshAll();
    widget.state.resume();
  }

  @override
  Widget build(BuildContext context) {
    final home = ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) => widget.state.console == null
          ? ConnectScreen(state: widget.state)
          : widget.state.watching.isNotEmpty
          ? SecondScreen(state: widget.state)
          : widget.state.access == null
          ? ModeScreen(state: widget.state)
          : MixScreen(state: widget.state),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([Look.current, Lang.current]),
      builder: (_, __) => MaterialApp(
        key: ValueKey(Lang.english),
        title: 'Scarecrow Xtation',
        debugShowCheckedModeBanner: false,
        theme: Skin.theme(),
        scrollBehavior: const PlainScroll(),
        home: home,
      ),
    );
  }
}
