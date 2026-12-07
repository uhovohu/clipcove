import SwiftUI

struct ListHeaderView: View {
  @Binding var searchQuery: String

  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    SearchFieldView(placeholderKey: "search_placeholder", query: $searchQuery)
      .frame(maxWidth: .infinity)
      .onChange(of: scenePhase) {
        if scenePhase == .background && !searchQuery.isEmpty {
          searchQuery = ""
        }
      }
  }
}
