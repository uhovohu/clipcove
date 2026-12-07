import SwiftData
import SwiftUI

struct ContentView: View {
  @State private var appState = AppState.shared
  @State private var modifierFlags = ModifierFlags()

  var body: some View {
    KeyHandlingView {
      VStack(spacing: 0) {
        SlideoutView(controller: appState.preview) {
          HeaderView(
            controller: appState.preview
          )

          CategoryTabsView(selectedCategory: $appState.history.selectedCategory)

          VStack(alignment: .leading, spacing: 0) {
            HistoryListView(
              searchQuery: $appState.history.searchQuery
            )

            FooterView(footer: appState.footer)
          }
          .animation(.default.speed(3), value: appState.history.items)
          .animation(
            .default.speed(3),
            value: appState.history.pasteStack?.id
          )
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
      if !isEditingItem {
        appState.appDelegate?.popover.window?.makeKey()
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
