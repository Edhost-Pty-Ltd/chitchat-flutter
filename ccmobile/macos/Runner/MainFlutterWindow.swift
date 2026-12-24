import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    // WhatsApp Desktop look: the title bar blends into the window (no title
    // text, no separator line); it follows the system light/dark appearance.
    // Size, minimum size and centring are set from Dart (window_manager).
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.backgroundColor = NSColor.windowBackgroundColor
    if #available(macOS 11.0, *) {
      self.titlebarSeparatorStyle = .none
    }
    RegisterGeneratedPlugins(registry: flutterViewController)
    super.awakeFromNib()
  }
}
