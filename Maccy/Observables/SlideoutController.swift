import AppKit
import Defaults
import Observation
import QuartzCore
import SwiftUI

@Observable
class SlideoutController {
  var isOpen = false

  @ObservationIgnored
  private lazy var popoverController = PreviewPopoverController { [weak self] in
    self?.handleExternalClose()
  }

  private var autoOpenTask: Task<Void, Never>?
  private var autoOpenSuppressed = false
  private var autoOpenEnabled = true

  var window: NSWindow? {
    popoverController.window
  }

  var canAutoOpen: Bool {
    autoOpenEnabled && !autoOpenSuppressed
  }

  func containsMouseLocation(_ point: NSPoint) -> Bool {
    popoverController.containsMouseLocation(point)
  }

  /// Manual preview toggle (header button or preview shortcut only).
  func togglePreview() {
    AppState.shared.coordinator.togglePreviewManually()
  }

  /// Coordinator-owned open primitive.
  func openFromCoordinator(in mainView: NSView, size: NSSize, sessionID: PopoverSessionID) -> Bool {
    cancelAutoOpen()
    if popoverController.open(in: mainView, size: size, sessionID: sessionID) {
      isOpen = true
      return true
    }
    return false
  }

  /// Coordinator-owned close primitive.
  func closeFromCoordinator() {
    cancelAutoOpen()
    popoverController.closeIfShown()
    isOpen = false
    releaseLeadPreviewResources()
  }

  func updateSizeIfNeeded(_ size: NSSize) {
    popoverController.updateSizeIfNeeded(size)
  }

  func selectedRowFrameDidChange(_ frame: CGRect, selectionId: UUID) {
    popoverController.selectedRowFrameDidChange(frame, selectionId: selectionId)
  }

  func selectedRowDidDisappear(selectionId: UUID) {
    popoverController.selectedRowDidDisappear(selectionId: selectionId)
  }

  func registerScrollView(_ scrollView: NSScrollView) {
    popoverController.registerScrollView(scrollView)
  }

  func scrollViewDidScroll() {
    popoverController.scrollViewDidScroll()
  }

  func selectionDidChange() {
    popoverController.selectionDidChange()
  }

  /// Idempotent auto-open request bound to the active popover session and item ID.
  func scheduleAutoOpen(for itemID: UUID? = nil) {
    cancelAutoOpen()

    guard Defaults[.openPreviewAutomatically] else { return }
    guard autoOpenEnabled else { return }
    guard !autoOpenSuppressed else { return }
    guard !isOpen else { return }

    let coordinator = AppState.shared.coordinator
    guard let sessionID = coordinator.activeSessionID,
          let targetItemID = itemID ?? AppState.shared.navigator.leadSelection else {
      return
    }

    autoOpenTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(Defaults[.previewDelay]))
      guard !Task.isCancelled, let self else { return }
      guard Defaults[.openPreviewAutomatically],
            self.autoOpenEnabled,
            !self.autoOpenSuppressed,
            !self.isOpen else {
        return
      }

      AppState.shared.coordinator.requestAutoOpenPreview(
        sessionID: sessionID,
        itemID: targetItemID
      )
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

  func setAutoOpenSuppressed(_ suppressed: Bool) {
    autoOpenSuppressed = suppressed
  }

  func resetAutoOpenSuppression() {
    autoOpenSuppressed = false
  }

  private func handleExternalClose() {
    cancelAutoOpen()
    isOpen = false
    releaseLeadPreviewResources()
    AppState.shared.coordinator.previewPopoverDidCloseExternally()
  }

  private func releaseLeadPreviewResources() {
    if let lead = AppState.shared.navigator.leadHistoryItem {
      let isEditing = AppState.shared.editingItem?.id == lead.id
      lead.releasePreviewResources(preservePreviewText: isEditing)
    }
  }
}

@MainActor
private final class PreviewPopoverController: NSObject, NSPopoverDelegate {
  private enum PositioningTarget {
    case row(rect: NSRect, selectionId: UUID)
    case listMidpoint(rect: NSRect)

    var rect: NSRect {
      switch self {
      case let .row(rect, _), let .listMidpoint(rect):
        return rect
      }
    }
  }

  private let onExternalClose: () -> Void
  private var activePopover: NSPopover?
  // Retain closing popovers until popoverDidClose so AppKit never dereferences
  // a deallocated popover during rapid toggles or fade-out.
  private var retiringPopovers: Set<NSPopover> = []
  private var activeSessionID: PopoverSessionID?

  // Selected row frame in the main SwiftUI hierarchy's global space.
  private var selectedRowFrame: CGRect?
  private var selectedRowId: UUID?
  private weak var scrollView: NSScrollView?

  private var currentPositioningRect: NSRect?
  private var targetPositioningRect: NSRect?
  private var lastTargetWasRow = false
  private var lastPositionedRowId: UUID?

  private var displayLink: CADisplayLink?
  private var lastStepTimestamp: CFTimeInterval = 0
  private var midpointFallbackTask: Task<Void, Never>?
  private var windowKeyObserver: NSObjectProtocol?

  init(onExternalClose: @escaping () -> Void) {
    self.onExternalClose = onExternalClose
    super.init()
  }

  isolated deinit {
    stopDisplayLink()
    cancelMidpointFallback()
    removeWindowKeyObserver()
  }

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

  func open(in mainView: NSView, size: NSSize, sessionID: PopoverSessionID) -> Bool {
    guard activePopover == nil, mainView.window != nil else {
      return false
    }

    let hostingController = firstMouseViewController(
      SlideoutContentView()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(AppState.shared)
        .environment(AppState.shared.modifierFlags)
    )

    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentViewController = hostingController
    popover.delegate = self
    popover.contentSize = size

    let target = resolveTarget(in: mainView)
    let initialRect = target.rect

    activePopover = popover
    activeSessionID = sessionID
    currentPositioningRect = initialRect
    targetPositioningRect = initialRect
    recordTargetMetadata(target)

    popover.show(relativeTo: initialRect, of: mainView, preferredEdge: .minX)
    observeWindowKeyIfNeeded(sessionID: sessionID)
    AppState.shared.coordinator.restoreMainWindowKeyIfNeeded()
    return true
  }

  func closeIfShown() {
    resetActiveState()
    guard let popover = activePopover else { return }
    activePopover = nil
    activeSessionID = nil

    if popover.isShown {
      retiringPopovers.insert(popover)
      popover.close()
    } else {
      popover.delegate = nil
    }
  }

  func updateSizeIfNeeded(_ targetSize: NSSize) {
    guard let popover = activePopover, popover.isShown else { return }
    if popover.contentSize != targetSize {
      popover.contentSize = targetSize
    }
    updatePosition(fromScroll: false)
  }

  func selectedRowFrameDidChange(_ frame: CGRect, selectionId: UUID) {
    guard selectionId == AppState.shared.navigator.leadSelection else { return }
    selectedRowFrame = frame
    selectedRowId = selectionId
    if isShown && frame.height > 0 {
      // The same row moving (scrolling, layout) follows directly; a new row animates.
      updatePosition(fromScroll: lastTargetWasRow && lastPositionedRowId == selectionId)
    }
  }

  func selectedRowDidDisappear(selectionId: UUID) {
    guard selectedRowId == selectionId else { return }
    selectedRowFrame = nil
    selectedRowId = nil
    if isShown {
      updatePosition(fromScroll: false)
    }
  }

  func registerScrollView(_ scrollView: NSScrollView) {
    self.scrollView = scrollView
  }

  func scrollViewDidScroll() {
    guard isShown else { return }
    updatePosition(fromScroll: true)
  }

  func selectionDidChange() {
    guard isShown else { return }
    updatePosition(fromScroll: false)
  }

  // MARK: - NSPopoverDelegate

  func popoverDidShow(_ notification: Notification) {
    guard let shown = notification.object as? NSPopover,
          shown === activePopover,
          let sessionID = activeSessionID else {
      return
    }
    observeWindowKeyIfNeeded(sessionID: sessionID)
    AppState.shared.coordinator.restoreMainWindowKeyIfNeeded()
  }

  func popoverShouldClose(_ popover: NSPopover) -> Bool {
    guard popover === activePopover else { return true }
    return AppState.shared.coordinator.previewPopoverShouldClose(popover)
  }

  func popoverWillClose(_ notification: Notification) {
    guard let closed = notification.object as? NSPopover else { return }
    guard closed === activePopover else {
      // Already retired programmatically by closeIfShown().
      return
    }

    retiringPopovers.insert(closed)
    activePopover = nil
    activeSessionID = nil
    resetActiveState()
    onExternalClose()
  }

  func popoverDidClose(_ notification: Notification) {
    guard let closed = notification.object as? NSPopover else { return }
    closed.delegate = nil
    retiringPopovers.remove(closed)

    if closed === activePopover {
      activePopover = nil
      activeSessionID = nil
      resetActiveState()
      onExternalClose()
    }
  }

  // MARK: - Positioning

  private func updatePosition(fromScroll: Bool) {
    guard let popover = activePopover, popover.isShown,
          let mainView = AppState.shared.coordinator.mainContentView,
          mainView.window != nil else {
      return
    }

    let target = resolveTarget(in: mainView)
    switch target {
    case let .row(rect, selectionId):
      cancelMidpointFallback()
      let isContinuousVisibleScroll = fromScroll
        && lastTargetWasRow
        && lastPositionedRowId == selectionId
      recordTargetMetadata(target)
      movePositioningRect(to: rect, in: mainView, popover: popover, animate: !isContinuousVisibleScroll)

    case let .listMidpoint(rect):
      let hasSelection = AppState.shared.navigator.leadSelection != nil
      let hasPendingScroll = AppState.shared.navigator.scrollTarget != nil

      if fromScroll && !hasPendingScroll {
        cancelMidpointFallback()
        recordTargetMetadata(target)
        movePositioningRect(to: rect, in: mainView, popover: popover, animate: true)
      } else if !hasSelection {
        cancelMidpointFallback()
        recordTargetMetadata(target)
        movePositioningRect(to: rect, in: mainView, popover: popover, animate: true)
      } else {
        // Wait briefly for SwiftUI layout / scrollTo to bring the newly selected row into view.
        scheduleMidpointFallback()
      }
    }
  }

  private func scheduleMidpointFallback() {
    cancelMidpointFallback()
    guard let sessionID = activeSessionID else { return }
    midpointFallbackTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(60))
      guard !Task.isCancelled, let self,
            self.activeSessionID == sessionID,
            AppState.shared.coordinator.activeSessionID == sessionID,
            let popover = self.activePopover, popover.isShown,
            let mainView = AppState.shared.coordinator.mainContentView,
            mainView.window != nil else {
        return
      }

      let target = self.resolveTarget(in: mainView)
      self.recordTargetMetadata(target)
      self.movePositioningRect(to: target.rect, in: mainView, popover: popover, animate: true)
    }
  }

  private func cancelMidpointFallback() {
    midpointFallbackTask?.cancel()
    midpointFallbackTask = nil
  }

  private func recordTargetMetadata(_ target: PositioningTarget) {
    switch target {
    case let .row(_, selectionId):
      lastTargetWasRow = true
      lastPositionedRowId = selectionId
    case .listMidpoint:
      lastTargetWasRow = false
      lastPositionedRowId = nil
    }
  }

  private func resolveTarget(in mainView: NSView) -> PositioningTarget {
    let leadSelection = AppState.shared.navigator.leadSelection
    if let leadSelection,
       let rowFrame = selectedRowFrame,
       selectedRowId == leadSelection,
       rowFrame.height > 0 {
      // SwiftUI's global space is the window (top-left origin), which in a
      // popover also includes the arrow above the content.
      let windowHeight = mainView.window?.frame.height ?? mainView.bounds.height
      let rowInWindow = NSRect(x: rowFrame.minX, y: windowHeight - rowFrame.maxY,
                               width: rowFrame.width, height: rowFrame.height)
      let rowRect = mainView.convert(rowInWindow, from: nil)
      // Rows scroll under the header and category bar; only the part below them is visible.
      let topInset = AppState.shared.popup.headerHeight + AppState.shared.popup.categoryHeight
      var clipBounds = mainView.bounds
      clipBounds.size.height = max(0, clipBounds.height - topInset)
      if mainView.isFlipped {
        clipBounds.origin.y = topInset
      }

      let visibleRowRect = rowRect.intersection(clipBounds)
      if !visibleRowRect.isNull && visibleRowRect.height >= 1 {
        let rect = clampToMainBounds(
          NSRect(
            x: mainView.bounds.minX,
            y: visibleRowRect.minY,
            width: mainView.bounds.width,
            height: visibleRowRect.height
          ),
          in: mainView
        )
        return .row(rect: rect, selectionId: leadSelection)
      }
    }

    return .listMidpoint(rect: computeVisibleMidpointRect(in: mainView))
  }

  private func computeVisibleMidpointRect(in mainView: NSView) -> NSRect {
    let bounds = mainView.bounds
    if let scrollView, scrollView.window === mainView.window {
      let clipView = scrollView.contentView
      let clipRect = clipView.convert(clipView.bounds, to: mainView).intersection(bounds)
      if !clipRect.isNull && clipRect.height >= Popup.itemHeight {
        let midY = clipRect.midY
        return clampToMainBounds(
          NSRect(x: bounds.minX, y: midY - 0.5, width: bounds.width, height: 1),
          in: mainView
        )
      }
    }

    let topInset = AppState.shared.popup.headerHeight + AppState.shared.popup.categoryHeight
    let listHeight = max(1, bounds.height - topInset)
    let midY: CGFloat = mainView.isFlipped ? (topInset + listHeight / 2) : (listHeight / 2)
    return clampToMainBounds(
      NSRect(x: bounds.minX, y: midY - 0.5, width: bounds.width, height: 1),
      in: mainView
    )
  }

  private func clampToMainBounds(_ rect: NSRect, in view: NSView) -> NSRect {
    let bounds = view.bounds
    guard bounds.width > 0, bounds.height > 0 else { return bounds }

    let height = min(max(rect.height, 1), bounds.height)
    let minY = bounds.minY
    let maxY = bounds.maxY - height
    let y = min(max(rect.origin.y, minY), maxY)
    // A 1 pt strip on the leading edge: the arrow only needs the vertical span,
    // and a positioning rect covering the row stops that row taking clicks.
    return NSRect(x: bounds.minX, y: y, width: 1, height: height)
  }

  private func movePositioningRect(
    to rect: NSRect,
    in mainView: NSView,
    popover: NSPopover,
    animate: Bool
  ) {
    let clamped = clampToMainBounds(rect, in: mainView)
    targetPositioningRect = clamped

    guard animate, let current = currentPositioningRect else {
      stopDisplayLink()
      applyPositioningRect(clamped, to: popover)
      return
    }

    if abs(clamped.origin.y - current.origin.y) < 0.5
        && abs(clamped.size.height - current.size.height) < 0.5 {
      stopDisplayLink()
      applyPositioningRect(clamped, to: popover)
      return
    }

    startDisplayLinkIfNeeded(on: mainView)
  }

  private func applyPositioningRect(_ rect: NSRect, to popover: NSPopover) {
    currentPositioningRect = rect
    if popover.positioningRect != rect {
      popover.positioningRect = rect
    }
  }

  private func startDisplayLinkIfNeeded(on view: NSView) {
    guard displayLink == nil, view.window != nil else { return }
    lastStepTimestamp = 0
    let link = view.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
    link.add(to: .main, forMode: .common)
    displayLink = link
  }

  private func stopDisplayLink() {
    displayLink?.invalidate()
    displayLink = nil
    lastStepTimestamp = 0
  }

  @objc
  private func handleDisplayLink(_ link: CADisplayLink) {
    guard let popover = activePopover, popover.isShown,
          let mainView = AppState.shared.coordinator.mainContentView,
          mainView.window != nil,
          let target = targetPositioningRect else {
      stopDisplayLink()
      return
    }

    let clampedTarget = clampToMainBounds(target, in: mainView)
    guard var current = currentPositioningRect else {
      applyPositioningRect(clampedTarget, to: popover)
      stopDisplayLink()
      return
    }

    let now = link.timestamp
    let dt = lastStepTimestamp > 0
      ? min(max(now - lastStepTimestamp, 1.0 / 240.0), 1.0 / 20.0)
      : (1.0 / 60.0)
    lastStepTimestamp = now

    let tau: CGFloat = 0.032
    let alpha = 1.0 - exp(-CGFloat(dt) / tau)

    let nextY = current.origin.y + (clampedTarget.origin.y - current.origin.y) * alpha
    let nextHeight = current.size.height + (clampedTarget.size.height - current.size.height) * alpha

    if abs(clampedTarget.origin.y - nextY) < 0.5 && abs(clampedTarget.size.height - nextHeight) < 0.5 {
      applyPositioningRect(clampedTarget, to: popover)
      stopDisplayLink()
    } else {
      current.origin.x = clampedTarget.origin.x
      current.origin.y = nextY
      current.size.width = clampedTarget.size.width
      current.size.height = nextHeight
      applyPositioningRect(clampToMainBounds(current, in: mainView), to: popover)
    }
  }

  // MARK: - Key Window & Cleanup

  private func observeWindowKeyIfNeeded(sessionID: PopoverSessionID) {
    guard windowKeyObserver == nil, let popoverWindow = window else { return }
    windowKeyObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didBecomeKeyNotification,
      object: popoverWindow,
      queue: .main
    ) { [weak self] _ in
      RunLoop.main.perform(inModes: [.default]) { [weak self] in
        MainActor.assumeIsolated {
          guard let self,
                self.activeSessionID == sessionID,
                AppState.shared.coordinator.activeSessionID == sessionID else {
            return
          }
          AppState.shared.coordinator.restoreMainWindowKeyIfNeeded()
        }
      }
    }
  }

  private func removeWindowKeyObserver() {
    if let windowKeyObserver {
      NotificationCenter.default.removeObserver(windowKeyObserver)
      self.windowKeyObserver = nil
    }
  }

  private func resetActiveState() {
    stopDisplayLink()
    cancelMidpointFallback()
    removeWindowKeyObserver()
    currentPositioningRect = nil
    targetPositioningRect = nil
    lastTargetWasRow = false
    lastPositionedRowId = nil
  }
}
