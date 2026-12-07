import Cocoa

class About {
  private var credits: NSMutableAttributedString {
    let text = "Based on Maccy by Alex Rodionov"
    let credits = NSMutableAttributedString(
      string: text,
      attributes: [NSAttributedString.Key.foregroundColor: NSColor.labelColor]
    )
    let linkRange = (text as NSString).range(of: "Maccy")
    credits.addAttribute(.link, value: "https://github.com/p0deje/Maccy", range: linkRange)
    credits.setAlignment(.center, range: NSRange(location: 0, length: credits.length))
    return credits
  }

  @objc
  func openAbout(_ sender: NSMenuItem?) {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.orderFrontStandardAboutPanel(options: [NSApplication.AboutPanelOptionKey.credits: credits])
  }
}
