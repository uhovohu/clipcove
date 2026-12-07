import AppKit
import SwiftUI

@MainActor
class MainPopoverPresenter: NSObject, NSPopoverDelegate {
  private let popover: NSPopover
  private unowned let coordinator: PopoverCoordinator
  private var isClosing = false

  var isShown: Bool {
    popover.isShown
  }

  var window: NSWindow? {
    popover.contentViewController?.view.window
  }

  var contentView: NSView? {
    popover.contentViewController?.view
  }

  var contentSize: NSSize {
    popover.contentSize
  }

  var contentHeight: CGFloat {
    popover.contentSize.height
  }

  init<Content: View>(
    coordinator: PopoverCoordinator,
    view: () -> Content
  ) {
    self.coordinator = coordinator
    let hostingController = NSHostingController(rootView: view())
    hostingController.sizingOptions = []

    self.popover = NSPopover()
    self.popover.behavior = .transient
    self.popover.contentViewController = hostingController

    super.init()
    self.popover.delegate = self
  }

  func containsMouseLocation(_ point: NSPoint) -> Bool {
    guard let window, window.isVisible else { return false }
    if window.frame.contains(point) {
      return true
    }
    if let sheet = window.attachedSheet, sheet.isVisible, sheet.frame.contains(point) {
      return true
    }
    if let childWindows = window.childWindows {
      return childWindows.contains { $0.isVisible && $0.frame.contains(point) }
    }
    return false
  }

  func show(relativeTo statusBarButton: NSStatusBarButton, size: NSSize) {
    guard !popover.isShown else { return }
    if popover.contentSize != size {
      popover.contentSize = size
    }
    popover.show(relativeTo: statusBarButton.bounds, of: statusBarButton, preferredEdge: .minY)
  }

  func updateSize(_ size: NSSize) {
    guard popover.contentSize != size else { return }
    popover.contentSize = size
  }

  func closeIfShown() {
    guard popover.isShown, !isClosing else { return }
    isClosing = true
    defer { isClosing = false }
    popover.close()
  }

  // MARK: - NSPopoverDelegate

  func popoverShouldClose(_ popover: NSPopover) -> Bool {
    coordinator.mainPopoverShouldClose(popover)
  }

  func popoverWillShow(_ notification: Notification) {
    coordinator.mainPopoverWillShow(popover)
  }

  func popoverDidShow(_ notification: Notification) {
    coordinator.mainPopoverDidShow(popover)
  }

  func popoverWillClose(_ notification: Notification) {
    coordinator.mainPopoverWillClose(popover)
  }

  func popoverDidClose(_ notification: Notification) {
    coordinator.mainPopoverDidClose(popover)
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
