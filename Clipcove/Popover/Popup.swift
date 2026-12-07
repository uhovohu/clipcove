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
  static let previewWidth: CGFloat = 276
  static let previewHeightRatio: CGFloat = 0.85
  static let previewMinHeight: CGFloat = 200
  static let maxHeight: CGFloat = 450

  // OneClip-aligned layout metrics (pt)
  static let headerHeight: CGFloat = 36
  static let previewPadding: CGFloat = 16
  static let headerHorizontalPadding: CGFloat = 14
  static let headerTrailingPadding: CGFloat = 10
  static let headerIconSpacing: CGFloat = 6
  static let headerActionButtonSpacing: CGFloat = 4
  static let headerButtonHeight: CGFloat = 22
  static let headerButtonCornerRadius: CGFloat = 6
  static let headerButtonWidth: CGFloat = 24
  static let headerIconColor = Color.secondary
  static let searchFontSize: CGFloat = 13.5
  // Optical size and vertical nudge per header/toolbar symbol, so every icon
  // reads about 14pt tall on one center line (measured from rendered ink).
  static let iconOptics: [String: (size: CGFloat, dy: CGFloat)] = [
    "text.viewfinder": (14, 0),
    "square.and.pencil": (14.25, -1.1),
    "pin": (12.75, 1),
    "pin.slash": (12.75, 1),
    "trash": (12.6, -0.25),
    "rectangle.leadinghalf.inset.filled": (13.75, 0.5),
    "line.3.horizontal.decrease": (16, 0),
    "magnifyingglass": (13, 0.5),
    "checkmark.square": (14, 0),
    "checkmark.square.fill": (14, 0),
  ]

  enum FilterPanel {
    static let width: CGFloat = 412
    static let horizontalPadding: CGFloat = 16
    static let topPadding: CGFloat = 14
    static let bottomPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
    static let sectionTitleSpacing: CGFloat = 10
    static let sectionTitleFontSize: CGFloat = 13
    static let gridSpacing: CGFloat = 8
    static let chipHeight: CGFloat = 36
    static let chipHorizontalPadding: CGFloat = 12
    static let chipIconSpacing: CGFloat = 8
    static let chipIconSize: CGFloat = 13
    static let chipAppIconSize: CGFloat = 16
    static let chipAppIconCornerRadius: CGFloat = 4
    static let chipFontSize: CGFloat = 13
    static let chipBackground = Color.primary.opacity(0.06)
    static let chipHoverBackground = Color.primary.opacity(0.10)
    static let chipSelectedBackground = Color.primary.opacity(0.16)
    static let chipSelectedBorder = Color.primary.opacity(0.22)
    static let customDateTopSpacing: CGFloat = 10
    static let customDateRowHeight: CGFloat = 34
    static let customDateCornerRadius: CGFloat = 10
    static let customDateEditorSpacing: CGFloat = 8
    static let customDateEditorBackground = Color.primary.opacity(0.04)
  }

  static let categoryBarHeight: CGFloat = 43
  static let categoryHorizontalPadding: CGFloat = 12
  static let categoryPillSpacing: CGFloat = 5
  static let categoryPillHeight: CGFloat = 26
  static let categoryPillHorizontalPadding: CGFloat = 11
  static let categoryFontSize: CGFloat = 13
  static let categoryScrollWheelStep: CGFloat = 14
  static let categoryScrollAnimationDuration: TimeInterval = 0.12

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
  static let imageItemHeight: CGFloat = thumbnailSize + thumbnailVerticalPadding * 2
  static let thumbnailRenderSize: CGFloat = 240
  static let selectionColor = Color.primary.opacity(0.08)

  private static let activeModifierMask: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

  var isPresented = false
  var headerHeight: CGFloat = 0
  var categoryHeight: CGFloat = 0
  var extraTopHeight: CGFloat = 0

  @ObservationIgnored
  let filterPopover = FilterPopoverController()

  @ObservationIgnored
  weak var searchField: DeferredFocusTextField?

  @ObservationIgnored
  private var eventsMonitor: Any?

  @ObservationIgnored
  private var state: PopupState = .toggle

  init() {
    KeyboardShortcuts.onKeyDown(for: .popup, action: handleFirstKeyDown)
  }

  isolated deinit {
    stopKeyMonitor()
  }

  func startKeyMonitor() {
    guard eventsMonitor == nil else { return }

    eventsMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.flagsChanged, .keyDown]
    ) { [weak self] event in
      self?.handleEvent(event) ?? event
    }
  }

  func stopKeyMonitor() {
    guard let eventsMonitor else { return }

    NSEvent.removeMonitor(eventsMonitor)
    self.eventsMonitor = nil
  }

  func open(source: PopoverOpenSource = .programmatic) {
    AppState.shared.coordinator.open(source: source)
  }

  func reset() {
    state = .toggle
    KeyboardShortcuts.enable(.popup)
  }

  func syncCycleStateIfNeeded() {
    if state == .opening && NSEvent.modifierFlags.isDisjoint(with: Self.activeModifierMask) {
      state = .toggle
    }
  }

  func close(reason: PopoverCloseReason = .programmatic(restoreFocus: true)) {
    AppState.shared.coordinator.close(reason: reason)
  }

  func isClosed() -> Bool {
    !AppState.shared.coordinator.isPresented
  }

  func toggleFilterPopover() {
    AppState.shared.coordinator.toggleFilterPopover()
  }

  func closeFilterPopover(restoreMainKey: Bool = false) {
    AppState.shared.coordinator.closeFilterPopover(restoreMainKey: restoreMainKey)
  }

  func updateHeaderHeight(_ height: CGFloat) {
    if abs(headerHeight - height) >= 0.5 {
      headerHeight = height
    }
    AppState.shared.coordinator.updateHeaderHeight(height)
  }

  func updateCategoryHeight(_ height: CGFloat) {
    if abs(categoryHeight - height) >= 0.5 {
      categoryHeight = height
    }
    AppState.shared.coordinator.updateCategoryHeight(height)
  }

  func updateExtraTopHeight(_ height: CGFloat) {
    if abs(extraTopHeight - height) >= 0.5 {
      extraTopHeight = height
    }
    AppState.shared.coordinator.updateExtraTopHeight(height)
  }

  func updateMeasuredListHeight(_ height: CGFloat) {
    AppState.shared.coordinator.updateMeasuredListHeight(height)
  }

  func notifyHistoryLayoutChanged() {
    AppState.shared.coordinator.notifyHistoryLayoutChanged()
  }

  func resetSearchFocus() {
    searchField?.allowsBecomingFirstResponder = false
    let window = searchField?.window ?? AppState.shared.coordinator.mainWindow
    window?.makeFirstResponder(nil)
  }

  @discardableResult
  func activateSearchFieldForTyping() -> Bool {
    guard let searchField,
          let window = searchField.window else {
      return false
    }

    searchField.allowsBecomingFirstResponder = true
    guard window.makeFirstResponder(searchField) else {
      return false
    }

    if let editor = searchField.currentEditor() as? NSTextView {
      let end = (editor.string as NSString).length
      editor.selectedRange = NSRange(location: end, length: 0)
      editor.inputContext?.activate()
    }
    return true
  }

  private func handleFirstKeyDown() {
    guard !AppState.shared.isEditingItem else { return }

    if isClosed() {
      open(source: .hotkey)
      state = .opening
      KeyboardShortcuts.disable(.popup)  // Handle events via eventsMonitor. Re-enable on popup close
      return
    }

    // Clipcove was not opened via shortcut. We assume toggle mode and close it
    close(reason: .hotkeyToggle)
  }

  private func handleEvent(_ event: NSEvent) -> NSEvent? {
    guard AppState.shared.coordinator.activeSessionID != nil,
          !AppState.shared.isEditingItem,
          NSApp.alertWindow == nil else {
      return event
    }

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
    let appState = AppState.shared
    let coordinator = appState.coordinator
    guard coordinator.activeSessionID != nil else {
      return event
    }

    let popoverWindow = coordinator.mainWindow
    let filterWindow = filterPopover.window
    let previewWindow = appState.preview.window

    if filterPopover.isShown,
       (event.window === popoverWindow || event.window === filterWindow || event.window === previewWindow),
       KeyChord(event) == .close {
      closeFilterPopover(restoreMainKey: true)
      return nil
    }

    guard let popoverWindow,
          popoverWindow.attachedSheet == nil,
          previewWindow?.attachedSheet == nil,
          event.window === popoverWindow || event.window === previewWindow else {
      return event
    }

    if let inputClient = popoverWindow.firstResponder as? NSTextInputClient,
       inputClient.hasMarkedText() {
      return event
    }
    if let previewWindow,
       event.window === previewWindow,
       let inputClient = previewWindow.firstResponder as? NSTextInputClient,
       inputClient.hasMarkedText() {
      return event
    }

    if isHotKeyCode(Int(event.keyCode)) {
      if !appState.isMultiSelecting, let item = History.shared.shortcutItem(for: event) {
        let modifierFlags = event.modifierFlags.intersection(Self.activeModifierMask)
        appState.navigator.select(item: item)
        appState.history.select(item, flags: modifierFlags)
        return nil
      }

      if state == .opening {
        state = .cycle
        // Next 'if' will highlight next item and then return nil
      }

      if state == .cycle {
        appState.navigator.highlightNext(allowCycle: true)
        return nil
      }

      if state == .toggle && isHotKeyModifiers(event.modifierFlags) {
        close(reason: .hotkeyToggle)
        return nil
      }
    }

    if event.window === previewWindow {
      popoverWindow.makeKey()
    }

    if PopupKeyHandler.handleKeyDown(event, appState: appState) {
      return nil
    }

    if searchField?.currentEditor() != nil {
      if event.window !== popoverWindow,
         let editor = searchField?.currentEditor() as? NSTextView {
        editor.interpretKeyEvents([event])
        return nil
      }
      return event
    }

    if isTypableKeyEvent(event) {
      if activateSearchFieldForTyping(),
         event.window !== popoverWindow,
         let editor = searchField?.currentEditor() as? NSTextView {
        editor.interpretKeyEvents([event])
        return nil
      }
      return event
    }

    if event.keyCode == 51,
       event.modifierFlags.intersection(Self.activeModifierMask).isEmpty,
       !appState.history.searchQuery.isEmpty {
      if activateSearchFieldForTyping(),
         event.window !== popoverWindow,
         let editor = searchField?.currentEditor() as? NSTextView {
        editor.deleteBackward(nil)
        return nil
      }
      return event
    }

    let commandModifiers = event.modifierFlags.intersection([.command, .control, .option])
    return commandModifiers.isEmpty ? nil : event
  }

  private func isTypableKeyEvent(_ event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags
      .intersection(.deviceIndependentFlagsMask)
      .subtracting([.capsLock, .shift, .numericPad, .function])
    guard modifiers.isEmpty else { return false }
    guard let characters = event.characters, !characters.isEmpty else { return false }

    return characters.unicodeScalars.contains { scalar in
      scalar.value >= 0x20
        && scalar.value != 0x7F
        && !(0xF700...0xF8FF).contains(scalar.value)
    }
  }

  private func handleFlagsChanged(_ event: NSEvent) -> NSEvent? {
    guard let sessionID = AppState.shared.coordinator.activeSessionID else {
      return event
    }

    // If we are in cycle mode, releasing modifiers triggers a selection
    if state == .cycle && allModifiersReleased(event) {
      let modifierFlags = event.modifierFlags.intersection(Self.activeModifierMask)
      state = .toggle
      AppState.shared.coordinator.scheduleIfSessionActive(sessionID) {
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

    return modifiers.intersection(Self.activeModifierMask) ==
      shortcut.modifiers.intersection(Self.activeModifierMask)
  }

  private func allModifiersReleased(_ event: NSEvent) -> Bool {
    event.modifierFlags.isDisjoint(with: Self.activeModifierMask)
  }
}
