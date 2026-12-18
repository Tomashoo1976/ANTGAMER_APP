import Flutter
import UIKit
import CoreNFC

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, NFCNDEFReaderSessionDelegate {
  private var channel: FlutterMethodChannel?
  private var nfcSession: NFCNDEFReaderSession?
  private var pendingNfcResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let ch = FlutterMethodChannel(
      name: "hcm111z/deeplink",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel = ch
    ch.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getInitialLink":
        // A 方案：iOS 没有系统 NDEF 自动拉起，初始深链为空；
        // 以后切 B 方案（Universal Link）时在这里返回待处理的 URL。
        result(nil)
      case "getVersion":
        result(self?.appVersion() ?? "")
      case "startNfcScan":
        self?.startNfcScan(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func appVersion() -> String {
    let info = Bundle.main.infoDictionary
    let v = info?["CFBundleShortVersionString"] as? String ?? "1.1.0"
    let b = info?["CFBundleVersion"] as? String ?? "2"
    return "v\(v) (\(b))"
  }

  // MARK: - NFC（A 方案：App 内主动读 NDEF URI）

  private func startNfcScan(result: @escaping FlutterResult) {
    guard pendingNfcResult == nil else {
      result(FlutterError(code: "BUSY", message: "正在读取 NFC，请稍候", details: nil))
      return
    }
    guard NFCNDEFReaderSession.readingAvailable else {
      result(FlutterError(code: "UNAVAILABLE", message: "此设备不支持 NFC 读取", details: nil))
      return
    }
    pendingNfcResult = result
    let session = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: false)
    session.alertMessage = "请将手机靠近显示器的 NFC 标签"
    nfcSession = session
    session.begin()
  }

  private func finishNfc(uri: String?, message: String?) {
    let r = pendingNfcResult
    pendingNfcResult = nil
    nfcSession = nil
    guard let r = r else { return }
    DispatchQueue.main.async {
      if let uri = uri {
        r(uri)
      } else {
        r(FlutterError(code: "NFC", message: message ?? "读取 NFC 失败", details: nil))
      }
    }
  }

  private func firstUri(from message: NFCNDEFMessage?) -> String? {
    guard let message = message else { return nil }
    for record in message.records {
      if let url = record.wellKnownTypeURIPayload() {
        return url.absoluteString
      }
    }
    return nil
  }

  func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
    // 只有还在等待结果时（用户取消/超时等）才回报错误；成功路径已经提前 finishNfc。
    if pendingNfcResult != nil {
      finishNfc(uri: nil, message: error.localizedDescription)
    }
  }

  func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
    let uri = firstUri(from: messages.first)
    finishNfc(uri: uri, message: uri == nil ? "标签里没有 URI 记录" : nil)
    session.invalidate()
  }

  func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
    if tags.count > 1 {
      session.alertMessage = "检测到多个标签，请移开多余的标签"
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
        session.restartPolling()
      }
      return
    }
    guard let tag = tags.first else { return }
    session.connect(to: tag) { [weak self] error in
      if error != nil {
        session.alertMessage = "连接标签失败，请重试"
        session.restartPolling()
        return
      }
      tag.queryNDEFStatus { status, _, statusError in
        if statusError != nil || status == NFCNDEFStatus.notSupported {
          session.alertMessage = "标签不支持 NDEF，请重试"
          session.restartPolling()
          return
        }
        tag.readNDEF { message, readError in
          if readError != nil {
            session.alertMessage = "读取标签失败，请重试"
            session.restartPolling()
            return
          }
          let uri = self?.firstUri(from: message)
          session.alertMessage = uri != nil ? "读取成功" : "未找到 URI 记录"
          self?.finishNfc(uri: uri, message: uri == nil ? "标签里没有 URI 记录" : nil)
          session.invalidate()
        }
      }
    }
  }
}
