import Cocoa

class About {
  // MIT requires the original notice in every copy, so the full text ships here.
  private static let licenseNotice = """
    The MIT License (MIT)

    Copyright (c) 2025 Alex Rodionov
    Copyright (c) 2026 uhovohu (Clipcove modifications)

    Permission is hereby granted, free of charge, to any person obtaining a copy \
    of this software and associated documentation files (the "Software"), to deal \
    in the Software without restriction, including without limitation the rights \
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
    copies of the Software, and to permit persons to whom the Software is \
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in \
    all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN \
    THE SOFTWARE.
    """

  private var credits: NSMutableAttributedString {
    let intro = "Maintained by uhovohu.\nBased on Maccy 2.8.0 by Alex Rodionov, used under the MIT License."
    let credits = NSMutableAttributedString(
      string: intro,
      attributes: [
        .foregroundColor: NSColor.labelColor,
        .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
      ]
    )
    let linkRange = (intro as NSString).range(of: "Maccy 2.8.0")
    credits.addAttribute(.link, value: "https://github.com/p0deje/Maccy", range: linkRange)
    credits.setAlignment(.center, range: NSRange(location: 0, length: credits.length))

    let notice = NSMutableAttributedString(
      string: "\n\n" + Self.licenseNotice,
      attributes: [
        .foregroundColor: NSColor.secondaryLabelColor,
        .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize - 1)
      ]
    )
    notice.setAlignment(.left, range: NSRange(location: 0, length: notice.length))
    credits.append(notice)
    return credits
  }

  @objc
  func openAbout(_ sender: NSMenuItem?) {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.orderFrontStandardAboutPanel(options: [NSApplication.AboutPanelOptionKey.credits: credits])
  }
}
