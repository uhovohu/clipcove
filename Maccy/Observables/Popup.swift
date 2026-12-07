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

  var isPresented = false
  var needsResize = false
  var height: CGFloat = 0
  var headerHeight: CGFloat = 0
  var categoryHeight: CGFloat = 0
  var extraTopHeight: CGFloat = 0

  var minimumHeight: CGFloat {
    // Reserve space for 3 items
    return suitableHeight(for: 3 * Popup.itemHeight)
  }

  func previewHeight(for mainHeight: CGFloat) -> CGFloat {
    max(Self.previewMinHeight, (mainHeight * Self.previewHeightRatio).rounded())
  }

  @ObservationIgnored
  let filterPopover = FilterPopoverController()

  @ObservationIgnored
  weak var searchField: DeferredFocusTextField?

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
      matching: [.flagsChanged, .keyDown]
    ) { [weak self] event in
      self?.handleEvent(event) ?? event
    }
  }

  func deinitEventsMonitor() {
    guard let eventsMonitor else { return }

    NSEvent.removeMonitor(eventsMonitor)
    self.eventsMonitor = nil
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

  func toggleFilterPopover() {
    filterPopover.toggle()
  }

  func closeFilterPopover(restoreMainKey: Bool = false) {
    filterPopover.close(restoreMainKey: restoreMainKey)
  }

  func resetSearchFocus() {
    searchField?.allowsBecomingFirstResponder = false
    let window = searchField?.window ?? AppState.shared.appDelegate?.popover.window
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

  func preferredHeight(for newHeight: CGFloat) -> CGFloat {
    var height = newHeight

    let minHeight = max(headerHeight + categoryHeight + Self.verticalPadding, self.minimumHeight)

    height = max(height, minHeight)
    height = min(height, Self.maxHeight)
    return height
  }

  @MainActor
  func estimatedInitialHeight() -> CGFloat {
    let history = AppState.shared.history
    let effectiveHeader = headerHeight > 0 ? headerHeight : (Self.headerHeight + 1)
    let hasCategories = !HistoryCategory.displayedCategories(
      showCategories: Defaults[.showCategories],
      visibleCategories: Defaults[.visibleCategories]
    ).isEmpty
    let effectiveCategory = categoryHeight > 0 ? categoryHeight : (hasCategories ? Self.categoryBarHeight : 0)

    let showPinnedSeparately = history.selectedCategory == .all
    let topPinsVisible = showPinnedSeparately && !history.pinnedItems.isEmpty
    let scrollRowIDs = showPinnedSeparately
      ? history.unpinnedRowIDs
      : (history.pinnedItems.map(\.id) + history.unpinnedRowIDs)
    let topSeparatorVisible = !scrollRowIDs.isEmpty && topPinsVisible
    let scrollTopPadding = topSeparatorVisible ? Self.verticalSeparatorPadding : Self.verticalPadding
    let scrollBottomPadding = Self.verticalPadding

    let effectiveExtraTop: CGFloat
    if !topPinsVisible {
      effectiveExtraTop = 0
    } else if extraTopHeight > 0 {
      effectiveExtraTop = extraTopHeight
    } else {
      let availableBody = max(Self.itemHeight * 3, Self.maxHeight - effectiveHeader - effectiveCategory)
      let separatorOverhead = topSeparatorVisible ? (Self.verticalPadding + Self.verticalSeparatorPadding + 1) : 0
      let minUnpinnedHeight = 3 * Self.itemHeight + scrollTopPadding + scrollBottomPadding
      let maxPinned = scrollRowIDs.isEmpty
        ? availableBody
        : max(Self.itemHeight * 3, min(floor((availableBody - separatorOverhead) * 0.5), availableBody - separatorOverhead - minUnpinnedHeight))
      let pinnedHeight = min(history.estimatedPinnedHeight(maxHeight: maxPinned), maxPinned)
      effectiveExtraTop = pinnedHeight + separatorOverhead
    }

    let listHeight = history.estimatedScrollListHeight(
      rowIDs: scrollRowIDs,
      topPadding: scrollTopPadding,
      bottomPadding: scrollBottomPadding,
      maxHeight: Self.maxHeight
    )

    let rawTotal = listHeight + effectiveHeader + effectiveCategory + effectiveExtraTop
    let minTotal = 3 * Self.itemHeight + effectiveHeader + effectiveCategory + effectiveExtraTop
    return min(max(rawTotal, minTotal), Self.maxHeight)
  }

  func suitableHeight(for historyListHeight: CGFloat) -> CGFloat {
    return historyListHeight + headerHeight + categoryHeight + extraTopHeight
  }

  // List height to apply once the filter popover closes; resizing the main
  // popover while the child is shown makes the child jump.
  var pendingListHeight: CGFloat?

  func resize(height: CGFloat) {
    if AppState.shared.isFilterPopoverOpen {
      pendingListHeight = height
      return
    }
    pendingListHeight = nil
    self.height = suitableHeight(for: height)
    let targetHeight = preferredHeight(for: self.height)
    AppState.shared.appDelegate?.popover.updateSize(
      NSSize(width: Self.width, height: targetHeight)
    )
    AppState.shared.preview.updateSizeIfNeeded(mainHeight: targetHeight)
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
      if let item = History.shared.shortcutItem(for: event) {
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

    let appState = AppState.shared
    let popoverWindow = appState.appDelegate?.popover.window
    let filterWindow = filterPopover.window
    let previewWindow = appState.preview.window

    if filterPopover.isShown,
       (event.window === popoverWindow || event.window === filterWindow || event.window === previewWindow),
       KeyChord(event) == .close {
      closeFilterPopover(restoreMainKey: true)
      return nil
    }

    guard let popoverWindow,
          event.window === popoverWindow || event.window === previewWindow else {
      return event
    }

    if event.window === previewWindow {
      popoverWindow.makeKey()
    }

    if let inputClient = popoverWindow.firstResponder as? NSTextInputClient,
       inputClient.hasMarkedText() {
      return event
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
       event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock).isEmpty,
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
