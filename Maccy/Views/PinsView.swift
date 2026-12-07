import SwiftUI
import UniformTypeIdentifiers

private enum PinReorderDrag {
  static let contentType = UTType(exportedAs: "com.uhovohu.Nook.pin-reorder")
}

struct PinsView: View {
  @Environment(AppState.self) private var appState

  var items: [HistoryItemDecorator]
  var showHexColorSwatch: Bool
  var showApplicationIcons: Bool

  private var isDragAndDropEnabled: Bool {
    appState.history.canReorderPins
  }

  var body: some View {
    if isDragAndDropEnabled {
      LazyVStack(spacing: 0) {
        ForEach(items) { item in
          HistoryItemView(
            item: item,
            showHexColorSwatch: showHexColorSwatch,
            showApplicationIcons: showApplicationIcons
          )
          .draggableItem(item)
        }
      }
      .draggableContainer(
        items: items,
        contentType: PinReorderDrag.contentType,
        dragPreview: { draggedItem in
          HistoryItemView(
            item: draggedItem,
            showHexColorSwatch: showHexColorSwatch,
            showApplicationIcons: showApplicationIcons
          )
          .background(.regularMaterial)
          .clipShape(.rect(cornerRadius: Popup.cornerRadius, style: .continuous))
        },
        moveAction: { source, destination in
          withAnimation(.default.speed(2)) {
            move(from: source, to: destination)
          }
        }
      )
    } else {
      LazyVStack(spacing: 0) {
        ForEach(items) { item in
          HistoryItemView(
            item: item,
            showHexColorSwatch: showHexColorSwatch,
            showApplicationIcons: showApplicationIcons
          )
        }
      }
    }
  }

  func move(from source: IndexSet, to destination: Int) {
    appState.history.movePin(from: source, to: destination)
  }
}
