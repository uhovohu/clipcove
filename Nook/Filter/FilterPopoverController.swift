import AppKit
import SwiftUI

@MainActor
final class FilterPopoverController: NSObject, NSPopoverDelegate {
  private var activePopover: NSPopover?
  private var retiringPopovers: Set<NSPopover> = []
  weak var anchorView: NSView?

  var isShown: Bool {
    activePopover?.isShown == true
  }

  var window: NSWindow? {
    activePopover?.contentViewController?.view.window
  }

  func containsMouseLocation(_ point: NSPoint) -> Bool {
    guard let popoverWindow = window, popoverWindow.isVisible else {
      return false
    }
    if popoverWindow.frame.contains(point) {
      return true
    }
    if let sheet = popoverWindow.attachedSheet, sheet.isVisible, sheet.frame.contains(point) {
      return true
    }
    if let childWindows = popoverWindow.childWindows {
      return childWindows.contains { $0.isVisible && $0.frame.contains(point) }
    }
    return false
  }

  func openIfReady() {
    guard let anchorView, anchorView.window != nil, activePopover == nil else { return }

    let hostingController = NSHostingController(
      rootView: FilterPanel()
        .environment(AppState.shared)
    )
    hostingController.sizingOptions = .preferredContentSize

    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentViewController = hostingController
    popover.delegate = self
    activePopover = popover

    let edge: NSRectEdge = anchorView.isFlipped ? .maxY : .minY
    popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: edge)
  }

  func closeIfShown() {
    guard let popover = activePopover else { return }
    activePopover = nil

    if popover.isShown {
      retiringPopovers.insert(popover)
      popover.close()
    } else {
      popover.delegate = nil
    }
  }

  func popoverShouldClose(_ popover: NSPopover) -> Bool {
    guard popover === activePopover else { return true }
    return AppState.shared.coordinator.filterPopoverShouldClose(popover)
  }

  func popoverWillShow(_ notification: Notification) {
    guard let shown = notification.object as? NSPopover, shown === activePopover else { return }
    AppState.shared.coordinator.filterPopoverWillShow(shown)
  }

  func popoverWillClose(_ notification: Notification) {
    guard let closed = notification.object as? NSPopover else { return }
    guard closed === activePopover else { return }

    retiringPopovers.insert(closed)
    activePopover = nil
    AppState.shared.coordinator.filterPopoverDidCloseExternally()
  }

  func popoverDidClose(_ notification: Notification) {
    guard let closed = notification.object as? NSPopover else { return }
    closed.delegate = nil
    retiringPopovers.remove(closed)

    if closed === activePopover {
      activePopover = nil
      AppState.shared.coordinator.filterPopoverDidCloseExternally()
    }
  }

  func isClickOnAnchorView() -> Bool {
    let isLeftMouseDown = NSApp.currentEvent?.type == .leftMouseDown
      || (NSEvent.pressedMouseButtons & 1) != 0
    guard isLeftMouseDown,
          let anchorView,
          let window = anchorView.window else {
      return false
    }

    let rectInScreen = window.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
    return rectInScreen.contains(NSEvent.mouseLocation)
  }
}
