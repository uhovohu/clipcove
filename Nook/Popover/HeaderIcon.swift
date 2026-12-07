import SwiftUI

// A header/toolbar symbol sized and nudged by `Popup.iconOptics`.
struct HeaderIcon: View {
  let name: String
  var color: Color = Popup.headerIconColor
  // Second palette layer, e.g. the square of "checkmark.square.fill".
  var secondaryColor: Color?

  var body: some View {
    let optics = Popup.iconOptics[name] ?? (size: 14, dy: 0)
    Image(systemName: name)
      .font(.system(size: optics.size, weight: .regular))
      .symbolRenderingMode(secondaryColor == nil ? .monochrome : .palette)
      .foregroundStyle(color, secondaryColor ?? color)
      .offset(y: optics.dy)
      .frame(width: Popup.headerButtonWidth, height: Popup.headerButtonHeight)
      .contentShape(Rectangle())
  }
}
