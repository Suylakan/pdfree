import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // Windows'taki gibi geniş açılır: araç çubuğundaki bütün araçlar görünsün.
    let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 820)
    self.setContentSize(NSSize(width: min(1280, screen.width), height: min(820, screen.height - 28)))
    self.center()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
