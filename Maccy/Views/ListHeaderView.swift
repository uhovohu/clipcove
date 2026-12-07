import SwiftUI

struct ListHeaderView: View {
  @Binding var searchQuery: String

  @Environment(AppState.self) private var appState
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    SearchFieldView(placeholderKey: "search_placeholder", query: $searchQuery)
      .frame(maxWidth: .infinity)
      .onChange(of: scenePhase) {
        if scenePhase == .background && !searchQuery.isEmpty {
          searchQuery = ""
        }
      }
      // Only reliable way to disable the cursor. allowsHitTesting() does not work
      .offset(y: appState.searchVisible ? 0 : -Popup.headerHeight)
  }
}
