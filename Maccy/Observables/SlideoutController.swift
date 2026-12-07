import AppKit
import Defaults
import Observation

enum SlideoutPlacement {
  case left
  case right
}

enum SlideoutToggleTrigger {
  case autoOpen
  case manual
}

@Observable
class SlideoutController {
  var slideoutWidth: CGFloat {
    Defaults[.previewWidth]
  }

  var placement: SlideoutPlacement = .left
  var isOpen = false

  private var autoOpenTask: Task<Void, Never>?
  private var autoOpenSuppressed = false
  private var autoOpenEnabled = true

  func computePlacement(anchorButton: NSStatusBarButton?) -> SlideoutPlacement {
    guard let button = anchorButton,
          let window = button.window,
          let screen = window.screen ?? NSScreen.main else {
      return .left
    }

    let buttonFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
    let spaceOnLeft = buttonFrame.midX - screen.visibleFrame.minX
    let spaceOnRight = screen.visibleFrame.maxX - buttonFrame.midX
    return spaceOnRight >= spaceOnLeft ? .right : .left
  }

  func togglePreview(trigger: SlideoutToggleTrigger = .manual) {
    if !isOpen {
      let navigator = AppState.shared.navigator
      guard navigator.leadHistoryItem != nil || navigator.pasteStackSelected else { return }
    }

    if trigger == .manual {
      autoOpenSuppressed = isOpen
    }

    cancelAutoOpen()

    let willOpen = !isOpen
    if willOpen {
      placement = computePlacement(anchorButton: AppState.shared.appDelegate?.statusBarButton)
    }
    isOpen = willOpen

    let popup = AppState.shared.popup
    let newSize = NSSize(
      width: popup.currentWidth,
      height: popup.preferredHeight(for: popup.height)
    )
    AppState.shared.appDelegate?.popover.updateSize(newSize)
  }

  func startAutoOpen() {
    cancelAutoOpen()

    guard Defaults[.openPreviewAutomatically] else { return }
    guard autoOpenEnabled else { return }
    guard !autoOpenSuppressed else { return }
    guard !isOpen else { return }

    autoOpenTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(Defaults[.previewDelay]))
      guard !Task.isCancelled else { return }
      guard Defaults[.openPreviewAutomatically] else { return }

      if !isOpen {
        togglePreview(trigger: .autoOpen)
      }
    }
  }

  func cancelAutoOpen() {
    autoOpenTask?.cancel()
    autoOpenTask = nil
  }

  func enableAutoOpen() {
    autoOpenEnabled = true
  }

  func disableAutoOpen() {
    autoOpenEnabled = false
    cancelAutoOpen()
  }

  func resetAutoOpenSuppression() {
    autoOpenSuppressed = false
  }
}
