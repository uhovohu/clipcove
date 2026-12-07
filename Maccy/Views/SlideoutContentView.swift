import SwiftUI

struct SlideoutContentView: View {
  @Environment(AppState.self) var appState

  var body: some View {
    VStack(spacing: 0) {
      // Same row height and trailing inset as the search row next to it.
      ToolbarView()
        .padding(.trailing, Popup.headerTrailingPadding)
        .frame(height: Popup.headerHeight)

      // No divider under the toolbar: a small top gap separates it from the content.
      content
        .padding(.horizontal, Popup.previewPadding)
        .padding(.bottom, Popup.previewPadding)
        .padding(.top, 4)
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
