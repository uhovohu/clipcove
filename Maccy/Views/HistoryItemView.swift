import Defaults
import SwiftUI

struct HistoryItemView: View {
  @Bindable var item: HistoryItemDecorator

  @Default(.showHexColorSwatch) private var showHexColorSwatch
  @Environment(AppState.self) private var appState

  private var colorSwatchImage: NSImage? {
    guard showHexColorSwatch else { return nil }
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
      image: item.thumbnailImage,
      accessoryImage: item.thumbnailImage != nil ? nil : colorSwatchImage,
      attributedTitle: item.attributedTitle,
      shortcuts: [],
      isSelected: item.isSelected,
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
    }
    .accessibilityAction(named: Text(item.isPinned ? "history_item_unpin_action" : "history_item_pin_action")) {
      appState.history.togglePin(item)
    }
    .accessibilityAction(named: Text("history_item_delete_action")) {
      appState.history.delete(item)
    }
  }
}
