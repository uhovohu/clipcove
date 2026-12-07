import Defaults
import SwiftUI

struct HeaderView: View {
  @State private var appState = AppState.shared

  let controller: SlideoutController
  @FocusState.Binding var searchFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .center, spacing: Popup.headerIconSpacing) {
        ListHeaderView(
          searchFocused: $searchFocused,
          searchQuery: $appState.history.searchQuery
        )

        ToolbarButton {
          appState.footer.triggerClear()
        } label: {
          Image(systemName: "trash")
            .font(.system(size: Popup.clearButtonIconSize, weight: .regular))
            .foregroundStyle(Color.red.opacity(0.85))
        }
        .help(Text("clear_tooltip"))
        .accessibilityLabel(Text("clear"))

        ToolbarButton {
          controller.togglePreview()
        } label: {
          Image(systemName: controller.isOpen ? "eye.circle.fill" : "eye.circle")
            .font(.system(size: Popup.previewButtonIconSize, weight: .regular))
            .foregroundStyle(controller.isOpen ? Color.primary : Color.primary.opacity(0.65))
        }
        .shortcutKeyHelp(
          name: .togglePreview,
          key: controller.isOpen ? "ClosePreview" : "OpenPreview",
          tableName: "PreviewItemView",
          replacementKey: "previewKey"
        )
      }
      .padding(.horizontal, Popup.headerHorizontalPadding)
      .frame(height: Popup.headerHeight)

      Divider()
    }
    .opacity(appState.searchVisible ? 1 : 0)
    .accessibilityHidden(!appState.searchVisible)
    .frame(maxHeight: appState.searchVisible ? nil : 0, alignment: .top)
    .clipped()
    .animation(.default.speed(3), value: appState.navigator.leadSelection)
    .background(.clear)
    .readHeight(appState, into: \.popup.headerHeight)
  }
}

struct CategoryTabsView: View {
  @Binding var selectedCategory: HistoryCategory
  @Environment(AppState.self) private var appState

  var body: some View {
    VStack(spacing: 0) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: Popup.categoryPillSpacing) {
          ForEach(HistoryCategory.allCases) { category in
            let isSelected = selectedCategory == category
            Button {
              selectedCategory = category
            } label: {
              Text(category.titleKey)
                .font(.system(size: Popup.categoryFontSize, weight: .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                .fixedSize()
                .padding(.horizontal, Popup.categoryPillHorizontalPadding)
                .frame(height: Popup.categoryPillHeight)
                .background(
                  Capsule()
                    .fill(isSelected ? Color.primary.opacity(0.09) : Color.clear)
                )
                .overlay(
                  Capsule()
                    .strokeBorder(
                      Color.primary.opacity(isSelected ? 0.22 : 0.14),
                      lineWidth: 1
                    )
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, Popup.categoryHorizontalPadding)
      }
      .frame(height: Popup.categoryBarHeight)

      Divider()
    }
    .readHeight(appState, into: \.popup.categoryHeight)
  }
}
