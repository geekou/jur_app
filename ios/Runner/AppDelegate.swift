import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pendingExport: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "juriona/document_export",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "save" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self, self.pendingExport == nil,
        let args = call.arguments as? [String: Any], let path = args["path"] as? String,
        let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
          .filter({ $0.activationState == .foregroundActive }).flatMap({ $0.windows })
          .first(where: { $0.isKeyWindow }),
        var presenter = window.rootViewController
      else {
        result(FlutterError(code: "EXPORT_UNAVAILABLE", message: "Cannot start file export", details: nil))
        return
      }
      while let presented = presenter.presentedViewController {
        presenter = presented
      }
      let picker = UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: path)], asCopy: true)
      picker.delegate = self
      picker.isModalInPresentation = true
      self.pendingExport = result
      presenter.present(picker, animated: true)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finishExport(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishExport(false)
  }

  private func finishExport(_ saved: Bool) {
    let result = pendingExport
    pendingExport = nil
    result?(saved)
  }
}
