import SwiftData
import SwiftUI

struct ContentView: View {
  @State private var appState = AppState.shared
  @State private var modifierFlags = ModifierFlags()

  @FocusState private var searchFocused: Bool

  var body: some View {
    KeyHandlingView(searchQuery: $appState.history.searchQuery, searchFocused: $searchFocused) {
      VStack(spacing: 0) {
        SlideoutView(controller: appState.preview) {
          HeaderView(
            controller: appState.preview,
            searchFocused: $searchFocused
          )

          CategoryTabsView(selectedCategory: $appState.history.selectedCategory)

          VStack(alignment: .leading, spacing: 0) {
            HistoryListView(
              searchQuery: $appState.history.searchQuery,
              searchFocused: $searchFocused
            )

            FooterView(footer: appState.footer)
          }
          .animation(.default.speed(3), value: appState.history.items)
          .animation(
            .default.speed(3),
            value: appState.history.pasteStack?.id
          )
          .onAppear {
            searchFocused = true
          }
          .onMouseMove {
            appState.navigator.isKeyboardNavigating = false
          }
        } slideout: {
          SlideoutContentView()
        }
        .frame(minHeight: 0)
        .layoutPriority(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .animation(.easeInOut(duration: 0.2), value: appState.searchVisible)
    .environment(appState)
    .environment(modifierFlags)
    .environment(\.scenePhase, appState.popup.isPresented ? .active : .background)
    .onChange(of: appState.isEditingItem) { _, isEditingItem in
      // A sheet's text controls otherwise remain the logical focus target after
      // dismissal, preventing the popup's key handler from receiving shortcuts.
      searchFocused = !isEditingItem
    }
  }
}

#Preview {
  ContentView()
    .environment(\.locale, .init(identifier: "en"))
    .modelContainer(Storage.shared.container)
}
