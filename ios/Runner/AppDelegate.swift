import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var files: FilesChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    files = FilesChannel(messenger: engineBridge.applicationRegistrar.messenger())
  }
}

/// Lo mismo que MainActivity.kt en Android: carpeta, abrir y guardar escenas, nombre del aparato.
/// Suma "buscar": preguntarle a cada dirección del Wi-Fi (ver lib/osc/scan.dart).
class FilesChannel: NSObject, UIDocumentPickerDelegate {
  private let channel: FlutterMethodChannel
  private var waiting: FlutterResult?
  private var saving: URL?
  private var pickingFolder = false
  /// La carpeta de afuera: el permiso dura mientras se la tenga abierta.
  private var outside: URL?
  private static let bookmark = "carpetaAfuera"
  private static let limit = 1_000_000

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "xtation18/archivos", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "carpeta":
      do {
        let dir = try FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        result(dir.path)
      } catch {
        fail(result, error.localizedDescription)
      }
    case "aparato":
      result(UIDevice.current.name)
    case "abrir":
      present(UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true), result)
    case "guardar":
      // El nombre ya viene sin barras (SceneLibrary.cleanName), pero acá también es una ruta.
      let name = (args["nombre"] as? String ?? "Escena.scn").replacingOccurrences(of: "/", with: "-")
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
      do {
        try (args["texto"] as? String ?? "").write(to: url, atomically: true, encoding: .utf8)
      } catch {
        fail(result, error.localizedDescription)
        return
      }
      if present(UIDocumentPickerViewController(forExporting: [url], asCopy: true), result) {
        saving = url
      }
    case "afuera":
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let url = FilesChannel.remembered()
        DispatchQueue.main.async {
          self?.keep(url)
          result(url?.path)
        }
      }
    case "elegirAfuera":
      if present(UIDocumentPickerViewController(forOpeningContentTypes: [.folder]), result) {
        pickingFolder = true
      }
    case "buscar":
      guard let data = (args["datos"] as? FlutterStandardTypedData)?.data,
        let to = args["a"] as? [String], let port = args["puerto"] as? Int
      else {
        result([])
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let answers = FilesChannel.ask(data, to, UInt16(truncatingIfNeeded: port))
        DispatchQueue.main.async { result(answers) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func fail(_ result: FlutterResult, _ message: String) {
    result(FlutterError(code: "archivos", message: message, details: nil))
  }

  // MARK: - Abrir y guardar

  @discardableResult
  private func present(_ picker: UIDocumentPickerViewController, _ result: @escaping FlutterResult) -> Bool {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    guard var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else {
      fail(result, "Este aparato no tiene selector de archivos.")
      return false
    }
    while let next = top.presentedViewController { top = next }
    finish(nil)
    waiting = result
    picker.delegate = self
    top.present(picker, animated: true)
    return true
  }

  private func finish(_ value: Any?) {
    let result = waiting
    waiting = nil
    if let url = saving { try? FileManager.default.removeItem(at: url) }
    saving = nil
    pickingFolder = false
    result?(value)
  }

  // MARK: - Carpeta fuera de la app

  /// La que se eligió otra vez, ya con permiso para usarla. nil = ninguna, o ya no está.
  private static func remembered() -> URL? {
    guard let data = UserDefaults.standard.data(forKey: bookmark) else { return nil }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
      url.startAccessingSecurityScopedResource()
    else { return nil }
    if stale, let fresh = try? url.bookmarkData() {
      UserDefaults.standard.set(fresh, forKey: bookmark)
    }
    return url
  }

  private func keep(_ url: URL?) {
    outside?.stopAccessingSecurityScopedResource()
    outside = url
  }

  private func useFolder(_ url: URL) {
    guard url.startAccessingSecurityScopedResource() else {
      finish(FlutterError(code: "archivos", message: "iOS no dio permiso para esa carpeta.", details: nil))
      return
    }
    do {
      UserDefaults.standard.set(try url.bookmarkData(), forKey: FilesChannel.bookmark)
      keep(url)
      finish(url.path)
    } catch {
      url.stopAccessingSecurityScopedResource()
      finish(FlutterError(code: "archivos", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else {
      finish(nil)
      return
    }
    if saving != nil {
      finish(true)
      return
    }
    if pickingFolder {
      useFolder(url)
      return
    }
    // Es una copia que hizo el sistema: se lee y se borra.
    defer { try? FileManager.default.removeItem(at: url) }
    do {
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      if size > FilesChannel.limit {
        finish(FlutterError(code: "archivos", message: "El archivo es demasiado grande.", details: nil))
        return
      }
      let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
      finish(["nombre": url.lastPathComponent, "texto": text])
    } catch {
      finish(FlutterError(code: "archivos", message: error.localizedDescription, details: nil))
    }
  }

  // MARK: - Preguntar por la red

  /// Manda [data] a cada dirección, dos vueltas, y junta lo que contestan. Una dirección donde no hay nadie
  /// da error y no importa: se sigue con la próxima.
  private static func ask(_ data: Data, _ to: [String], _ port: UInt16) -> [[String: Any]] {
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    if fd < 0 { return [] }
    defer { close(fd) }
    _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    let packet = [UInt8](data)
    var answers: [[String: Any]] = []
    var seen = Set<String>()

    func read() {
      var buffer = [UInt8](repeating: 0, count: 65536)
      while true {
        var from = sockaddr_in()
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &from) {
          $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            recvfrom(fd, &buffer, buffer.count, 0, $0, &size)
          }
        }
        if n <= 0 { return }
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &from.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
        let ip = String(cString: text)
        if !seen.insert(ip).inserted { continue }
        answers.append([
          "ip": ip,
          "puerto": Int(UInt16(bigEndian: from.sin_port)),
          "datos": FlutterStandardTypedData(bytes: Data(buffer[0..<n])),
        ])
      }
    }

    for _ in 0..<2 {
      for (i, ip) in to.enumerated() {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        if inet_pton(AF_INET, ip, &address.sin_addr) != 1 { continue }
        _ = withUnsafePointer(to: &address) {
          $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
          }
        }
        // De a poquito, para no llenar la salida del Wi-Fi.
        if i % 16 == 15 {
          usleep(5000)
          read()
        }
      }
      for _ in 0..<14 {
        usleep(50000)
        read()
      }
    }
    return answers
  }
}
