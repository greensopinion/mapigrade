import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
    // The recording mode records a content area of 1280 x 720 points. The
    // window has no title bar, because the rounded corners of a titled window
    // would show in the recording, and isn't restorable, because the restored
    // frame of an earlier launch would replace the size. It opens on the
    // display with the highest pixel ratio, so that the capture has the most
    // pixels.
    if ProcessInfo.processInfo.environment["MAPIGRADE_DEMO_RECORDING_SECONDS"] != nil {
      self.styleMask = [.borderless]
      self.isRestorable = false
      self.setContentSize(NSSize(width: 1280, height: 720))
      if let visible = highestRatioScreen()?.visibleFrame {
        self.setFrameTopLeftPoint(NSPoint(x: visible.minX + 20, y: visible.maxY - 20))
      }
    }
    // The screenshot mode lays its scene out at 480 x 480 points whatever the
    // window's size (design D376 of readme-screenshots, D536 of
    // square-screenshots). The window isn't
    // restorable, so that it doesn't open at the size of an earlier launch,
    // and opens on the display with the highest pixel ratio, which is the
    // built-in display of a MacBook with an external display.
    if ProcessInfo.processInfo.environment["MAPIGRADE_DEMO_SCREENSHOT"] != nil {
      self.isRestorable = false
      let visible =
        highestRatioScreen()?.visibleFrame ?? NSRect(x: 0, y: 0, width: 480, height: 520)
      self.setContentSize(NSSize(width: 480, height: min(480, visible.height - 40)))
      self.setFrameTopLeftPoint(NSPoint(x: visible.minX + 20, y: visible.maxY - 20))
    }
  }

  /// The display with the highest pixel ratio, which is the built-in display
  /// of a MacBook with an external display.
  private func highestRatioScreen() -> NSScreen? {
    NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }
  }
}
