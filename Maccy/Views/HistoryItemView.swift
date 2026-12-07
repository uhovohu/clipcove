import AppKit
import SwiftUI

struct HistoryItemView: View {
  @Bindable var item: HistoryItemDecorator
  var showHexColorSwatch: Bool
  var showApplicationIcons: Bool

  @Environment(AppState.self) private var appState

  private var colorSwatchImage: NSImage? {
    guard showHexColorSwatch, !item.hasImage else { return nil }
    return ColorImage.from(item.title)
  }

  private func performSelect() {
    if appState.isMultiSelecting {
      guard item.canMultiSelect else { return }
      appState.toggleMultiSelect(item)
      return
    }
    let flags = NSEvent.ModifierFlags.currentModifierFlags
    Task {
      appState.history.select(item, flags: flags)
    }
  }

  var body: some View {
    ListItemView(
      id: item.id,
      selectionId: item.id,
      appIcon: item.applicationImage,
      isImage: item.hasImage,
      image: item.thumbnailImage,
      accessoryImage: item.hasImage ? nil : colorSwatchImage,
      attributedTitle: item.attributedTitle,
      shortcuts: [],
      isSelected: item.isSelected,
      showIcons: showApplicationIcons,
      isMultiSelecting: appState.isMultiSelecting,
      canMultiSelect: item.canMultiSelect,
      multiSelectOrder: appState.multiSelectOrder(for: item.id),
      accessibilityLabel: item.accessibilityLabel
    ) {
      Text(verbatim: item.title)
    }
    .accessibilityIdentifier("copy-history-item")
    .buttonAction(performSelect)
    .previewRowAnchor(
      selectionId: item.id,
      // Only this row's own flag: reading the navigator here makes every row
      // re-render on selection updates, which cancels the click in progress.
      isActive: item.isSelected
    )
    .onAppear {
      item.ensureThumbnailImage()
      appState.history.handleRowAppear(id: item.id)
    }
    .onDisappear {
      item.cancelPendingThumbnailLoad()
    }
    .accessibilityAction(named: Text(item.isPinned ? "history_item_unpin_action" : "history_item_pin_action")) {
      appState.history.togglePin(item)
    }
    .accessibilityAction(named: Text("history_item_delete_action")) {
      appState.history.delete(item)
    }
  }
}
