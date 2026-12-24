package com.scarecrow.monitor_x18

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Canal "xtation18/archivos" minimal pour Android (le MainActivity.kt d'origine n'est pas publié).
 * Dossier des scènes et nom de l'appareil. Importer / exporter un fichier et le dossier « dehors »
 * ne sont pas faits : l'appli fait comme si on avait annulé.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "xtation18/archivos")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "carpeta" -> result.success(filesDir.absolutePath)
                    "aparato" -> result.success(Build.MODEL)
                    "abrir", "afuera", "elegirAfuera" -> result.success(null)
                    "guardar" -> result.success(false)
                    else -> result.notImplemented()
                }
            }
    }
}
