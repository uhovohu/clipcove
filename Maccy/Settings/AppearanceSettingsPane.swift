import AppKit
import SwiftUI
import Defaults
import Settings

struct AppearanceSettingsPane: View {
  @Default(.openPreviewAutomatically) private var openPreviewAutomatically
  @Default(.previewDelay) private var previewDelay
  @Default(.highlightMatch) private var highlightMatch
  @Default(.menuIcon) private var menuIcon
  @Default(.visibleCategories) private var visibleCategories

  private var visibleCategoriesSummary: String {
    let titles = HistoryCategory.allCases
      .filter { visibleCategories.contains($0) }
      .map { NSLocalizedString($0.titleLocalizationKey, comment: "") }
    return titles.isEmpty
      ? NSLocalizedString("VisibleCategoriesNone", tableName: "AppearanceSettings", comment: "")
      : ListFormatter.localizedString(byJoining: titles)
  }

  private let previewDelayFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.minimum = 200
    formatter.maximum = 100_000
    return formatter
  }()

  private func categoryBinding(for category: HistoryCategory) -> Binding<Bool> {
    Binding(
      get: { visibleCategories.contains(category) },
      set: { isVisible in
        if isVisible {
          visibleCategories.insert(category)
        } else {
          visibleCategories.remove(category)
        }
      }
    )
  }

  var body: some View {
    Settings.Container(contentWidth: 650) {
      Settings.Section(title: "") {
        Defaults.Toggle(key: .openPreviewAutomatically) {
          Text("OpenPreviewAutomatically", tableName: "AppearanceSettings")
        }
      }

      Settings.Section(label: { Text("PreviewDelay", tableName: "AppearanceSettings") }) {
        HStack {
          TextField("", value: $previewDelay, formatter: previewDelayFormatter)
            .frame(width: 120)
            .help(Text("PreviewDelayTooltip", tableName: "AppearanceSettings"))
            .accessibilityLabel(Text("PreviewDelay", tableName: "AppearanceSettings"))
          Stepper("", value: $previewDelay, in: 200...100_000)
            .labelsHidden()
            .accessibilityLabel(Text("PreviewDelay", tableName: "AppearanceSettings"))
        }
        .disabled(!openPreviewAutomatically)
      }

      Settings.Section(
        bottomDivider: true,
        label: { Text("HighlightMatches", tableName: "AppearanceSettings") }
      ) {
        Picker("", selection: $highlightMatch) {
          ForEach(HighlightMatch.allCases) { match in
            Text(match.description)
          }
        }
        .labelsHidden()
        .frame(width: 141, alignment: .leading)
        .help(Text("HighlightMatchesTooltip", tableName: "AppearanceSettings"))
        .accessibilityLabel(Text("HighlightMatches", tableName: "AppearanceSettings"))
      }

      Settings.Section(title: "", bottomDivider: true) {
        Defaults.Toggle(key: .showSpecialSymbols) {
          Text("ShowSpecialSymbols", tableName: "AppearanceSettings")
        }
        .help(Text("ShowSpecialSymbolsTooltip", tableName: "AppearanceSettings"))

        HStack {
          Text("PopupAtMenuBarIcon", tableName: "AppearanceSettings")

          Picker("", selection: $menuIcon) {
            ForEach(MenuIcon.allCases) { icon in
              Image(nsImage: icon.image)
            }
          }
          .labelsHidden()
          .scaledToFit()
          .controlSize(.small)
          .accessibilityLabel(Text("PopupAtMenuBarIcon", tableName: "AppearanceSettings"))
        }

        Defaults.Toggle(key: .menuIconAnimation) {
          Text("MenuIconAnimation", tableName: "AppearanceSettings")
        }

        Defaults.Toggle(key: .showApplicationIcons) {
          Text("ShowApplicationIcons", tableName: "AppearanceSettings")
        }
        Defaults.Toggle(key: .showHexColorSwatch) {
          Text("ShowHexColorSwatch", tableName: "AppearanceSettings")
        }
        .help(Text("ShowHexColorSwatchTooltip", tableName: "AppearanceSettings"))
      }

      Settings.Section(label: { Text("VisibleCategories", tableName: "AppearanceSettings") }) {
        Menu {
          ForEach(HistoryCategory.allCases) { category in
            Toggle(isOn: categoryBinding(for: category)) {
              Text(category.titleKey)
            }
          }
        } label: {
          Text(visibleCategoriesSummary)
        }
        .fixedSize()
      }
    }
  }
}

#Preview {
  AppearanceSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
