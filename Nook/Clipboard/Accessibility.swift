import AppKit

struct Accessibility {
  static var allowed: Bool { AXIsProcessTrusted() }

  static func check() {
    guard !allowed else {
      return
    }
  }
}
