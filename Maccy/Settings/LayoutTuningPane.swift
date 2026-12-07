import AppKit
import Defaults
import Observation
import SwiftUI

enum TunableIcon: String, CaseIterable, Identifiable {
  case textViewfinder = "text.viewfinder"
  case squareAndPencil = "square.and.pencil"
  case pin = "pin"
  case trash = "trash"
  case previewToggle = "rectangle.leadinghalf.inset.filled"
  case filter = "line.3.horizontal.decrease"
  case magnifyingglass = "magnifyingglass"

  var id: String { rawValue }
  var symbolName: String { rawValue }

  var title: String {
    switch self {
    case .textViewfinder: return "预览·识别文字"
    case .squareAndPencil: return "预览·编辑"
    case .pin: return "预览·置顶"
    case .trash: return "预览·删除"
    case .previewToggle: return "顶部·预览开关"
    case .filter: return "顶部·筛选"
    case .magnifyingglass: return "搜索·放大镜"
    }
  }

  var exportName: String {
    switch self {
    case .pin: return "\(title) (pin / pin.slash)"
    case .previewToggle: return "\(title) (leadinghalf / trailinghalf)"
    default: return "\(title) (\(symbolName))"
    }
  }

  var defaultSize: Double {
    switch self {
    case .magnifyingglass:
      return Double(Popup.searchIconSize)
    default:
      return Double(Popup.iconOptics[symbolName]?.size ?? 14)
    }
  }

  var defaultDy: Double {
    switch self {
    case .magnifyingglass:
      return 0
    default:
      return Double(Popup.iconOptics[symbolName]?.dy ?? 0)
    }
  }

  var sizeKey: String { "icon.\(rawValue).size" }
  var dyKey: String { "icon.\(rawValue).dy" }

  static func canonical(for symbolName: String) -> TunableIcon? {
    switch symbolName {
    case "pin.slash":
      return .pin
    case "rectangle.trailinghalf.inset.filled":
      return .previewToggle
    default:
      return TunableIcon(rawValue: symbolName)
    }
  }
}

enum TunableDivider: String, CaseIterable, Identifiable {
  case searchRowBottom
  case categoryBarBottom
  case previewToolbarBottom
  case slideoutVertical
  case previewMetadataTop
  case pinnedBottom

  var id: String { rawValue }

  var title: String {
    switch self {
    case .searchRowBottom: return "搜索行下方"
    case .categoryBarBottom: return "分类行下方"
    case .previewToolbarBottom: return "预览工具行下方"
    case .slideoutVertical: return "预览与列表竖线"
    case .previewMetadataTop: return "预览内容与信息"
    case .pinnedBottom: return "置顶区与普通区"
    }
  }

  var isVertical: Bool {
    self == .slideoutVertical
  }

  var insetLabel: String {
    isVertical ? "顶起点" : "缩进"
  }

  var insetTooltip: String {
    if isVertical {
      return "竖线上端起点（pt）：0=气泡顶部，5=默认，36=搜索行下方"
    }
    return "左右缩进（pt）"
  }

  var maxInset: Double {
    isVertical ? 80 : 40
  }

  var defaultVisible: Bool {
    self != .previewToolbarBottom
  }

  var defaultThickness: Double { 1.0 }
  var defaultOpacity: Double { 1.0 }

  var defaultInset: Double {
    switch self {
    case .slideoutVertical:
      return Double(Popup.verticalPadding)
    case .pinnedBottom:
      return Double(Popup.horizontalSeparatorPadding)
    default:
      return 0
    }
  }

  var visibleKey: String { "divider.\(rawValue).visible" }
  var thicknessKey: String { "divider.\(rawValue).thickness" }
  var opacityKey: String { "divider.\(rawValue).opacity" }
  var insetKey: String { "divider.\(rawValue).inset" }
}

struct TunedDividerSpec {
  let isVisible: Bool
  let thickness: CGFloat
  let opacity: Double
  let inset: CGFloat
}

@Observable
final class LayoutTuning {
  static let shared = LayoutTuning()
  static let dividerColor = Color(nsColor: .separatorColor)

  var overrides: [String: Double]

  @ObservationIgnored
  private var observer: Defaults.Observation?

  private init() {
    overrides = Defaults[.layoutTuning]
    observer = Defaults.observe(.layoutTuning) { [weak self] change in
      guard let self else { return }
      if self.overrides != change.newValue {
        self.overrides = change.newValue
      }
    }
  }

  isolated deinit {
    observer?.invalidate()
  }

  var hasAnyOverrides: Bool {
    !overrides.isEmpty
  }

  func iconOptics(for symbolName: String) -> (size: CGFloat, dy: CGFloat) {
    guard let icon = TunableIcon.canonical(for: symbolName) else {
      return Popup.iconOptics[symbolName] ?? (size: 14, dy: 0)
    }
    let size = overrides[icon.sizeKey] ?? icon.defaultSize
    let dy = overrides[icon.dyKey] ?? icon.defaultDy
    return (size: CGFloat(size), dy: CGFloat(dy))
  }

  func iconValues(for icon: TunableIcon) -> (size: Double, dy: Double) {
    (
      size: overrides[icon.sizeKey] ?? icon.defaultSize,
      dy: overrides[icon.dyKey] ?? icon.defaultDy
    )
  }

  func setIconDy(_ value: Double, for icon: TunableIcon) {
    let clamped = Self.round2(min(max(value, -10), 10))
    setValue(clamped, key: icon.dyKey, defaultValue: icon.defaultDy)
  }

  func setIconSize(_ value: Double, for icon: TunableIcon) {
    let clamped = Self.round2(min(max(value, 6), 28))
    setValue(clamped, key: icon.sizeKey, defaultValue: icon.defaultSize)
  }

  func isModified(_ icon: TunableIcon) -> Bool {
    overrides[icon.dyKey] != nil || overrides[icon.sizeKey] != nil
  }

  func reset(_ icon: TunableIcon) {
    updateOverrides { dict in
      dict.removeValue(forKey: icon.dyKey)
      dict.removeValue(forKey: icon.sizeKey)
    }
  }

  func dividerSpec(for divider: TunableDivider) -> TunedDividerSpec {
    let visibleValue = overrides[divider.visibleKey] ?? (divider.defaultVisible ? 1 : 0)
    let thickness = overrides[divider.thicknessKey] ?? divider.defaultThickness
    let opacity = overrides[divider.opacityKey] ?? divider.defaultOpacity
    let inset = overrides[divider.insetKey] ?? divider.defaultInset
    return TunedDividerSpec(
      isVisible: visibleValue >= 0.5,
      thickness: CGFloat(thickness),
      opacity: opacity,
      inset: CGFloat(inset)
    )
  }

  func setDividerVisible(_ visible: Bool, for divider: TunableDivider) {
    setValue(visible ? 1 : 0, key: divider.visibleKey, defaultValue: divider.defaultVisible ? 1 : 0)
  }

  func setDividerThickness(_ thickness: Double, for divider: TunableDivider) {
    let snapped = thickness < 0.75 ? 0.5 : 1.0
    setValue(snapped, key: divider.thicknessKey, defaultValue: divider.defaultThickness)
  }

  func setDividerOpacity(_ opacity: Double, for divider: TunableDivider) {
    let clamped = Self.round2(min(max(opacity, 0), 1))
    setValue(clamped, key: divider.opacityKey, defaultValue: divider.defaultOpacity)
  }

  func setDividerInset(_ inset: Double, for divider: TunableDivider) {
    let clamped = min(max(inset.rounded(), 0), divider.maxInset)
    setValue(clamped, key: divider.insetKey, defaultValue: divider.defaultInset)
  }

  func isModified(_ divider: TunableDivider) -> Bool {
    overrides[divider.visibleKey] != nil
      || overrides[divider.thicknessKey] != nil
      || overrides[divider.opacityKey] != nil
      || overrides[divider.insetKey] != nil
  }

  func reset(_ divider: TunableDivider) {
    updateOverrides { dict in
      dict.removeValue(forKey: divider.visibleKey)
      dict.removeValue(forKey: divider.thicknessKey)
      dict.removeValue(forKey: divider.opacityKey)
      dict.removeValue(forKey: divider.insetKey)
    }
  }

  func resetAll() {
    updateOverrides { dict in
      dict.removeAll()
    }
  }

  func exportPlainText() -> String {
    var lines: [String] = []
    for icon in TunableIcon.allCases {
      let values = iconValues(for: icon)
      let dyText = Self.formatNumber(values.dy)
      let sizeText = Self.formatNumber(values.size)
      lines.append("\(icon.exportName): dy=\(dyText)pt, size=\(sizeText)pt")
    }
    for divider in TunableDivider.allCases {
      let spec = dividerSpec(for: divider)
      let stateText = spec.isVisible ? "显示" : "隐藏"
      let thicknessText = Self.formatNumber(Double(spec.thickness))
      let opacityText = String(format: "%.2f", spec.opacity)
      let insetText = Self.formatNumber(Double(spec.inset))
      lines.append(
        "\(divider.title) (\(divider.rawValue)): \(stateText), 粗细=\(thicknessText)pt, "
          + "不透明度=\(opacityText), \(divider.insetLabel)=\(insetText)pt"
      )
    }
    return lines.joined(separator: "\n")
  }

  private func setValue(_ value: Double, key: String, defaultValue: Double) {
    updateOverrides { dict in
      if abs(value - defaultValue) < 0.0001 {
        dict.removeValue(forKey: key)
      } else {
        dict[key] = value
      }
    }
  }

  private func updateOverrides(_ mutate: (inout [String: Double]) -> Void) {
    var next = overrides
    mutate(&next)
    guard next != overrides else { return }
    overrides = next
    Defaults.withoutPropagation {
      Defaults[.layoutTuning] = next
    }
  }

  private static func round2(_ value: Double) -> Double {
    let rounded = (value * 100).rounded() / 100
    return abs(rounded) < 0.0001 ? 0 : rounded
  }

  static func formatNumber(_ value: Double, showPlus: Bool = false) -> String {
    let normalized = abs(value) < 0.0001 ? 0 : value
    let prefix = (showPlus && normalized > 0) ? "+" : ""
    let formatted = String(format: "%.2f", normalized)
    var trimmed = formatted
    while trimmed.contains(".") && (trimmed.hasSuffix("0") || trimmed.hasSuffix(".")) {
      trimmed.removeLast()
    }
    return prefix + trimmed
  }
}

struct TunedDivider: View {
  let id: TunableDivider

  init(_ id: TunableDivider) {
    self.id = id
  }

  var body: some View {
    let spec = LayoutTuning.shared.dividerSpec(for: id)
    if spec.isVisible {
      if id.isVertical {
        Rectangle()
          .fill(LayoutTuning.dividerColor.opacity(spec.opacity))
          .frame(width: spec.thickness)
          .frame(maxHeight: .infinity)
          .padding(.top, spec.inset)
          .padding(.bottom, Popup.verticalPadding)
      } else {
        Rectangle()
          .fill(LayoutTuning.dividerColor.opacity(spec.opacity))
          .frame(height: spec.thickness)
          .padding(.horizontal, spec.inset)
      }
    }
  }
}

struct LayoutTuningPane: View {
  @State private var tuning = LayoutTuning.shared
  @State private var showCopiedNotice = false
  @State private var copiedResetTask: Task<Void, Never>?

  private let iconStep: Double = 0.25

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      sectionHeader("图标位置与字号（步进 0.25pt，↑ 向上 / ↓ 向下）")

      VStack(spacing: 6) {
        ForEach(TunableIcon.allCases) { icon in
          iconRow(icon)
        }
      }

      Divider()

      sectionHeader("分割线")

      VStack(spacing: 7) {
        ForEach(TunableDivider.allCases) { divider in
          dividerRow(divider)
        }
      }

      Divider()

      HStack(spacing: 10) {
        Button("全部恢复默认") {
          tuning.resetAll()
        }
        .disabled(!tuning.hasAnyOverrides)

        Spacer()

        if showCopiedNotice {
          Text("已拷贝到剪贴板")
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        Button("拷贝数值") {
          copyValues()
        }
        .buttonStyle(.borderedProminent)
      }
    }
    .padding(18)
    .frame(width: 680, alignment: .leading)
  }

  private func sectionHeader(_ text: String) -> some View {
    Text(text)
      .font(.headline)
  }

  private func iconRow(_ icon: TunableIcon) -> some View {
    let values = tuning.iconValues(for: icon)
    let modified = tuning.isModified(icon)

    return HStack(spacing: 8) {
      ZStack {
        RoundedRectangle(cornerRadius: Popup.headerButtonCornerRadius)
          .fill(Color.primary.opacity(0.06))
        Rectangle()
          .fill(Color.accentColor.opacity(0.18))
          .frame(height: 0.5)
        Image(systemName: icon.symbolName)
          .font(.system(size: values.size, weight: .regular))
          .foregroundStyle(Popup.headerIconColor)
          .offset(y: values.dy)
      }
      .frame(width: 28, height: Popup.headerButtonHeight)

      Text(icon.title)
        .frame(width: 112, alignment: .leading)
        .help(icon.exportName)

      Text("偏移")
        .font(.caption)
        .foregroundStyle(.secondary)

      stepButton("↑") {
        tuning.setIconDy(values.dy - iconStep, for: icon)
      }
      .help("向上移动 0.25pt（dy 减小）")

      stepButton("↓") {
        tuning.setIconDy(values.dy + iconStep, for: icon)
      }
      .help("向下移动 0.25pt（dy 增大）")

      Text("\(LayoutTuning.formatNumber(values.dy, showPlus: true))pt")
        .font(.system(size: 12, design: .monospaced))
        .frame(width: 56, alignment: .trailing)

      Text("字号")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.leading, 8)

      stepButton("−") {
        tuning.setIconSize(values.size - iconStep, for: icon)
      }
      .help("字号减小 0.25pt")

      stepButton("+") {
        tuning.setIconSize(values.size + iconStep, for: icon)
      }
      .help("字号增大 0.25pt")

      Text("\(LayoutTuning.formatNumber(values.size))pt")
        .font(.system(size: 12, design: .monospaced))
        .frame(width: 52, alignment: .trailing)

      Spacer(minLength: 8)

      Button("默认") {
        tuning.reset(icon)
      }
      .controlSize(.small)
      .disabled(!modified)
    }
  }

  private func dividerRow(_ divider: TunableDivider) -> some View {
    let spec = tuning.dividerSpec(for: divider)
    let modified = tuning.isModified(divider)

    let visibleBinding = Binding<Bool>(
      get: { spec.isVisible },
      set: { tuning.setDividerVisible($0, for: divider) }
    )
    let thicknessBinding = Binding<Double>(
      get: { Double(spec.thickness) < 0.75 ? 0.5 : 1.0 },
      set: { tuning.setDividerThickness($0, for: divider) }
    )
    let opacityBinding = Binding<Double>(
      get: { spec.opacity },
      set: { tuning.setDividerOpacity($0, for: divider) }
    )

    return HStack(spacing: 8) {
      Text(divider.title)
        .frame(width: 108, alignment: .leading)
        .help(divider.insetTooltip)

      Toggle("", isOn: visibleBinding)
        .toggleStyle(.switch)
        .controlSize(.mini)
        .labelsHidden()
        .help(spec.isVisible ? "显示" : "隐藏")

      Group {
        Picker("", selection: thicknessBinding) {
          Text("0.5pt").tag(0.5)
          Text("1pt").tag(1.0)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .frame(width: 90)

        Slider(value: opacityBinding, in: 0...1, step: 0.05)
          .controlSize(.small)
          .frame(width: 88)

        Text(String(format: "%.2f", spec.opacity))
          .font(.system(size: 12, design: .monospaced))
          .frame(width: 34, alignment: .trailing)

        Text(divider.insetLabel)
          .font(.caption)
          .foregroundStyle(.secondary)
          .frame(width: 38, alignment: .trailing)
          .help(divider.insetTooltip)

        stepButton("−") {
          tuning.setDividerInset(Double(spec.inset) - 1, for: divider)
        }
        .help("\(divider.insetLabel)减 1pt")

        Text("\(LayoutTuning.formatNumber(Double(spec.inset)))pt")
          .font(.system(size: 12, design: .monospaced))
          .frame(width: 34, alignment: .trailing)

        stepButton("+") {
          tuning.setDividerInset(Double(spec.inset) + 1, for: divider)
        }
        .help("\(divider.insetLabel)加 1pt")
      }
      .disabled(!spec.isVisible)
      .opacity(spec.isVisible ? 1 : 0.45)

      Spacer(minLength: 4)

      Button("默认") {
        tuning.reset(divider)
      }
      .controlSize(.small)
      .disabled(!modified)
    }
  }

  private func stepButton(_ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(label)
        .frame(width: 18)
    }
    .controlSize(.small)
  }

  private func copyValues() {
    let text = tuning.exportPlainText()
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)

    showCopiedNotice = true
    copiedResetTask?.cancel()
    copiedResetTask = Task {
      try? await Task.sleep(for: .seconds(1.8))
      guard !Task.isCancelled else { return }
      showCopiedNotice = false
    }
  }
}
