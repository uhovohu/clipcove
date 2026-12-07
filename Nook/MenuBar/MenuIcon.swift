import AppKit
import Defaults
import QuartzCore

nonisolated struct MenuIconBridge: Defaults.Bridge, Sendable {
  typealias Value = MenuIcon
  typealias Serializable = String

  func serialize(_ value: MenuIcon?) -> String? {
    value?.rawValue
  }

  func deserialize(_ object: String?) -> MenuIcon? {
    guard let object else {
      return nil
    }
    return MenuIcon(rawValue: object) ?? .archivebox
  }
}

nonisolated enum MenuIcon: String, CaseIterable, Identifiable, Defaults.Serializable {
  static let bridge = MenuIconBridge()

  case archivebox
  case clipboard
  case scissors
  case paperclip

  var id: Self { self }

  @MainActor
  private static let archiveboxConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)

  @MainActor
  var image: NSImage {
    switch self {
    case .archivebox:
      let base = NSImage(systemSymbolName: "archivebox", accessibilityDescription: nil)!
      let image = base.withSymbolConfiguration(Self.archiveboxConfiguration) ?? base
      image.isTemplate = true
      return image
    case .clipboard:
      return NSImage(named: .clipboard)!
    case .scissors:
      return NSImage(named: .scissors)!
    case .paperclip:
      return NSImage(named: .paperclip)!
    }
  }
}

@MainActor
final class StatusItemCopyAnimator {
  private static let dropDistance: CGFloat = 5.5
  private static let reboundDistance: CGFloat = 1.5
  private static let dropDuration: TimeInterval = 0.13
  private static let reboundDuration: TimeInterval = 0.14
  private static let settleDuration: TimeInterval = 0.13
  private static let totalDuration: TimeInterval = dropDuration + reboundDuration + settleDuration
  private static let throttleInterval: TimeInterval = 0.5
  private static let frameInterval: TimeInterval = 1.0 / 60.0
  private static let canvasVerticalPadding: CGFloat = ceil(max(dropDistance, reboundDistance)) + 1

  private var timer: Timer?
  private var startTime: CFTimeInterval = 0
  private var lastTriggerTime: CFTimeInterval = -.infinity
  private var baseImage: NSImage?
  private weak var activeButton: NSStatusBarButton?

  isolated deinit {
    timer?.invalidate()
  }

  func trigger(on button: NSStatusBarButton?, baseImage: NSImage) {
    guard Defaults[.menuIconAnimation], let button else { return }

    let now = CACurrentMediaTime()
    guard now - lastTriggerTime >= Self.throttleInterval else { return }
    lastTriggerTime = now

    stop()
    self.activeButton = button
    self.baseImage = baseImage
    self.startTime = now

    let timer = Timer(timeInterval: Self.frameInterval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.step()
      }
    }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  func stop(button: NSStatusBarButton? = nil, restoring image: NSImage? = nil) {
    timer?.invalidate()
    timer = nil
    if let targetButton = button ?? activeButton, let restored = image ?? baseImage {
      targetButton.image = restored
    }
    baseImage = nil
    activeButton = nil
  }

  private func step() {
    guard let button = activeButton, let baseImage else {
      stop()
      return
    }

    let elapsed = CACurrentMediaTime() - startTime
    if elapsed >= Self.totalDuration {
      stop()
      return
    }

    let offsetY = Self.offset(at: elapsed)
    button.image = Self.offsetImage(from: baseImage, offsetY: offsetY)
  }

  private static func offset(at elapsed: TimeInterval) -> CGFloat {
    if elapsed <= 0 {
      return 0
    }
    if elapsed < dropDuration {
      let t = elapsed / dropDuration
      let eased = 1 - pow(1 - t, 3)
      return dropDistance * eased
    }
    let afterDrop = elapsed - dropDuration
    if afterDrop < reboundDuration {
      let t = afterDrop / reboundDuration
      let eased = 0.5 - 0.5 * cos(.pi * t)
      return dropDistance + (-reboundDistance - dropDistance) * eased
    }
    let afterRebound = afterDrop - reboundDuration
    if afterRebound < settleDuration {
      let t = afterRebound / settleDuration
      let eased = 0.5 - 0.5 * cos(.pi * t)
      return -reboundDistance * (1 - eased)
    }
    return 0
  }

  private static func offsetImage(from base: NSImage, offsetY: CGFloat) -> NSImage {
    let pad = canvasVerticalPadding
    let baseSize = base.size
    let canvasSize = NSSize(width: baseSize.width, height: baseSize.height + pad * 2)
    let image = NSImage(size: canvasSize, flipped: false) { _ in
      base.draw(
        in: NSRect(x: 0, y: pad - offsetY, width: baseSize.width, height: baseSize.height),
        from: .zero,
        operation: .sourceOver,
        fraction: 1
      )
      return true
    }
    image.isTemplate = base.isTemplate
    let baseAlign = base.alignmentRect
    image.alignmentRect = NSRect(
      x: baseAlign.minX,
      y: baseAlign.minY + pad,
      width: baseAlign.width,
      height: baseAlign.height
    )
    return image
  }
}
