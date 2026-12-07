import SwiftData
import SwiftUI

struct ContentView: View {
  @State private var appState = AppState.shared

  var body: some View {
    KeyHandlingView {
      VStack(spacing: 0) {
        HeaderView(
          controller: appState.preview
        )

        CategoryTabsView(selectedCategory: $appState.history.selectedCategory)

        VStack(alignment: .leading, spacing: 0) {
          HistoryListView(
            searchQuery: $appState.history.searchQuery
          )
        }
        .animation(.default.speed(3), value: appState.history.listAnimationRevision)
        .onMouseMove {
          appState.navigator.isKeyboardNavigating = false
        }
      }
      .frame(width: Popup.width, alignment: .leading)
      .frame(minHeight: 0)
      .layoutPriority(1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .environment(appState)
    .environment(appState.modifierFlags)
    .environment(\.scenePhase, appState.popup.isPresented ? .active : .background)
    .onChange(of: appState.isEditingItem) { _, isEditingItem in
      if !isEditingItem {
        appState.coordinator.restoreMainWindowKeyIfNeeded()
        appState.popup.resetSearchFocus()
      }
    }
  }
}

#Preview {
  ContentView()
    .environment(\.locale, .init(identifier: "en"))
    .modelContainer(Storage.shared.container)
}
