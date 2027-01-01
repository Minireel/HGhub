import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var channel: FlutterMethodChannel!

  @objc private func syncFullscreen() {
    channel.invokeMethod("fullscreenChanged", arguments: styleMask.contains(.fullScreen))
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    channel = FlutterMethodChannel(name: "hghub/window",
                                   binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let window = self, call.method == "fullscreen", let full = call.arguments as? Bool else {
        result(FlutterMethodNotImplemented)
        return
      }
      if window.styleMask.contains(.fullScreen) != full {
        window.toggleFullScreen(nil)
      }
      result(nil)
    }
    for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(syncFullscreen), name: name, object: self)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
