import AppKit
import SwiftUI
import Defaults
import Settings

private struct MenuIconPicker: NSViewRepresentable {
  @Binding var selection: MenuIcon
  let accessibilityLabel: String

  private static let menuItemCanvasWidth: CGFloat = 92
  private static let iconHeight: CGFloat = 16

  func makeCoordinator() -> Coordinator {
    Coordinator(selection: $selection)
  }

  func makeNSView(context: Context) -> NSPopUpButton {
    let button = NSPopUpButton(frame: .zero, pullsDown: false)
    button.imagePosition = .imageOnly
    button.target = context.coordinator
    button.action = #selector(Coordinator.selectionChanged(_:))
    button.setAccessibilityLabel(accessibilityLabel)

    for icon in MenuIcon.allCases {
      let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
      item.image = Self.pickerImage(for: icon)
      item.representedObject = icon
      button.menu?.addItem(item)
    }

    selectCurrentIcon(on: button)
    return button
  }

  func updateNSView(_ nsView: NSPopUpButton, context: Context) {
    context.coordinator.selection = $selection
    nsView.setAccessibilityLabel(accessibilityLabel)
    selectCurrentIcon(on: nsView)
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize,
    nsView: NSPopUpButton,
    context: Context
  ) -> CGSize? {
    let intrinsic = nsView.intrinsicContentSize
    return CGSize(
      width: proposal.width ?? intrinsic.width,
      height: intrinsic.height
    )
  }

  private func selectCurrentIcon(on button: NSPopUpButton) {
    guard let index = MenuIcon.allCases.firstIndex(of: selection),
          button.indexOfSelectedItem != index else {
      return
    }
    button.selectItem(at: index)
  }

  private static func pickerImage(for icon: MenuIcon) -> NSImage {
    let canvasSize = NSSize(width: menuItemCanvasWidth, height: iconHeight)
    let base = icon.image
    let baseSize = base.size
    let scale = baseSize.height > iconHeight ? (iconHeight / baseSize.height) : 1
    let drawSize = NSSize(
      width: baseSize.width * scale,
      height: baseSize.height * scale
    )
    let drawRect = NSRect(
      x: (canvasSize.width - drawSize.width) / 2,
      y: (canvasSize.height - drawSize.height) / 2,
      width: drawSize.width,
      height: drawSize.height
    )

    let image = NSImage(size: canvasSize, flipped: false) { _ in
      base.draw(
        in: drawRect,
        from: .zero,
        operation: .sourceOver,
        fraction: 1
      )
      return true
    }
    image.isTemplate = true
    return image
  }

  final class Coordinator: NSObject {
    var selection: Binding<MenuIcon>

    init(selection: Binding<MenuIcon>) {
      self.selection = selection
    }

    @objc func selectionChanged(_ sender: NSPopUpButton) {
      guard let icon = sender.selectedItem?.representedObject as? MenuIcon else { return }
      selection.wrappedValue = icon
    }
  }
}

struct AppearanceSettingsPane: View {
  private static let pickerWidth: CGFloat = 141

  @Default(.openPreviewAutomatically) private var openPreviewAutomatically
  @Default(.previewDelay) private var previewDelay
  @Default(.highlightMatch) private var highlightMatch
  @Default(.menuIcon) private var menuIcon
  @Default(.showCategories) private var showCategories
  @Default(.visibleCategories) private var visibleCategories

  private var selectedCategories: [HistoryCategory] {
    HistoryCategory.configurableCases.filter { visibleCategories.contains($0) }
  }

  private var visibleCategoriesSummary: String {
    let selectedCount = selectedCategories.count
    if selectedCount == 0 {
      return NSLocalizedString("VisibleCategoriesNone", tableName: "AppearanceSettings", comment: "")
    }
    if selectedCount == HistoryCategory.configurableCases.count {
      return NSLocalizedString("category_all", comment: "")
    }
    return String(
      format: NSLocalizedString("VisibleCategoriesSelected", tableName: "AppearanceSettings", comment: ""),
      selectedCount
    )
  }

  private var visibleCategoriesHelp: String {
    let titles = selectedCategories.map { NSLocalizedString($0.titleLocalizationKey, comment: "") }
    return titles.isEmpty ? "" : ListFormatter.localizedString(byJoining: titles)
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
    Settings.Container(contentWidth: SettingsLayout.containerContentWidth) {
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
        .frame(width: Self.pickerWidth, alignment: .leading)
        .help(Text("HighlightMatchesTooltip", tableName: "AppearanceSettings"))
        .accessibilityLabel(Text("HighlightMatches", tableName: "AppearanceSettings"))
      }

      Settings.Section(label: { Text("MenuIcon", tableName: "AppearanceSettings") }) {
        MenuIconPicker(
          selection: $menuIcon,
          accessibilityLabel: NSLocalizedString("MenuIcon", tableName: "AppearanceSettings", comment: "")
        )
        .frame(width: Self.pickerWidth, alignment: .leading)
      }

      Settings.Section(title: "", bottomDivider: true) {
        Defaults.Toggle(key: .menuIconAnimation) {
          Text("MenuIconAnimation", tableName: "AppearanceSettings")
        }

        Defaults.Toggle(key: .showSpecialSymbols) {
          Text("ShowSpecialSymbols", tableName: "AppearanceSettings")
        }
        .help(Text("ShowSpecialSymbolsTooltip", tableName: "AppearanceSettings"))

        Defaults.Toggle(key: .showApplicationIcons) {
          Text("ShowApplicationIcons", tableName: "AppearanceSettings")
        }

        Defaults.Toggle(key: .showHexColorSwatch) {
          Text("ShowHexColorSwatch", tableName: "AppearanceSettings")
        }
        .help(Text("ShowHexColorSwatchTooltip", tableName: "AppearanceSettings"))
      }

      Settings.Section(title: "") {
        Defaults.Toggle(key: .showCategories) {
          Text("ShowCategories", tableName: "AppearanceSettings")
        }

        if showCategories {
          Menu {
            ForEach(HistoryCategory.configurableCases) { category in
              Toggle(isOn: categoryBinding(for: category)) {
                Text(category.titleKey)
              }
            }
          } label: {
            Text(visibleCategoriesSummary)
          }
          .frame(width: Self.pickerWidth, alignment: .leading)
          .help(visibleCategoriesHelp)
        }
      }
    }
  }
}

#Preview {
  AppearanceSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
