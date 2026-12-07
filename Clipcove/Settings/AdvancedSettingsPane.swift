import SwiftUI
import Defaults

struct AdvancedSettingsPane: View {
  @Default(.ignoreEvents) private var ignoreEvents
  @Default(.ignoreOnlyNextEvent) private var ignoreOnlyNextEvent

  private var isPausedBinding: Binding<Bool> {
    Binding(
      get: { ignoreEvents || ignoreOnlyNextEvent },
      set: { isPaused in
        Clipboard.RecordingState.set(isPaused ? .paused : .recording)
      }
    )
  }

  var body: some View {
    VStack(alignment: .leading) {
      Toggle(isOn: isPausedBinding) {
        Text("TurnOff", tableName: "AdvancedSettings")
      }
      Text("TurnOffDescription", tableName: "AdvancedSettings")
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.gray)
        .controlSize(.small)
      Text("TurnOffShellScript", tableName: "AdvancedSettings")
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.gray)
        .font(.system(size: 11, design: .monospaced))
        .controlSize(.small)
        .padding(.vertical, 2)
      Text("TurnOffViaMenuIconDescription", tableName: "AdvancedSettings")
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.gray)
        .controlSize(.small)
      Text("TurnOffNextShellScript", tableName: "AdvancedSettings")
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.gray)
        .font(.system(size: 11, design: .monospaced))
        .controlSize(.small)
        .padding(.vertical, 2)

      Divider()

      Defaults.Toggle(key: .clearOnQuit) {
        Text("ClearHistoryOnQuit", tableName: "AdvancedSettings")
      }.help(Text("ClearHistoryOnQuitTooltip", tableName: "AdvancedSettings"))

      Defaults.Toggle(key: .clearSystemClipboard) {
        Text("ClearSystemClipboard", tableName: "AdvancedSettings")
      }.help(Text("ClearSystemClipboardTooltip", tableName: "AdvancedSettings"))
    }
    .frame(
      minWidth: SettingsLayout.paddedContentWidth,
      maxWidth: SettingsLayout.paddedContentWidth,
      alignment: .leading
    )
    .padding(SettingsLayout.panePadding)
  }
}

#Preview {
  AdvancedSettingsPane()
    .environment(\.locale, .init(identifier: "en"))
}
