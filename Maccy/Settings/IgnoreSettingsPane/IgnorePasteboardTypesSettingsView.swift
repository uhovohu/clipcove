import Defaults
import SwiftUI

private struct IgnorePasteboardTypeRow: View {
  let value: String
  let focus: FocusState<String.ID?>.Binding
  let onCommit: (String, String) -> Void

  @State private var draft: String

  init(
    value: String,
    focus: FocusState<String.ID?>.Binding,
    onCommit: @escaping (String, String) -> Void
  ) {
    self.value = value
    self.focus = focus
    self.onCommit = onCommit
    self._draft = State(initialValue: value)
  }

  var body: some View {
    TextField("", text: $draft)
      .onSubmit {
        commit()
      }
      .focused(focus, equals: value)
      .onChange(of: value) { _, newValue in
        draft = newValue
      }
  }

  private func commit() {
    guard draft != value else { return }
    guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      draft = value
      return
    }
    onCommit(value, draft)
  }
}

struct IgnorePasteboardTypesSettingsView: View {
  @Default(.ignoredPasteboardTypes) private var ignoredPasteboardTypes

  @FocusState private var focus: String.ID?
  @State private var selection: String?

  var body: some View {
    VStack(alignment: .leading) {
      List(selection: $selection) {
        ForEach(ignoredPasteboardTypes.sorted()) { type in
          IgnorePasteboardTypeRow(value: type, focus: $focus) { oldValue, newValue in
            replace(oldValue, with: newValue)
          }
          .tag(type)
        }
      }
      .onDeleteCommand {
        remove(selection)
      }

      HStack {
        ControlGroup {
          Button("", systemImage: "plus") {
            let defaultType = "xxx.yyy.zzz"
            ignoredPasteboardTypes.insert(defaultType)
            selection = defaultType
            focus = defaultType
          }
          Button("", systemImage: "minus") {
            remove(selection)
          }
        }
        .frame(width: 50)

        Spacer()

        Button {
          Defaults.reset(.ignoredPasteboardTypes)
        } label: {
          Text("IgnoredPasteboardTypesReset", tableName: "IgnoreSettings")
        }
      }

      Text("IgnoredPasteboardTypesDescription", tableName: "IgnoreSettings")
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.gray)
        .controlSize(.small)
    }
    .padding()
  }

  private func replace(_ oldValue: String, with newValue: String) {
    var updated = ignoredPasteboardTypes
    updated.remove(oldValue)
    updated.insert(newValue)
    ignoredPasteboardTypes = updated
    if selection == oldValue {
      selection = newValue
    }
    if focus == oldValue {
      focus = newValue
    }
  }

  private func remove(_ type: String?) {
    guard let type else { return }

    ignoredPasteboardTypes.remove(type)
    if selection == type {
      selection = nil
    }
  }
}

#Preview {
  IgnorePasteboardTypesSettingsView()
    .environment(\.locale, .init(identifier: "en"))
}
