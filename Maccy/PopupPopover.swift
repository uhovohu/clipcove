import AppKit
import SwiftUI

@MainActor
class PopupPopover: NSObject, NSPopoverDelegate {
  private let popover: NSPopover
  private weak var statusBarButton: NSStatusBarButton?
  private let onClose: () -> Void

  private(set) var previousApplication: NSRunningApplication?
  private var isClosingProgrammatically = false
  private var closedByStatusButtonAt: CFTimeInterval = 0
  private var outsideClickMonitor: Any?
  private var mainClickMonitor: Any?
  // True from show() until popoverDidShow (the grow animation).
  private(set) var isShowAnimating = false
  private var afterShowAction: (() -> Void)?

  // Runs once the show animation has finished. A child popover shown while
  // the main one is still animating is not seen as its child, and AppKit
  // closes the main popover.
  func runAfterShow(_ action: @escaping () -> Void) {
    afterShowAction = action
  }

  var isPresented: Bool {
    popover.isShown
  }

  var window: NSWindow? {
    popover.contentViewController?.view.window
  }

  var contentView: NSView? {
    popover.contentViewController?.view
  }

  var contentHeight: CGFloat {
    popover.contentSize.height
  }

  var isMouseDown: Bool {
    [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(NSApp.currentEvent?.type)
      || NSEvent.pressedMouseButtons != 0
  }

  func containsMouseLocation(_ point: NSPoint) -> Bool {
    guard let window, window.isVisible else { return false }
    return window.frame.contains(point)
  }

  func prepareForPreviewOutsideDismiss() -> (shouldClose: Bool, closedByStatusButton: Bool) {
    if isClickOnStatusBarButton() {
      if isRightMouseDown {
        return (false, false)
      }
      closedByStatusButtonAt = CACurrentMediaTime()
      return (true, true)
    }
    return (true, false)
  }

  func closeFromPreviewOutsideDismiss(closedByStatusButton: Bool) {
    close(restoringFocus: closedByStatusButton)
    if !closedByStatusButton {
      previousApplication = nil
    }
  }

  init<Content: View>(
    statusBarButton: NSStatusBarButton?,
    onClose: @escaping () -> Void,
    view: () -> Content
  ) {
    self.statusBarButton = statusBarButton
    self.onClose = onClose
    let hostingController = NSHostingController(rootView: view())
    hostingController.sizingOptions = []

    self.popover = NSPopover()
    self.popover.behavior = .transient
    self.popover.contentViewController = hostingController

    super.init()
    self.popover.delegate = self
  }

  func toggle(height: CGFloat) {
    if isPresented {
      close()
    } else if CACurrentMediaTime() - closedByStatusButtonAt > 0.3 {
      // Skip the mouse-up of the click that just closed the popover.
      open(height: height)
    }
  }

  func open(height: CGFloat) {
    guard let statusBarButton, !isPresented else { return }

    let frontmost = NSWorkspace.shared.frontmostApplication
    if frontmost != NSRunningApplication.current {
      previousApplication = frontmost
    } else {
      previousApplication = nil
    }

    let appState = AppState.shared
    appState.popup.resetSearchFocus()

    let targetHeight = appState.popup.preferredHeight(for: height)
    popover.contentSize = NSSize(width: Popup.width, height: targetHeight)
    appState.popup.needsResize = true

    if NSApp.isHidden {
      NSApp.unhideWithoutActivation()
    }

    isShowAnimating = true
    popover.show(relativeTo: statusBarButton.bounds, of: statusBarButton, preferredEdge: .minY)
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKey()
    startOutsideClickMonitor()
  }

  func updateSize(_ size: NSSize) {
    guard popover.contentSize != size else { return }
    popover.contentSize = size
  }

  func close(restoringFocus: Bool = true) {
    guard isPresented else { return }

    isClosingProgrammatically = true
    popover.close()
    isClosingProgrammatically = false
    if restoringFocus {
      restoreFocus()
    }
  }

  func popoverShouldClose(_ popover: NSPopover) -> Bool {
    guard NSApp.alertWindow == nil && !AppState.shared.suppressPopupAutoClose else {
      return false
    }

    if AppState.shared.preview.isOpening {
      return false
    }

    if isMouseDown && AppState.shared.preview.containsMouseLocation(NSEvent.mouseLocation) {
      return false
    }

    // A left click on the icon closes right away (toggle() then ignores its
    // mouse-up); a right click is left to the status item's menu.
    if isClickOnStatusBarButton() {
      if isRightMouseDown {
        return false
      }
      closedByStatusButtonAt = CACurrentMediaTime()
    }

    return true
  }

  func popoverWillShow(_ notification: Notification) {
    AppState.shared.popup.isPresented = true
  }

  func popoverDidShow(_ notification: Notification) {
    isShowAnimating = false
    window?.makeKey()
    AppState.shared.popup.resetSearchFocus()
    AppState.shared.popup.syncCycleStateIfNeeded()
    if let action = afterShowAction {
      afterShowAction = nil
      action()
    }
  }

  func popoverWillClose(_ notification: Notification) {
    isShowAnimating = false
    afterShowAction = nil
    let appState = AppState.shared
    appState.popup.closeFilterPopover()
    appState.popup.resetSearchFocus()
    appState.popup.isPresented = false
    appState.preview.close()
    appState.preview.disableAutoOpen()
    appState.isEditingItem = false
    appState.exitMultiSelect()
    appState.navigator.isDragAndDropInProgress = false
    if !appState.history.searchQuery.isEmpty {
      appState.history.searchQuery = ""
    } else {
      appState.history.cancelPendingSearch()
    }
    if appState.history.selectedCategory != .all {
      appState.history.selectedCategory = .all
    }
    if !appState.history.filter.isEmpty {
      appState.history.filter = HistoryFilter()
    }
    stopOutsideClickMonitor()
    onClose()

    if !isClosingProgrammatically {
      let closedByEscape = NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.keyCode == 53
      let closedByStatusButton = CACurrentMediaTime() - closedByStatusButtonAt < 0.3
      if closedByEscape || closedByStatusButton {
        restoreFocus()
      } else {
        previousApplication = nil
      }
    }
  }

  func restoreFocus() {
    let targetApp = previousApplication
    previousApplication = nil

    guard NSApp.isActive else { return }

    if let targetApp, !targetApp.isTerminated {
      NSApp.yieldActivation(to: targetApp)
      if targetApp.activate() {
        return
      }
    }

    if !hasOtherVisibleWindows {
      NSApp.hide(nil)
    }
  }

  // Clicks that go to other apps (e.g. another menu bar item that does not
  // activate its app) never reach the transient popover, so watch for them.
  private func startOutsideClickMonitor() {
    stopOutsideClickMonitor()
    // When the preview bubble holds key, AppKit would spend the first click on
    // the list just making this window key. Make it key before the click is
    // dispatched so a row copies on the first click, as without the preview.
    mainClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
      MainActor.assumeIsolated {
        if let window = self?.window, event.window === window, !window.isKeyWindow {
          window.makeKey()
        }
      }
      return event
    }
    outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.isPresented,
              NSApp.alertWindow == nil,
              !AppState.shared.suppressPopupAutoClose else { return }
        // While a popover is still animating in, its window can let a click
        // through to the app behind it. A click over either bubble is ours.
        let location = NSEvent.mouseLocation
        if self.containsMouseLocation(location)
            || AppState.shared.preview.containsMouseLocation(location) {
          return
        }
        // Focus already went to whatever was clicked.
        self.previousApplication = nil
        self.close(restoringFocus: false)
      }
    }
  }

  private func stopOutsideClickMonitor() {
    if let mainClickMonitor {
      NSEvent.removeMonitor(mainClickMonitor)
      self.mainClickMonitor = nil
    }
    if let outsideClickMonitor {
      NSEvent.removeMonitor(outsideClickMonitor)
      self.outsideClickMonitor = nil
    }
  }

  private var hasOtherVisibleWindows: Bool {
    let popoverWindow = window
    return NSApp.windows.contains { candidate in
      candidate !== popoverWindow
        && candidate.isVisible
        && candidate.level == .normal
    }
  }

  private var isRightMouseDown: Bool {
    NSApp.currentEvent?.type == .rightMouseDown || (NSEvent.pressedMouseButtons & 0b10) != 0
  }

  private func isClickOnStatusBarButton() -> Bool {
    // Left or right button: both are handled by the status item's own action.
    let isMouseDown = [.leftMouseDown, .rightMouseDown].contains(NSApp.currentEvent?.type)
      || (NSEvent.pressedMouseButtons & 0b11) != 0
    guard isMouseDown,
          let button = statusBarButton,
          let buttonWindow = button.window else {
      return false
    }

    let buttonFrameInScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
    return buttonFrameInScreen.contains(NSEvent.mouseLocation)
  }
}


// Clicks on the preview bubble act right away even when it is not the key
// window (its toolbar buttons work on the first click).
final class FirstMouseHostingView: NSHostingView<AnyView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
func firstMouseViewController<Content: View>(_ rootView: Content) -> NSViewController {
  let hostingView = FirstMouseHostingView(rootView: AnyView(rootView))
  hostingView.sizingOptions = []
  let controller = NSViewController()
  controller.view = hostingView
  return controller
}
