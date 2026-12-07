import AppKit
import Defaults
import Foundation
import QuartzCore

typealias PopoverSessionID = UInt64

enum PopoverOpenSource: Equatable {
  case statusButton
  case hotkey
  case reopen
  case programmatic
}

enum PopoverCloseReason: Equatable {
  case statusButtonClick
  case escapeKey
  case hotkeyToggle
  case itemSelected
  case multiSelectCommit
  case clearHistory
  case statusMenu
  case outsideClickInternal
  case outsideClickOtherApp
  case appResignActive
  case programmatic(restoreFocus: Bool)

  var shouldRestoreFocus: Bool {
    switch self {
    case .statusButtonClick,
         .escapeKey,
         .hotkeyToggle,
         .itemSelected,
         .multiSelectCommit,
         .clearHistory:
      return true
    case .statusMenu,
         .outsideClickInternal,
         .outsideClickOtherApp,
         .appResignActive:
      return false
    case let .programmatic(restoreFocus):
      return restoreFocus
    }
  }
}

enum StatusMenuAction: Equatable {
  case openedSettings
  case openedAbout
  case cleanUpRange
  case clearHistory
  case togglePause
  case quit

  var keepsOwnWindowFocus: Bool {
    switch self {
    case .openedSettings, .openedAbout, .cleanUpRange, .quit:
      return true
    case .clearHistory, .togglePause:
      return false
    }
  }
}

/// Single source of truth for main popover and preview popover sizes.
/// Recomputes directly when any layout input changes, defers resizing while the
/// filter popover is open, and applies once when the filter popover closes.
@MainActor
final class PopoverLayout {
  private(set) var headerHeight: CGFloat = 0
  private(set) var categoryHeight: CGFloat = 0
  private(set) var extraTopHeight: CGFloat = 0
  private var hasFreshExtraTopMeasurement = false
  private var measuredListHeight: CGFloat?
  private(set) var isFilterPopoverOpen = false
  private var hasDeferredResize = false

  static func maxPinnedHeight(
    headerHeight: CGFloat,
    categoryHeight: CGFloat,
    historyEmpty: Bool,
    scrollTopPadding: CGFloat,
    scrollBottomPadding: CGFloat
  ) -> CGFloat {
    let effectiveHeader = headerHeight > 0 ? headerHeight : Popup.headerHeight
    let availableBody = max(Popup.itemHeight * 3, Popup.maxHeight - effectiveHeader - categoryHeight)
    if historyEmpty {
      return availableBody
    }
    let separatorOverhead = Popup.verticalPadding + Popup.verticalSeparatorPadding + 1
    let minUnpinnedHeight = 3 * Popup.itemHeight + scrollTopPadding + scrollBottomPadding
    let halfBody = floor((availableBody - separatorOverhead) * 0.5)
    return max(
      Popup.itemHeight * 3,
      min(halfBody, availableBody - separatorOverhead - minUnpinnedHeight)
    )
  }

  func previewHeight(forMainHeight mainHeight: CGFloat) -> CGFloat {
    max(Popup.previewMinHeight, (mainHeight * Popup.previewHeightRatio).rounded())
  }

  func targetPreviewSize(forMainHeight mainHeight: CGFloat) -> NSSize {
    NSSize(width: Popup.previewWidth, height: previewHeight(forMainHeight: mainHeight))
  }

  func targetMainSize(history: History) -> NSSize {
    NSSize(width: Popup.width, height: targetMainHeight(history: history))
  }

  func targetMainHeight(history: History) -> CGFloat {
    let effectiveHeader = headerHeight > 0 ? headerHeight : (Popup.headerHeight + 1)
    let hasCategories = !HistoryCategory.displayedCategories(
      showCategories: Defaults[.showCategories],
      visibleCategories: Defaults[.visibleCategories]
    ).isEmpty
    let effectiveCategory: CGFloat
    if !hasCategories {
      effectiveCategory = 0
    } else if categoryHeight > 0 {
      effectiveCategory = categoryHeight
    } else {
      effectiveCategory = Popup.categoryBarHeight
    }

    let showPinnedSeparately = history.selectedCategory == .all
    let topPinsVisible = showPinnedSeparately && !history.pinnedItems.isEmpty
    let scrollRowIDs = showPinnedSeparately
      ? history.unpinnedRowIDs
      : (history.pinnedItems.map(\.id) + history.unpinnedRowIDs)
    let topSeparatorVisible = !scrollRowIDs.isEmpty && topPinsVisible
    let scrollTopPadding = topSeparatorVisible ? Popup.verticalSeparatorPadding : Popup.verticalPadding
    let scrollBottomPadding = Popup.verticalPadding

    let effectiveExtraTop: CGFloat
    if !topPinsVisible {
      effectiveExtraTop = 0
    } else if hasFreshExtraTopMeasurement && extraTopHeight > 0 {
      effectiveExtraTop = extraTopHeight
    } else {
      let separatorOverhead = topSeparatorVisible ? (Popup.verticalPadding + Popup.verticalSeparatorPadding + 1) : 0
      let maxPinned = Self.maxPinnedHeight(
        headerHeight: effectiveHeader,
        categoryHeight: effectiveCategory,
        historyEmpty: scrollRowIDs.isEmpty,
        scrollTopPadding: scrollTopPadding,
        scrollBottomPadding: scrollBottomPadding
      )
      let pinnedHeight = min(history.estimatedPinnedHeight(maxHeight: maxPinned), maxPinned)
      effectiveExtraTop = pinnedHeight + separatorOverhead
    }

    let exactListHeight = history.estimatedScrollListHeight(
      rowIDs: scrollRowIDs,
      topPadding: scrollTopPadding,
      bottomPadding: scrollBottomPadding,
      maxHeight: Popup.maxHeight
    )
    let effectiveListHeight = max(measuredListHeight ?? 0, exactListHeight)

    let rawTotal = effectiveListHeight + effectiveHeader + effectiveCategory + effectiveExtraTop
    let minimumItemsHeight = 3 * Popup.itemHeight + effectiveHeader + effectiveCategory + effectiveExtraTop
    let minTotal = max(effectiveHeader + effectiveCategory + Popup.verticalPadding, minimumItemsHeight)
    return min(max(rawTotal, minTotal), Popup.maxHeight)
  }

  @discardableResult
  func updateHeaderHeight(_ height: CGFloat) -> Bool {
    guard abs(headerHeight - height) >= 0.5 else { return false }
    headerHeight = height
    return true
  }

  @discardableResult
  func updateCategoryHeight(_ height: CGFloat) -> Bool {
    guard abs(categoryHeight - height) >= 0.5 else { return false }
    categoryHeight = height
    return true
  }

  @discardableResult
  func updateExtraTopHeight(_ height: CGFloat) -> Bool {
    let changed = abs(extraTopHeight - height) >= 0.5 || !hasFreshExtraTopMeasurement
    extraTopHeight = height
    hasFreshExtraTopMeasurement = true
    return changed
  }

  @discardableResult
  func updateMeasuredListHeight(_ height: CGFloat) -> Bool {
    if let existing = measuredListHeight, abs(existing - height) < 0.5 {
      return false
    }
    measuredListHeight = height
    return true
  }

  func invalidateListMeasurements() {
    measuredListHeight = nil
    hasFreshExtraTopMeasurement = false
  }

  func markDeferredResize() {
    hasDeferredResize = true
  }

  /// Updates filter open state. Returns `true` if a deferred resize should now be applied.
  func setFilterPopoverOpen(_ isOpen: Bool) -> Bool {
    isFilterPopoverOpen = isOpen
    if !isOpen && hasDeferredResize {
      hasDeferredResize = false
      return true
    }
    return false
  }

  func clearDeferredResize() {
    hasDeferredResize = false
  }
}

/// Single main-thread authority deciding popover open/close, session lifecycle,
/// child popover coordination, focus return, and size synchronization.
@MainActor
final class PopoverCoordinator {
  enum State: Equatable {
    case closed
    case opening(sessionID: PopoverSessionID)
    case shown(sessionID: PopoverSessionID)
    case closing(sessionID: PopoverSessionID, reason: PopoverCloseReason)
  }

  private enum PendingPostShowAction {
    case previewManualToggle(sessionID: PopoverSessionID)
    case previewAutoShow(sessionID: PopoverSessionID, itemID: UUID)
    case filterToggle(sessionID: PopoverSessionID)

    var sessionID: PopoverSessionID {
      switch self {
      case let .previewManualToggle(id),
           let .previewAutoShow(id, _),
           let .filterToggle(id):
        return id
      }
    }
  }

  let layout = PopoverLayout()

  private(set) var state: State = .closed
  private(set) var previousApplication: NSRunningApplication?

  private var nextSessionID: PopoverSessionID = 0
  private var lastTornDownSessionID: PopoverSessionID = 0
  private var scheduledCloseSessionID: PopoverSessionID?

  private weak var mainPopover: MainPopoverPresenter?
  private weak var statusBarButton: NSStatusBarButton?

  private var isOpeningChildPopover = false
  private var pendingPostShowAction: PendingPostShowAction?

  // Records a leftMouseDown on the status bar button that already initiated close,
  // so its matching leftMouseUp does not immediately reopen the popover.
  private enum ConsumedStatusButtonClick {
    case eventNumber(Int)
    case nextMouseUp(recordedAt: CFTimeInterval)
  }

  private var consumedStatusButtonClick: ConsumedStatusButtonClick?

  // Status menu tracking state.
  private var statusMenuToken: UInt64 = 0
  private var pendingStatusMenuFocusApp: NSRunningApplication?
  private var lastStatusMenuAction: StatusMenuAction?

  // Global / app lifecycle monitors active only while a session is open.
  private var outsideClickMonitor: Any?
  private var resignActiveObserver: NSObjectProtocol?

  var activeSessionID: PopoverSessionID? {
    switch state {
    case let .opening(id), let .shown(id):
      return id
    case .closed, .closing:
      return nil
    }
  }

  var isPresented: Bool {
    activeSessionID != nil
  }

  var isShowAnimating: Bool {
    if case .opening = state { return true }
    return false
  }

  var mainWindow: NSWindow? {
    mainPopover?.window
  }

  var mainContentView: NSView? {
    mainPopover?.contentView
  }

  var mainContentHeight: CGFloat {
    mainPopover?.contentHeight ?? 0
  }

  private var shouldSuppressAutoClose: Bool {
    NSApp.alertWindow != nil || AppState.shared.suppressPopupAutoClose
  }

  private var isMouseDown: Bool {
    [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(NSApp.currentEvent?.type)
      || NSEvent.pressedMouseButtons != 0
  }

  func attach(mainPopover: MainPopoverPresenter, statusBarButton: NSStatusBarButton?) {
    self.mainPopover = mainPopover
    self.statusBarButton = statusBarButton
  }

  // MARK: - Open / Toggle / Close

  func openIfClosed(source: PopoverOpenSource) {
    if isPresented {
      if NSApp.isHidden {
        NSApp.unhideWithoutActivation()
      }
      NSApp.activate(ignoringOtherApps: true)
      mainPopover?.window?.makeKey()
      return
    }
    open(source: source)
  }

  func toggleFromStatusButton(event: NSEvent?) {
    if let consumed = consumedStatusButtonClick {
      consumedStatusButtonClick = nil
      let isMatchingMouseUp: Bool
      switch consumed {
      case let .eventNumber(number):
        isMatchingMouseUp = (event?.eventNumber ?? 0) == number
      case let .nextMouseUp(recordedAt):
        isMatchingMouseUp = (CACurrentMediaTime() - recordedAt) < 1.5
      }
      if isMatchingMouseUp {
        // Matching mouse-up for the leftMouseDown that already initiated close.
        if let sessionID = activeSessionID {
          close(reason: .statusButtonClick, expectedSessionID: sessionID)
        }
        return
      }
    }

    if isPresented {
      close(reason: .statusButtonClick)
    } else {
      open(source: .statusButton)
    }
  }

  func open(source: PopoverOpenSource) {
    guard case .closed = state,
          let mainPopover,
          let statusBarButton,
          !mainPopover.isShown else {
      return
    }

    let frontmost = NSWorkspace.shared.frontmostApplication
    if frontmost != NSRunningApplication.current {
      previousApplication = frontmost
    } else {
      previousApplication = nil
    }

    // Cancel any leftover status menu focus return because a new popover session is opening.
    pendingStatusMenuFocusApp = nil
    lastStatusMenuAction = nil
    statusMenuToken &+= 1
    consumedStatusButtonClick = nil
    scheduledCloseSessionID = nil
    pendingPostShowAction = nil

    nextSessionID &+= 1
    let sessionID = nextSessionID
    state = .opening(sessionID: sessionID)

    let appState = AppState.shared
    appState.history.cancelScheduledPopupCloseCleanup()
    appState.popup.resetSearchFocus()
    appState.popup.isPresented = true
    appState.popup.startKeyMonitor()

    layout.invalidateListMeasurements()
    layout.clearDeferredResize()
    let initialSize = layout.targetMainSize(history: appState.history)

    if NSApp.isHidden {
      NSApp.unhideWithoutActivation()
    }

    startSessionMonitors(for: sessionID)
    mainPopover.show(relativeTo: statusBarButton, size: initialSize)
    NSApp.activate(ignoringOtherApps: true)
    mainPopover.window?.makeKey()
  }

  func close(reason: PopoverCloseReason, expectedSessionID: PopoverSessionID? = nil) {
    guard let sessionID = activeSessionID else { return }
    if let expectedSessionID, expectedSessionID != sessionID {
      return
    }

    state = .closing(sessionID: sessionID, reason: reason)
    scheduledCloseSessionID = nil
    pendingPostShowAction = nil

    // Preserve previousApplication for status menu only until the menu finishes.
    if reason == .statusMenu {
      pendingStatusMenuFocusApp = previousApplication
      previousApplication = nil
    }

    // Always close child popovers before the main popover so AppKit never re-enters.
    AppState.shared.popup.filterPopover.closeIfShown()
    AppState.shared.preview.closeFromCoordinator()
    mainPopover?.closeIfShown()

    teardownSessionIfNeeded(sessionID: sessionID)
    applyFocusPolicy(for: reason)
    state = .closed
  }

  func scheduleIfSessionActive(
    _ sessionID: PopoverSessionID,
    action: @escaping @MainActor () -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.activeSessionID == sessionID else { return }
      action()
    }
  }

  private func scheduleClose(reason: PopoverCloseReason, for sessionID: PopoverSessionID) {
    guard activeSessionID == sessionID else { return }
    guard scheduledCloseSessionID != sessionID else { return }
    scheduledCloseSessionID = sessionID

    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.close(reason: reason, expectedSessionID: sessionID)
    }
  }

  private func teardownSessionIfNeeded(sessionID: PopoverSessionID) {
    guard lastTornDownSessionID != sessionID else { return }
    lastTornDownSessionID = sessionID

    stopSessionMonitors()
    pendingPostShowAction = nil
    scheduledCloseSessionID = nil

    let appState = AppState.shared
    appState.isFilterPopoverOpen = false
    _ = layout.setFilterPopoverOpen(false)
    layout.clearDeferredResize()

    appState.popup.resetSearchFocus()
    appState.popup.isPresented = false
    appState.popup.stopKeyMonitor()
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
    appState.history.handlePopupDidClose()
    appState.popup.reset()
  }

  // MARK: - Status Menu Coordination

  func beginStatusMenu() {
    statusMenuToken &+= 1
    lastStatusMenuAction = nil
    pendingStatusMenuFocusApp = nil
    consumedStatusButtonClick = nil

    if isPresented {
      // Keeps Clipcove active while the menu tracks (no flash), saving previousApplication.
      close(reason: .statusMenu)
    }
  }

  func recordStatusMenuAction(_ action: StatusMenuAction) {
    lastStatusMenuAction = action
    if action.keepsOwnWindowFocus {
      // Keep pendingStatusMenuFocusApp only for cleanUpRange (consumed by modal).
      if action != .cleanUpRange {
        pendingStatusMenuFocusApp = nil
      }
    }
  }

  func endStatusMenu() {
    let token = statusMenuToken
    DispatchQueue.main.async { [weak self] in
      guard let self, self.statusMenuToken == token else { return }
      let action = self.lastStatusMenuAction
      self.lastStatusMenuAction = nil

      if let action, action.keepsOwnWindowFocus {
        if action != .cleanUpRange {
          self.pendingStatusMenuFocusApp = nil
        }
        return
      }

      let targetApp = self.pendingStatusMenuFocusApp
      self.pendingStatusMenuFocusApp = nil

      guard !self.isPresented, NSApp.alertWindow == nil else { return }
      if let targetApp {
        self.restoreFocus(to: targetApp)
      }
    }
  }

  func restoreFocusAfterExternalModal(fallbackApp: NSRunningApplication?) {
    let targetApp = pendingStatusMenuFocusApp ?? fallbackApp
    pendingStatusMenuFocusApp = nil

    DispatchQueue.main.async { [weak self] in
      guard let self,
            !self.isPresented,
            NSApp.isActive,
            !self.hasOtherVisibleWindows else {
        return
      }
      self.restoreFocus(to: targetApp)
    }
  }

  // MARK: - Child Popovers (Preview & Filter)

  func togglePreviewManually() {
    switch state {
    case .closed, .closing:
      return
    case let .opening(sessionID):
      if case let .previewManualToggle(pendingID) = pendingPostShowAction, pendingID == sessionID {
        pendingPostShowAction = nil
      } else {
        pendingPostShowAction = .previewManualToggle(sessionID: sessionID)
      }
      return
    case let .shown(sessionID):
      let appState = AppState.shared
      appState.preview.cancelAutoOpen()

      if appState.preview.isOpen {
        appState.preview.setAutoOpenSuppressed(true)
        appState.preview.closeFromCoordinator()
      } else {
        guard appState.navigator.leadHistoryItem != nil else { return }
        appState.preview.setAutoOpenSuppressed(false)
        openPreview(sessionID: sessionID)
      }
    }
  }

  func requestAutoOpenPreview(sessionID: PopoverSessionID, itemID: UUID) {
    let appState = AppState.shared
    guard Defaults[.openPreviewAutomatically],
          appState.preview.canAutoOpen,
          !appState.preview.isOpen,
          appState.navigator.leadSelection == itemID else {
      return
    }

    switch state {
    case .closed, .closing:
      return
    case let .opening(currentID):
      guard currentID == sessionID else { return }
      // Never override an explicit manual toggle request.
      if case .previewManualToggle = pendingPostShowAction {
        return
      }
      pendingPostShowAction = .previewAutoShow(sessionID: sessionID, itemID: itemID)
    case let .shown(currentID):
      guard currentID == sessionID else { return }
      openPreview(sessionID: sessionID)
    }
  }

  private func openPreview(sessionID: PopoverSessionID) {
    guard case let .shown(currentID) = state,
          currentID == sessionID,
          let mainPopover,
          mainPopover.isShown,
          let mainView = mainPopover.contentView,
          mainView.window != nil else {
      return
    }

    let mainHeight = mainPopover.contentHeight > 0
      ? mainPopover.contentHeight
      : layout.targetMainHeight(history: AppState.shared.history)
    let previewSize = layout.targetPreviewSize(forMainHeight: mainHeight)

    isOpeningChildPopover = true
    _ = AppState.shared.preview.openFromCoordinator(
      in: mainView,
      size: previewSize,
      sessionID: sessionID
    )
    isOpeningChildPopover = false
  }

  func toggleFilterPopover() {
    switch state {
    case .closed, .closing:
      return
    case let .opening(sessionID):
      if case let .filterToggle(pendingID) = pendingPostShowAction, pendingID == sessionID {
        pendingPostShowAction = nil
      } else {
        pendingPostShowAction = .filterToggle(sessionID: sessionID)
      }
      return
    case .shown:
      let filterPopover = AppState.shared.popup.filterPopover
      if filterPopover.isShown {
        closeFilterPopover(restoreMainKey: true)
      } else {
        isOpeningChildPopover = true
        filterPopover.openIfReady()
        isOpeningChildPopover = false
      }
    }
  }

  func closeFilterPopover(restoreMainKey: Bool) {
    let filterPopover = AppState.shared.popup.filterPopover
    guard filterPopover.isShown else { return }
    filterPopover.closeIfShown()
    handleFilterClosed(applyDeferredLayout: isPresented)
    if restoreMainKey && isPresented {
      mainPopover?.window?.makeKey()
    }
  }

  private func handleFilterClosed(applyDeferredLayout: Bool) {
    AppState.shared.isFilterPopoverOpen = false
    let shouldApply = layout.setFilterPopoverOpen(false)
    if applyDeferredLayout && shouldApply {
      applyLayoutIfNeeded()
    }
  }

  // MARK: - Main Popover Delegate Events

  func mainPopoverShouldClose(_ popover: NSPopover) -> Bool {
    guard !shouldSuppressAutoClose else { return false }
    guard !isOpeningChildPopover else { return false }

    if isMouseDown && containsMouseLocation(NSEvent.mouseLocation) {
      return false
    }

    if isClickOnStatusBarButton() {
      if isContextMenuMouseEvent() {
        return false
      }
      if let sessionID = activeSessionID {
        recordConsumedStatusButtonClick()
        scheduleClose(reason: .statusButtonClick, for: sessionID)
      }
      return false
    }

    if let sessionID = activeSessionID {
      if isEscapeKeyEvent() {
        if NSApp.currentEvent?.timestamp == AppState.shared.handledEscapeTimestamp {
          return false
        }
        if AppState.shared.isMultiSelecting {
          AppState.shared.exitMultiSelect()
          return false
        }
        scheduleClose(reason: .escapeKey, for: sessionID)
      } else {
        scheduleClose(reason: .outsideClickInternal, for: sessionID)
      }
      return false
    }

    return true
  }

  func mainPopoverWillShow(_ popover: NSPopover) {
    AppState.shared.history.cancelScheduledPopupCloseCleanup()
    AppState.shared.popup.isPresented = true
    AppState.shared.history.reloadVisibleThumbnails()
  }

  func mainPopoverDidShow(_ popover: NSPopover) {
    guard case let .opening(sessionID) = state else { return }
    state = .shown(sessionID: sessionID)

    mainPopover?.window?.makeKey()
    AppState.shared.popup.resetSearchFocus()
    AppState.shared.popup.syncCycleStateIfNeeded()
    applyLayoutIfNeeded()

    if let pending = pendingPostShowAction {
      pendingPostShowAction = nil
      guard pending.sessionID == sessionID else { return }
      switch pending {
      case .previewManualToggle:
        togglePreviewManually()
      case let .previewAutoShow(id, itemID):
        requestAutoOpenPreview(sessionID: id, itemID: itemID)
      case .filterToggle:
        toggleFilterPopover()
      }
    }
  }

  func mainPopoverWillClose(_ popover: NSPopover) {
    switch state {
    case .closed:
      return
    case let .closing(sessionID, _):
      teardownSessionIfNeeded(sessionID: sessionID)
    case let .opening(sessionID), let .shown(sessionID):
      // AppKit initiated close directly without going through coordinator.close().
      let inferredReason: PopoverCloseReason = isEscapeKeyEvent() ? .escapeKey : .outsideClickInternal
      state = .closing(sessionID: sessionID, reason: inferredReason)
      AppState.shared.popup.filterPopover.closeIfShown()
      AppState.shared.preview.closeFromCoordinator()
      teardownSessionIfNeeded(sessionID: sessionID)
      applyFocusPolicy(for: inferredReason)
      state = .closed
    }
  }

  func mainPopoverDidClose(_ popover: NSPopover) {
    // Teardown already ran synchronously in close() / willClose(); nothing to re-run.
  }

  // MARK: - Preview Popover Delegate Events

  func previewPopoverShouldClose(_ popover: NSPopover) -> Bool {
    guard !shouldSuppressAutoClose else { return false }
    guard !isOpeningChildPopover else { return false }

    if isMouseDown && containsMouseLocation(NSEvent.mouseLocation) {
      return false
    }

    if isClickOnStatusBarButton() {
      if isContextMenuMouseEvent() {
        return false
      }
      if let sessionID = activeSessionID {
        recordConsumedStatusButtonClick()
        scheduleClose(reason: .statusButtonClick, for: sessionID)
      }
      return false
    }

    if let sessionID = activeSessionID {
      if isEscapeKeyEvent() {
        if NSApp.currentEvent?.timestamp == AppState.shared.handledEscapeTimestamp {
          return false
        }
        if AppState.shared.isMultiSelecting {
          AppState.shared.exitMultiSelect()
          return false
        }
        scheduleClose(reason: .escapeKey, for: sessionID)
      } else {
        scheduleClose(reason: .outsideClickInternal, for: sessionID)
      }
      return false
    }

    return true
  }

  func previewPopoverDidCloseExternally() {
    // Only happens if AppKit closed the preview without coordinator.close().
    if let sessionID = activeSessionID {
      scheduleClose(reason: .outsideClickInternal, for: sessionID)
    }
  }

  // MARK: - Filter Popover Delegate Events

  func filterPopoverShouldClose(_ popover: NSPopover) -> Bool {
    let filterPopover = AppState.shared.popup.filterPopover
    if filterPopover.isClickOnAnchorView() {
      return false
    }
    if filterPopover.containsMouseLocation(NSEvent.mouseLocation) {
      return false
    }

    // Clicks inside the main or preview bubble close only the filter popover.
    let mouse = NSEvent.mouseLocation
    if (mainPopover?.containsMouseLocation(mouse) == true)
        || AppState.shared.preview.containsMouseLocation(mouse) {
      return true
    }

    if isClickOnStatusBarButton() {
      if isContextMenuMouseEvent() {
        return false
      }
      if let sessionID = activeSessionID {
        recordConsumedStatusButtonClick()
        scheduleClose(reason: .statusButtonClick, for: sessionID)
      }
      return false
    }

    if let sessionID = activeSessionID {
      if isEscapeKeyEvent() {
        closeFilterPopover(restoreMainKey: true)
        return false
      }
      scheduleClose(reason: .outsideClickInternal, for: sessionID)
      return false
    }

    return true
  }

  func filterPopoverWillShow(_ popover: NSPopover) {
    AppState.shared.isFilterPopoverOpen = true
    _ = layout.setFilterPopoverOpen(true)
  }

  func filterPopoverDidCloseExternally() {
    handleFilterClosed(applyDeferredLayout: isPresented)
  }

  // MARK: - Layout Synchronization

  func updateHeaderHeight(_ height: CGFloat) {
    if layout.updateHeaderHeight(height) {
      applyLayoutIfNeeded()
    }
  }

  func updateCategoryHeight(_ height: CGFloat) {
    if layout.updateCategoryHeight(height) {
      applyLayoutIfNeeded()
    }
  }

  func updateExtraTopHeight(_ height: CGFloat) {
    if layout.updateExtraTopHeight(height) {
      applyLayoutIfNeeded()
    }
  }

  func updateMeasuredListHeight(_ height: CGFloat) {
    if layout.updateMeasuredListHeight(height) {
      applyLayoutIfNeeded()
    }
  }

  func notifyHistoryLayoutChanged() {
    layout.invalidateListMeasurements()
    applyLayoutIfNeeded()
  }

  func applyLayoutIfNeeded() {
    guard isPresented, let mainPopover else { return }

    if layout.isFilterPopoverOpen {
      layout.markDeferredResize()
      return
    }

    let targetMainSize = layout.targetMainSize(history: AppState.shared.history)
    if mainPopover.contentSize != targetMainSize {
      mainPopover.updateSize(targetMainSize)
    }

    let targetPreviewSize = layout.targetPreviewSize(forMainHeight: targetMainSize.height)
    AppState.shared.preview.updateSizeIfNeeded(targetPreviewSize)
  }

  // MARK: - Geometry & Focus

  func containsMouseLocation(_ point: NSPoint) -> Bool {
    if mainPopover?.containsMouseLocation(point) == true {
      return true
    }
    if AppState.shared.preview.containsMouseLocation(point) {
      return true
    }
    if AppState.shared.popup.filterPopover.containsMouseLocation(point) {
      return true
    }
    return false
  }

  func restoreMainWindowKeyIfNeeded() {
    guard isPresented,
          !AppState.shared.isEditingItem,
          !AppState.shared.isFilterPopoverOpen,
          let mainWindow = mainPopover?.window,
          mainWindow.isVisible else {
      return
    }
    if NSApp.keyWindow !== mainWindow {
      mainWindow.makeKey()
    }
  }

  private func applyFocusPolicy(for reason: PopoverCloseReason) {
    if reason == .statusMenu {
      // Previous application was transferred to pendingStatusMenuFocusApp.
      return
    }

    let targetApp = previousApplication
    previousApplication = nil

    if reason.shouldRestoreFocus {
      restoreFocus(to: targetApp)
    }
  }

  private func restoreFocus(to targetApp: NSRunningApplication?) {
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

  private var hasOtherVisibleWindows: Bool {
    let excludedWindows: [NSWindow?] = [
      mainPopover?.window,
      AppState.shared.preview.window,
      AppState.shared.popup.filterPopover.window
    ]
    return NSApp.windows.contains { candidate in
      !excludedWindows.contains(where: { $0 === candidate })
        && candidate.isVisible
        && candidate.level == .normal
    }
  }

  // MARK: - Event Helpers & Session Monitors

  private func startSessionMonitors(for sessionID: PopoverSessionID) {
    stopSessionMonitors()

    // Clicks that go to other apps (e.g. another menu bar item that does not
    // activate its app) never reach the transient popover, so watch for them.
    outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self,
              self.activeSessionID == sessionID,
              !self.shouldSuppressAutoClose else {
          return
        }
        // While a popover is still animating in, its window can let a click
        // through to the app behind it. A click over any of our bubbles is ours.
        let location = NSEvent.mouseLocation
        if self.containsMouseLocation(location) || self.isPointOnStatusBarButton(location) {
          return
        }
        self.close(reason: .outsideClickOtherApp, expectedSessionID: sessionID)
      }
    }

    resignActiveObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification,
      object: NSApp,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self,
              self.activeSessionID == sessionID,
              !self.shouldSuppressAutoClose else {
          return
        }
        self.close(reason: .appResignActive, expectedSessionID: sessionID)
      }
    }
  }

  private func stopSessionMonitors() {
    if let outsideClickMonitor {
      NSEvent.removeMonitor(outsideClickMonitor)
      self.outsideClickMonitor = nil
    }
    if let resignActiveObserver {
      NotificationCenter.default.removeObserver(resignActiveObserver)
      self.resignActiveObserver = nil
    }
  }

  private func recordConsumedStatusButtonClick() {
    if let event = NSApp.currentEvent,
       event.type == .leftMouseDown,
       event.eventNumber != 0 {
      consumedStatusButtonClick = .eventNumber(event.eventNumber)
    } else {
      consumedStatusButtonClick = .nextMouseUp(recordedAt: CACurrentMediaTime())
    }
  }

  private func isEscapeKeyEvent() -> Bool {
    NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.keyCode == 53
  }

  private func isContextMenuMouseEvent() -> Bool {
    let event = NSApp.currentEvent
    let isRightMouse = event?.type == .rightMouseDown || (NSEvent.pressedMouseButtons & 0b10) != 0
    if isRightMouse {
      return true
    }
    let modifiers = (event?.modifierFlags ?? [])
      .union(NSEvent.modifierFlags)
      .intersection(.deviceIndependentFlagsMask)
    return modifiers.contains(.control)
  }

  private func isClickOnStatusBarButton() -> Bool {
    let isMouseDown = [.leftMouseDown, .rightMouseDown].contains(NSApp.currentEvent?.type)
      || (NSEvent.pressedMouseButtons & 0b11) != 0
    guard isMouseDown else { return false }
    return isPointOnStatusBarButton(NSEvent.mouseLocation)
  }

  private func isPointOnStatusBarButton(_ point: NSPoint) -> Bool {
    guard let button = statusBarButton,
          let buttonWindow = button.window else {
      return false
    }
    let buttonFrameInScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
    return buttonFrameInScreen.contains(point)
  }
}
