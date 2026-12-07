import SwiftUI
import Defaults
import Settings

struct StorageSettingsPane: View {
  @Default(.enabledPasteboardTypes) private var enabledPasteboardTypes
  @Default(.sortBy) private var sortBy

  @State private var storageSize = Storage.shared.size

  private func binding(for storageType: StorageType) -> Binding<Bool> {
    Binding(
      get: { enabledPasteboardTypes.isSuperset(of: storageType.types) },
      set: { isEnabled in
        if isEnabled {
          enabledPasteboardTypes.formUnion(storageType.types)
        } else {
          enabledPasteboardTypes.subtract(storageType.types)
        }
      }
    )
  }

  var body: some View {
    Settings.Container(contentWidth: SettingsLayout.containerContentWidth) {
      Settings.Section(
        bottomDivider: true,
        label: { Text("Save", tableName: "StorageSettings") }
      ) {
        Toggle(
          isOn: binding(for: .files),
          label: { Text("Files", tableName: "StorageSettings") }
        )
        Toggle(
          isOn: binding(for: .images),
          label: { Text("Images", tableName: "StorageSettings") }
        )
        Toggle(
          isOn: binding(for: .text),
          label: { Text("Text", tableName: "StorageSettings") }
        )
        Text("SaveDescription", tableName: "StorageSettings")
          .controlSize(.small)
          .foregroundStyle(.gray)
      }

      Settings.Section(label: { Text("Used", tableName: "StorageSettings") }) {
        Text(storageSize)
          .foregroundStyle(.secondary)
          .help(Text("CurrentSizeTooltip", tableName: "StorageSettings"))
          .onAppear {
            storageSize = Storage.shared.size
          }
      }

      Settings.Section(label: { Text("SortBy", tableName: "StorageSettings") }) {
        Picker("", selection: $sortBy) {
          ForEach(Sorter.By.allCases) { mode in
            Text(mode.description)
          }
        }
        .labelsHidden()
        .fixedSize()
        .help(Text("SortByTooltip", tableName: "StorageSettings"))
        .accessibilityLabel(Text("SortBy", tableName: "StorageSettings"))
      }
    }
  }
}

#Preview {
  StorageSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
