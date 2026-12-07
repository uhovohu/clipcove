import Foundation
import SwiftUI

@Observable
class NavigationManager {
  private var history: History

  init(history: History) {
    self.history = history
  }

  var scrollTarget: UUID?
  var leadSelection: UUID? {
    leadHistoryItem?.id
  }
  private(set) var leadHistoryItem: HistoryItemDecorator? {
    willSet {
      guard leadHistoryItem !== newValue else { return }
      if let previous = leadHistoryItem {
        previous.isSelected = false
        let isEditing = AppState.shared.editingItem?.id == previous.id
        previous.releasePreviewResources(preservePreviewText: isEditing)
      }
      newValue?.isSelected = true
    }
    didSet {
      guard oldValue?.id != leadHistoryItem?.id else { return }

      // Announce the visual selection change, keeping repeated navigation updates concise.
      if let item = leadHistoryItem {
        announceForAccessibility {
          var parts = [item.hasImage ?
                       NSLocalizedString("history_item_image_accessibility_generic", comment: "") :
                       item.title]
          if let application = item.application {
            parts.append(application)
          }
          if item.isPinned {
            parts.append(NSLocalizedString("history_item_pinned_accessibility_value", comment: ""))
          }
          return parts.joined(separator: ", ")
        }
      }

      let preview = AppState.shared.preview
      if let item = leadHistoryItem {
        preview.resetAutoOpenSuppression()
        preview.scheduleAutoOpen(for: item.id)
      } else {
        preview.cancelAutoOpen()
      }
      preview.selectionDidChange()
    }
  }

  var isDragAndDropInProgress: Bool = false {
    didSet {
      updateSelectionState()
    }
  }

  var hoverSelectionWhileKeyboardNavigating: UUID?
  var isKeyboardNavigating: Bool = true {
    didSet {
      updateSelectionState()
    }
  }

  private func updateSelectionState() {
    if !isKeyboardNavigating && !isDragAndDropInProgress,
       let hoverSelection = hoverSelectionWhileKeyboardNavigating {
      hoverSelectionWhileKeyboardNavigating = nil
      select(id: hoverSelection)
    }
  }

  @MainActor
  var isFirstItemHighlighted: Bool { history.firstVisibleNavItem == leadHistoryItem }

  private func scroll(to id: UUID?, item: HistoryItemDecorator? = nil) {
    scrollTarget = id
  }

  @MainActor
  func select(id: UUID) {
    if let item = history.visibleItem(withID: id) {
      select(item: item)
    } else {
      select(item: nil)
    }
  }

  func select(item: HistoryItemDecorator? = nil) {
    withTransaction(Transaction()) {
      selectWithoutScrolling(item: item)
      scroll(to: item?.id, item: item)
    }
  }

  @MainActor
  func selectWithoutScrolling(id: UUID) {
    if let item = history.visibleItem(withID: id) {
      selectWithoutScrolling(item: item)
    } else {
      selectWithoutScrolling(item: nil)
    }
  }

  func selectWithoutScrolling(item: HistoryItemDecorator? = nil) {
    leadHistoryItem = item
  }

  private func selectFromKeyboardNavigation(item: HistoryItemDecorator? = nil) {
    isKeyboardNavigating = true
    select(item: item)
  }

  @MainActor
  func highlightFirst() {
    if let item = history.firstVisibleNavItem {
      selectFromKeyboardNavigation(item: item)
    } else {
      selectFromKeyboardNavigation(item: nil)
    }
  }

  @MainActor
  func highlightPrevious() {
    guard let lead = leadSelection else { return }

    if let nextItem = history.visibleItem(beforeID: lead) {
      selectFromKeyboardNavigation(item: nextItem)
    } else {
      highlightFirst()
    }
  }

  @MainActor
  func highlightNext(allowCycle: Bool = false) {
    guard let lead = leadSelection else { return }

    if let nextItem = history.visibleItem(afterID: lead) {
      selectFromKeyboardNavigation(item: nextItem)
    } else if allowCycle {
      highlightFirst()
    }
  }

  @MainActor
  func highlightLast() {
    if let item = history.lastVisibleNavItem {
      selectFromKeyboardNavigation(item: item)
    }
  }
}
