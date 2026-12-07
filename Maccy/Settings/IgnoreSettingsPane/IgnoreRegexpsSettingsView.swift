import SwiftUI
import Defaults

private struct IgnoreRegexpRow: View {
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

  private var validationError: String? {
    guard !draft.isEmpty else { return nil }
    do {
      _ = try NSRegularExpression(pattern: draft)
      return nil
    } catch {
      return error.localizedDescription
    }
  }

  var body: some View {
    HStack(spacing: 6) {
      TextField("", text: $draft)
        .onSubmit {
          commit()
        }
        .focused(focus, equals: value)

      if let validationError {
        Image(systemName: "exclamationmark.triangle.fill")
          .foregroundStyle(.red)
          .help(validationError)
      }
    }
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
    guard validationError == nil else { return }
    onCommit(value, draft)
  }
}

struct IgnoreRegexpsSettingsView: View {
  @Default(.ignoreRegexp) private var ignoredRegexps

  @FocusState private var focus: String.ID?
  @State private var selection: String?

  var body: some View {
    VStack(alignment: .leading) {
      List(selection: $selection) {
        ForEach(ignoredRegexps) { regexp in
          IgnoreRegexpRow(value: regexp, focus: $focus) { oldValue, newValue in
            replace(oldValue, with: newValue)
          }
          .tag(regexp)
        }
      }.onDeleteCommand {
        remove(selection)
      }

      ControlGroup {
        Button("", systemImage: "plus") {
          let defaultPattern = "^[a-zA-Z0-9]{50}$"
          if !ignoredRegexps.contains(defaultPattern) {
            ignoredRegexps.append(defaultPattern)
          }
          selection = defaultPattern
          focus = defaultPattern
        }
        Button("", systemImage: "minus") {
          remove(selection)
        }
      }.frame(width: 50)

      Text("IgnoredRegexpsDescription", tableName: "IgnoreSettings")
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.gray)
        .controlSize(.small)
    }.padding()
  }

  private func replace(_ oldValue: String, with newValue: String) {
    var updated = ignoredRegexps
    guard let index = updated.firstIndex(of: oldValue) else { return }

    if updated.contains(newValue) {
      updated.remove(at: index)
    } else {
      updated[index] = newValue
    }

    ignoredRegexps = updated
    if selection == oldValue {
      selection = newValue
    }
    if focus == oldValue {
      focus = newValue
    }
  }

  private func remove(_ regexp: String?) {
    guard let regexp else { return }

    ignoredRegexps.removeAll(where: { $0 == regexp })
    if selection == regexp {
      selection = nil
    }
  }
}

#Preview {
  IgnoreRegexpsSettingsView()
    .environment(\.locale, .init(identifier: "en"))
}
