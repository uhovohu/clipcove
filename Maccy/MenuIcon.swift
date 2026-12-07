import AppKit
import Defaults

enum MenuIcon: String, CaseIterable, Identifiable, Defaults.Serializable {
  case archivebox
  case maccy
  case clipboard
  case scissors
  case paperclip

  var id: Self { self }

  private static let archiveboxConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)

  var image: NSImage {
    switch self {
    case .archivebox:
      let base = NSImage(systemSymbolName: "archivebox", accessibilityDescription: nil)!
      let image = base.withSymbolConfiguration(Self.archiveboxConfiguration) ?? base
      image.isTemplate = true
      return image
    case .maccy:
      return NSImage(named: .maccyStatusBar)!
    case .clipboard:
      return NSImage(named: .clipboard)!
    case .scissors:
      return NSImage(named: .scissors)!
    case .paperclip:
      return NSImage(named: .paperclip)!
    }
  }
}
