import AppKit.NSRunningApplication
import Defaults
import KeyboardShortcuts
import Observation
import SwiftUI

enum PopupState {
  // Default; shortcut will toggle the popup
  case toggle
  // In this mode, every additional press of the main key
  // will cycle to the next item in the paste history list.
  // Releasing the modifier keys will accept selection and close the popup
  case cycle
  // Transition state when the shortcut is first pressed and
  // we don't know whether we are in "toggle" or "cycle" mode.
  case opening
}

@Observable
class Popup {
  static let width: CGFloat = 320
  static let maxHeight: CGFloat = 450
  static let minimumPreviewHeight: CGFloat = 150

  // OneClip-aligned layout metrics (pt)
  static let headerHeight: CGFloat = 36
  static let headerHorizontalPadding: CGFloat = 14
  static let headerIconSpacing: CGFloat = 10
  static let searchIconSize: CGFloat = 13
  static let searchFontSize: CGFloat = 13.5
  static let clearButtonIconSize: CGFloat = 14
  static let previewButtonIconSize: CGFloat = 15.5

  static let categoryBarHeight: CGFloat = 43
  static let categoryHorizontalPadding: CGFloat = 12
  static let categoryPillSpacing: CGFloat = 5
  static let categoryPillHeight: CGFloat = 26
  static let categoryPillHorizontalPadding: CGFloat = 11
  static let categoryFontSize: CGFloat = 13

  static let verticalSeparatorPadding: CGFloat = 6
  static let horizontalSeparatorPadding: CGFloat = 8
  static let verticalPadding: CGFloat = 5
  static let horizontalPadding: CGFloat = 8
  static let itemHorizontalPadding: CGFloat = 8
  static let itemHeight: CGFloat = 29
  static let itemFontSize: CGFloat = 13
  static let cornerRadius: CGFloat = 10
  static let thumbnailSize: CGFloat = 40
  static let thumbnailCornerRadius: CGFloat = 6
  static let thumbnailVerticalPadding: CGFloat = 6
  static let thumbnailRenderSize: CGFloat = 240
  static let selectionColor = Color.primary.opacity(0.08)

  var isPresented = false
  var needsResize = false
  var height: CGFloat = 0
  var headerHeight: CGFloat = 0
  var categoryHeight: CGFloat = 0
  var extraTopHeight: CGFloat = 0
  var extraBottomHeight: CGFloat = 0
  var footerHeight: CGFloat = 0

  var currentWidth: CGFloat {
    Self.width + (AppState.shared.preview.isOpen ? AppState.shared.preview.slideoutWidth : 0)
  }

  var minimumHeight: CGFloat {
    // Reserve space for 3 items
    return suitableHeight(for: 3 * Popup.itemHeight)
  }

  private var eventsMonitor: Any?

  private var state: PopupState = .toggle

  init() {
    KeyboardShortcuts.onKeyDown(for: .popup, action: handleFirstKeyDown)
    initEventsMonitor()
  }

  isolated deinit {
      deinitEventsMonitor()
  }

  func initEventsMonitor() {
    guard eventsMonitor == nil else { return }

    self.eventsMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.flagsChanged, .keyDown],
      handler: handleEvent
    )
  }

  func deinitEventsMonitor() {
    guard let eventsMonitor else { return }

    NSEvent.removeMonitor(eventsMonitor)
  }

  func open(height: CGFloat) {
    AppState.shared.appDelegate?.popover.open(height: height)
  }

  func reset() {
    state = .toggle
    KeyboardShortcuts.enable(.popup)
  }

  func syncCycleStateIfNeeded() {
    if state == .opening && NSEvent.modifierFlags.isDisjoint(with: .deviceIndependentFlagsMask) {
      state = .toggle
    }
  }

  func close() {
    AppState.shared.appDelegate?.popover.close()  // close() calls reset
  }

  func isClosed() -> Bool {
    AppState.shared.appDelegate?.popover.isPresented != true
  }

  func preferredHeight(for newHeight: CGFloat) -> CGFloat {
    var height = newHeight

    var minHeight = self.minimumHeight
    // If the preview is non-empty make sure the window accomodates for it to be visible.
    if AppState.shared.preview.isOpen && AppState.shared.navigator.leadSelection != nil {
      minHeight = max(minHeight, Self.minimumPreviewHeight)
    }
    minHeight = max(headerHeight + categoryHeight + Self.verticalPadding, minHeight)

    height = max(height, minHeight)
    height = min(height, Self.maxHeight)
    return height
  }

  private func suitableHeight(for historyListHeight: CGFloat) -> CGFloat {
    return historyListHeight + headerHeight + categoryHeight + extraTopHeight + extraBottomHeight + footerHeight
  }

  func resize(height: CGFloat) {
    self.height = suitableHeight(for: height)
    AppState.shared.appDelegate?.popover.updateSize(
      NSSize(width: currentWidth, height: preferredHeight(for: self.height))
    )
    needsResize = false
  }

  private func handleFirstKeyDown() {
    guard !AppState.shared.isEditingItem else { return }

    if isClosed() {
      open(height: height)
      state = .opening
      KeyboardShortcuts.disable(.popup)  // Handle events via eventsMonitor. Re-enable on popup close
      return
    }

    // Maccy was not opened via shortcut. We assume toggle mode and close it
    close()
  }

  private func handleEvent(_ event: NSEvent) -> NSEvent? {
    guard !AppState.shared.isEditingItem else { return event }

    switch event.type {
    case .keyDown:
      return handleKeyDown(event)
    case .flagsChanged:
      return handleFlagsChanged(event)
    default:
      return event
    }
  }

  private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
    if isHotKeyCode(Int(event.keyCode)) {
      if let item = History.shared.pressedShortcutItem {
        AppState.shared.navigator.select(item: item)
        let modifierFlags = NSEvent.ModifierFlags.currentModifierFlags
        Task { @MainActor in
          AppState.shared.history.select(item, flags: modifierFlags)
        }
        return nil
      }

      if state == .opening {
        state = .cycle
        // Next 'if' will highlight next item and then return nil
      }

      if state == .cycle {
        AppState.shared.navigator.highlightNext(allowCycle: true)
        return nil
      }

      if state == .toggle && isHotKeyModifiers(event.modifierFlags) {
        close()
        return nil
      }
    }

    return event
  }

  private func handleFlagsChanged(_ event: NSEvent) -> NSEvent? {
    // If we are in cycle mode, releasing modifiers triggers a selection
    if state == .cycle && allModifiersReleased(event) {
      let modifierFlags = NSEvent.ModifierFlags.currentModifierFlags
      DispatchQueue.main.async {
        AppState.shared.select(flags: modifierFlags)
      }
      return nil
    }

    // Otherwise if in opening mode, enter toggle mode
    if state == .opening && allModifiersReleased(event) {
      state = .toggle
      return event
    }

    return event
  }

  private func isHotKeyCode(_ keyCode: Int) -> Bool {
    guard let shortcut = KeyboardShortcuts.Name.popup.shortcut else {
      return false
    }

    return shortcut.key?.rawValue == keyCode
  }

  private func isHotKeyModifiers(_ modifiers: NSEvent.ModifierFlags) -> Bool {
    guard let shortcut = KeyboardShortcuts.Name.popup.shortcut else {
      return false
    }

    return modifiers.intersection(.deviceIndependentFlagsMask) ==
      shortcut.modifiers.intersection(.deviceIndependentFlagsMask)
  }

  private func allModifiersReleased(_ event: NSEvent) -> Bool {
    return event.modifierFlags.isDisjoint(with: .deviceIndependentFlagsMask)
  }
}
