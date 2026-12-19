import AVFoundation
import CryptoKit
import Flutter
import PDFKit
import Security
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let vaultService = "cn.edu.hbwe.shuichi.vault"
  private let anonDeviceKey = "shuichi_anon_device_seed_v1"

  private var wuPlayer: AVAudioPlayer?
  private var loopPlayer: AVAudioPlayer?
  private var assetRegistrar: FlutterPluginRegistrar?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    assetRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "ShuichiNative")
    registerShuichiChannels(messenger: engineBridge.applicationRegistrar.messenger())
  }

  private func registerShuichiChannels(messenger: FlutterBinaryMessenger) {
    // 1. External URL launcher & anonymous device ID
    let launcherChannel = FlutterMethodChannel(
      name: "cn.edu.hbwe.shuichi/launcher",
      binaryMessenger: messenger
    )
    launcherChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "openExternalUrl":
        let args = call.arguments as? [String: Any]
        let raw = (args?["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let url = URL(string: raw) else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { opened in
            result(opened)
          }
        }
      case "getAnonymousDeviceId":
        result(self.computeAnonymousDeviceId())
      case "pickWebViewFiles":
        // iOS WKWebView handles <input type="file"> natively.
        result([String]())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 2. Hardware-backed iOS Keychain vault (matches Android Keystore vault channel)
    let vaultChannel = FlutterMethodChannel(
      name: "cn.edu.hbwe.shuichi/vault",
      binaryMessenger: messenger
    )
    vaultChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "write":
        let key = (args?["key"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let value = args?["value"] as? String ?? ""
        result(key.isEmpty ? false : self.keychainWrite(key: key, value: value))
      case "read":
        let key = (args?["key"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        result(key.isEmpty ? nil : self.keychainRead(key: key))
      case "readMany":
        let keys = args?["keys"] as? [String] ?? []
        var out: [String: String] = [:]
        for k in keys where !k.isEmpty {
          if let val = self.keychainRead(key: k) {
            out[k] = val
          }
        }
        result(out)
      case "delete":
        let key = (args?["key"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        result(key.isEmpty ? false : self.keychainDelete(key: key))
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 3. WKWebView cookie bridge (including HttpOnly JSESSIONID)
    let cookieChannel = FlutterMethodChannel(
      name: "cn.edu.hbwe.shuichi/cookies",
      binaryMessenger: messenger
    )
    cookieChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "getCookies":
        let rawUrl = args?["url"] as? String ?? ""
        self.getWebViewCookies(urlString: rawUrl, result: result)
      case "setCookies":
        let rawUrl = args?["url"] as? String ?? ""
        let cookies = args?["cookies"] as? [String] ?? []
        let clearFirst = args?["clearFirst"] as? Bool ?? false
        self.setWebViewCookies(
          urlString: rawUrl,
          rawHeaders: cookies,
          clearFirst: clearFirst,
          result: result
        )
      case "clearAllCookies":
        self.clearAllWebViewCookies(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 4. PDF rendering (PDFKit) & local file export/share
    let pdfChannel = FlutterMethodChannel(
      name: "cn.edu.hbwe.shuichi/pdf",
      binaryMessenger: messenger
    )
    pdfChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "renderPdfToImage":
        let pdfPath = args?["pdfPath"] as? String ?? ""
        let outPath = args?["outputImagePath"] as? String ?? ""
        let maxWidth = min(max(args?["maxWidth"] as? Int ?? 1600, 600), 2400)
        if pdfPath.isEmpty || outPath.isEmpty {
          result(false)
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let ok = self.renderPdfFirstPage(
            pdfPath: pdfPath,
            outputPath: outPath,
            maxWidth: CGFloat(maxWidth)
          )
          DispatchQueue.main.async { result(ok) }
        }
      case "openLocalFile":
        let filePath = args?["filePath"] as? String ?? ""
        DispatchQueue.main.async {
          result(self.presentShareSheet(filePath: filePath))
        }
      case "saveToDownloads":
        let filePath = args?["filePath"] as? String ?? ""
        let displayName = args?["displayName"] as? String ?? "shuichi_file.pdf"
        DispatchQueue.global(qos: .userInitiated).async {
          let ok = self.saveFileToDocuments(filePath: filePath, displayName: displayName)
          DispatchQueue.main.async { result(ok) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 5. Haptic ticks & OIIA audio easter egg
    let oiiaChannel = FlutterMethodChannel(
      name: "cn.edu.hbwe.shuichi/oiia",
      binaryMessenger: messenger
    )
    oiiaChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(true)
        return
      }
      switch call.method {
      case "preload":
        self.preloadOiiaAudio()
        result(true)
      case "playWu":
        self.triggerImpact(.medium)
        self.playWuSound()
        result(true)
      case "startLoop":
        self.triggerImpact(.heavy)
        self.startOiiaLoop()
        result(true)
      case "stopLoop":
        self.stopOiiaLoop()
        result(true)
      case "tickVibrate":
        self.triggerSelectionTick()
        result(true)
      case "refreshVibrate":
        self.triggerImpact(.medium)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Keychain Secure Vault

  private func keychainWrite(key: String, value: String) -> Bool {
    guard let data = value.data(using: .utf8) else { return false }
    let baseQuery: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: vaultService,
      kSecAttrAccount as String: key,
    ]
    SecItemDelete(baseQuery as CFDictionary)
    var addQuery = baseQuery
    addQuery[kSecValueData as String] = data
    addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
  }

  private func keychainRead(key: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: vaultService,
      kSecAttrAccount as String: key,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private func keychainDelete(key: String) -> Bool {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: vaultService,
      kSecAttrAccount as String: key,
    ]
    let status = SecItemDelete(query as CFDictionary)
    return status == errSecSuccess || status == errSecItemNotFound
  }

  private func computeAnonymousDeviceId() -> String {
    let seed: String
    if let saved = keychainRead(key: anonDeviceKey), !saved.isEmpty {
      seed = saved
    } else {
      let generated = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
      _ = keychainWrite(key: anonDeviceKey, value: generated)
      seed = generated
    }
    let payload = Data("shuichi-pool-device-v1:\(seed)".utf8)
    let digest = SHA256.hash(data: payload)
    return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
  }

  // MARK: - WKWebView Cookie Bridge

  private func getWebViewCookies(urlString: String, result: @escaping FlutterResult) {
    guard let url = URL(string: urlString), let host = url.host?.lowercased() else {
      result("")
      return
    }
    let reqPath = url.path.isEmpty ? "/" : url.path
    DispatchQueue.main.async {
      WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
        var byName: [String: String] = [:]
        for cookie in cookies {
          let domain = cookie.domain.lowercased()
          let cleanDomain = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
          let hostMatch = host == cleanDomain || host.hasSuffix(".\(cleanDomain)")
          let pathMatch = reqPath.hasPrefix(cookie.path) || cookie.path == "/"
          if hostMatch && pathMatch {
            byName[cookie.name] = cookie.value
          }
        }
        let header = byName.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        result(header)
      }
    }
  }

  private func setWebViewCookies(
    urlString: String,
    rawHeaders: [String],
    clearFirst: Bool,
    result: @escaping FlutterResult
  ) {
    guard let url = URL(string: urlString), let host = url.host else {
      result(false)
      return
    }
    let isSecure = url.scheme?.lowercased() == "https"
    DispatchQueue.main.async {
      let store = WKWebsiteDataStore.default().httpCookieStore
      let applyCookies = {
        let group = DispatchGroup()
        for raw in rawHeaders {
          let segments = raw.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
          guard let pair = segments.first, let eqIdx = pair.firstIndex(of: "=") else { continue }
          let name = String(pair[..<eqIdx]).trimmingCharacters(in: .whitespaces)
          let value = String(pair[pair.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
          if name.isEmpty { continue }

          var path = "/"
          for attr in segments.dropFirst() {
            if attr.lowercased().hasPrefix("path=") {
              let p = String(attr.dropFirst(5)).trimmingCharacters(in: .whitespaces)
              if !p.isEmpty { path = p }
            }
          }

          var props: [HTTPCookiePropertyKey: Any] = [
            .domain: host,
            .path: path,
            .name: name,
            .value: value,
          ]
          if isSecure {
            props[.secure] = "TRUE"
          }
          if let cookie = HTTPCookie(properties: props) {
            group.enter()
            store.setCookie(cookie) {
              group.leave()
            }
          }
        }
        group.notify(queue: .main) {
          result(true)
        }
      }

      if clearFirst {
        store.getAllCookies { existing in
          let delGroup = DispatchGroup()
          for c in existing {
            delGroup.enter()
            store.delete(c) {
              delGroup.leave()
            }
          }
          delGroup.notify(queue: .main) {
            applyCookies()
          }
        }
      } else {
        applyCookies()
      }
    }
  }

  private func clearAllWebViewCookies(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      let store = WKWebsiteDataStore.default().httpCookieStore
      store.getAllCookies { existing in
        let group = DispatchGroup()
        for c in existing {
          group.enter()
          store.delete(c) {
            group.leave()
          }
        }
        group.notify(queue: .main) {
          result(true)
        }
      }
    }
  }

  // MARK: - PDFKit & File Export

  private func renderPdfFirstPage(pdfPath: String, outputPath: String, maxWidth: CGFloat) -> Bool {
    let pdfUrl = URL(fileURLWithPath: pdfPath)
    guard let doc = PDFDocument(url: pdfUrl), let page = doc.page(at: 0) else {
      return false
    }
    let bounds = page.bounds(for: .mediaBox)
    guard bounds.width > 1, bounds.height > 1 else { return false }

    let scale = maxWidth / bounds.width
    let outSize = CGSize(
      width: max(1, (bounds.width * scale).rounded()),
      height: max(1, (bounds.height * scale).rounded())
    )

    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: outSize, format: format)
    let image = renderer.image { ctx in
      UIColor.white.setFill()
      ctx.fill(CGRect(origin: .zero, size: outSize))
      ctx.cgContext.saveGState()
      ctx.cgContext.translateBy(x: 0, y: outSize.height)
      ctx.cgContext.scaleBy(x: scale, y: -scale)
      ctx.cgContext.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
      page.draw(with: .mediaBox, to: ctx.cgContext)
      ctx.cgContext.restoreGState()
    }

    let outUrl = URL(fileURLWithPath: outputPath)
    let lower = outputPath.lowercased()
    let data: Data? = (lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg"))
      ? image.jpegData(compressionQuality: 0.88)
      : image.pngData()
    guard let bytes = data, bytes.count > 1000 else { return false }

    do {
      try FileManager.default.createDirectory(
        at: outUrl.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try bytes.write(to: outUrl, options: .atomic)
      return true
    } catch {
      return false
    }
  }

  private func saveFileToDocuments(filePath: String, displayName: String) -> Bool {
    let srcUrl = URL(fileURLWithPath: filePath)
    guard FileManager.default.fileExists(atPath: srcUrl.path),
      let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    else {
      return false
    }
    let safeName = displayName.replacingOccurrences(
      of: "[\\\\/:*?\"<>|]",
      with: "_",
      options: .regularExpression
    )
    let folder = docsDir.appendingPathComponent("水池", isDirectory: true)
    let destUrl = folder.appendingPathComponent(safeName.isEmpty ? srcUrl.lastPathComponent : safeName)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      if FileManager.default.fileExists(atPath: destUrl.path) {
        try FileManager.default.removeItem(at: destUrl)
      }
      try FileManager.default.copyItem(at: srcUrl, to: destUrl)
      return true
    } catch {
      return false
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
      ?? scenes.flatMap { $0.windows }.first
    var top = keyWindow?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  private func presentShareSheet(filePath: String) -> Bool {
    let fileUrl = URL(fileURLWithPath: filePath)
    guard FileManager.default.fileExists(atPath: fileUrl.path),
      let presenter = topViewController()
    else {
      return false
    }
    let vc = UIActivityViewController(activityItems: [fileUrl], applicationActivities: nil)
    if let popover = vc.popoverPresentationController {
      popover.sourceView = presenter.view
      popover.sourceRect = CGRect(
        x: presenter.view.bounds.midX,
        y: presenter.view.bounds.midY,
        width: 1,
        height: 1
      )
      popover.permittedArrowDirections = []
    }
    presenter.present(vc, animated: true)
    return true
  }

  // MARK: - Haptics & OIIA Audio

  private func triggerSelectionTick() {
    DispatchQueue.main.async {
      let gen = UISelectionFeedbackGenerator()
      gen.prepare()
      gen.selectionChanged()
    }
  }

  private func triggerImpact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
    DispatchQueue.main.async {
      let gen = UIImpactFeedbackGenerator(style: style)
      gen.prepare()
      gen.impactOccurred()
    }
  }

  private func resolveFlutterAssetUrl(_ assetPath: String) -> URL? {
    if let key = assetRegistrar?.lookupKey(forAsset: assetPath),
      let path = Bundle.main.path(forResource: key, ofType: nil)
    {
      return URL(fileURLWithPath: path)
    }
    return nil
  }

  private func configureAmbientAudioSession() {
    try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    try? AVAudioSession.sharedInstance().setActive(true)
  }

  private func preloadOiiaAudio() {
    if wuPlayer == nil, let wuUrl = resolveFlutterAssetUrl("assets/easter_egg/oiia_wu.wav") {
      configureAmbientAudioSession()
      wuPlayer = try? AVAudioPlayer(contentsOf: wuUrl)
      wuPlayer?.prepareToPlay()
    }
  }

  private func playWuSound() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.preloadOiiaAudio()
      self.wuPlayer?.currentTime = 0
      self.wuPlayer?.play()
    }
  }

  private func startOiiaLoop() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.stopOiiaLoop()
      guard let loopUrl = self.resolveFlutterAssetUrl("assets/easter_egg/oiia_loop.ogg") else {
        return
      }
      self.configureAmbientAudioSession()
      if let player = try? AVAudioPlayer(contentsOf: loopUrl) {
        player.numberOfLoops = -1
        player.prepareToPlay()
        player.play()
        self.loopPlayer = player
      }
    }
  }

  private func stopOiiaLoop() {
    DispatchQueue.main.async { [weak self] in
      self?.loopPlayer?.stop()
      self?.loopPlayer = nil
    }
  }
}
