import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // 窗口尺寸与 Windows 版一致（1200x800），最小 1024x640；
    // 使用标准标题栏（红绿灯按钮独占顶部，不遮挡任何 Flutter UI 内容）
    self.setContentSize(NSSize(width: 1200, height: 800))
    self.minSize = NSSize(width: 1024, height: 640)
    self.title = "Aurora Craft Launcher"
    self.center()
    self.setFrameAutosaveName("ACL Main Window")

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
