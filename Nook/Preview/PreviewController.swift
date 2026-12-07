import AppKit
import Defaults
import Observation
import SwiftUI

@Observable
class PreviewController {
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
