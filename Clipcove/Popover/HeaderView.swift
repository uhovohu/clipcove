import AppKit
import Defaults
import SwiftUI

private struct FilterAnchorRepresentable: NSViewRepresentable {
  let onResolve: (NSView) -> Void

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    onResolve(view)
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) {
    onResolve(nsView)
  }
}

struct HeaderView: View {
  @State private var appState = AppState.shared

  let controller: PreviewController

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .center, spacing: Popup.headerIconSpacing) {
        ListHeaderView(
          searchQuery: $appState.history.searchQuery
        )

        HStack(alignment: .center, spacing: Popup.headerActionButtonSpacing) {
          ToolbarButton {
            if appState.isMultiSelecting {
              appState.commitMultiSelect()
            } else {
              appState.enterMultiSelect()
            }
          } label: {
            // Off: outline. On with nothing checked: grey filled. Something checked: blue with a white tick.
            Group {
              if appState.isMultiSelecting && !appState.checkedIDs.isEmpty {
                HeaderIcon(name: "checkmark.square.fill", color: .white, secondaryColor: .accentColor)
              } else {
                HeaderIcon(name: appState.isMultiSelecting ? "checkmark.square.fill" : "checkmark.square")
              }
            }
            .contentShape(RoundedRectangle(cornerRadius: Popup.headerButtonCornerRadius))
          }
          .help(Text(appState.isMultiSelecting ? "multi_select_copy_tooltip" : "multi_select_tooltip"))
          .accessibilityLabel(Text(appState.isMultiSelecting ? "multi_select_copy_tooltip" : "multi_select_tooltip"))

          ToolbarButton {
            controller.togglePreview()
          } label: {
            HeaderIcon(name: "rectangle.leadinghalf.inset.filled")
              .background(
                RoundedRectangle(cornerRadius: Popup.headerButtonCornerRadius)
                  .fill(controller.isOpen ? Popup.selectionColor : Color.clear)
              )
              .contentShape(RoundedRectangle(cornerRadius: Popup.headerButtonCornerRadius))
          }
          .shortcutKeyHelp(
            name: .togglePreview,
            key: controller.isOpen ? "ClosePreview" : "OpenPreview",
            tableName: "PreviewItemView",
            replacementKey: "previewKey"
          )

          ToolbarButton {
            appState.popup.toggleFilterPopover()
          } label: {
            HeaderIcon(
              name: "line.3.horizontal.decrease",
              color: appState.history.hasActiveFilters ? Color.accentColor : Popup.headerIconColor
            )
            .background(
              RoundedRectangle(cornerRadius: Popup.headerButtonCornerRadius)
                .fill(appState.isFilterPopoverOpen ? Popup.selectionColor : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: Popup.headerButtonCornerRadius))
          }
          .background(
            FilterAnchorRepresentable { view in
              appState.popup.filterPopover.anchorView = view
            }
          )
          .help(Text("filter_tooltip"))
          .accessibilityLabel(Text("filter_tooltip"))
        }
      }
      .padding(.leading, Popup.headerHorizontalPadding)
      .padding(.trailing, Popup.headerTrailingPadding)
      .frame(height: Popup.headerHeight)

      Divider()
    }
    .animation(.default.speed(3), value: appState.navigator.leadSelection)
    .background(.clear)
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
      appState.popup.updateHeaderHeight(newHeight)
    }
  }
}
