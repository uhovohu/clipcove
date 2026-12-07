import SwiftUI

struct SlideoutContentView: View {
  @Environment(AppState.self) var appState

  var body: some View {
    VStack(spacing: 0) {
      // Same row height and leading inset as the search row next to it.
      ToolbarView()
        .padding(.leading, Popup.headerHorizontalPadding - (Popup.headerFilterButtonWidth - Popup.filterButtonIconSize) / 2)
        .frame(height: Popup.headerHeight)

      content
        .padding(.horizontal)
        .padding(.bottom)
    }
  }

  @ViewBuilder
  private var content: some View {
    VStack {
      if let item = appState.navigator.leadHistoryItem {
        PreviewItemView(item: item)
      } else if let pasteStack = appState.history.pasteStack,
        appState.navigator.pasteStackSelected {
        PasteStackPreviewView(pasteStack: pasteStack)
      } else {
        EmptyView()
      }
    }
  }

}
