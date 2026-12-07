import AppKit.NSWorkspace

class ApplicationImageCache {
  static let shared = ApplicationImageCache()

  private let universalClipboardIdentifier: String =
  "com.apple.finder.Open-iCloudDrive"
  private let fallback = ApplicationImage(bundleIdentifier: nil)
  private var cache: [String: ApplicationImage] = [:]
  private var nameCache: [String: String?] = [:]

  func getImage(item: HistoryItem) -> ApplicationImage {
    getImage(universalClipboard: item.universalClipboard, application: item.application)
  }

  func getImage(universalClipboard: Bool, application: String?) -> ApplicationImage {
    guard let bundleIdentifier = bundleIdentifier(
      universalClipboard: universalClipboard,
      application: application
    ) else {
      return fallback
    }

    if let image = cache[bundleIdentifier] {
      return image
    }

    let image = ApplicationImage(bundleIdentifier: bundleIdentifier)
    cache[bundleIdentifier] = image

    return image
  }

  func applicationName(universalClipboard: Bool, application: String?) -> String? {
    if universalClipboard {
      return "iCloud"
    }

    guard let bundle = application else {
      return nil
    }

    if let cached = nameCache[bundle] {
      return cached
    }

    let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?
      .deletingPathExtension()
      .lastPathComponent
    nameCache[bundle] = resolved
    return resolved
  }

  private func bundleIdentifier(universalClipboard: Bool, application: String?) -> String? {
    if universalClipboard {
      return universalClipboardIdentifier
    }

    if let bundleIdentifier = application {
      return bundleIdentifier
    }

    return nil
  }
}
