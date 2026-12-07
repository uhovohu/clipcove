import SwiftUI
import UniformTypeIdentifiers

private enum PinReorderDrag {
  static let contentType = UTType(exportedAs: "com.uhovohu.Nook.pin-reorder")
}

struct PinsView: View {
  @Environment(AppState.self) private var appState

  var items: [HistoryItemDecorator]

  private var isDragAndDropEnabled: Bool {
    appState.history.searchQuery.isEmpty
  }

  var body: some View {
    if isDragAndDropEnabled {
      LazyVStack(spacing: 0) {
        ForEach(items) { item in
          HistoryItemView(item: item)
            .draggableItem(item)
        }
      }
      .draggableContainer(
        items: items,
        contentType: PinReorderDrag.contentType,
        dragPreview: { draggedItem in
          HistoryItemView(item: draggedItem)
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
          HistoryItemView(item: item)
        }
      }
    }
  }

  func move(from source: IndexSet, to destination: Int) {
    appState.history.movePin(from: source, to: destination)
  }
}
