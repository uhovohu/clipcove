import AppKit
import SwiftUI

private struct FilterChipButton<LeadingIcon: View>: View {
  let title: Text
  let isSelected: Bool
  var minimumScaleFactor: CGFloat = 0.75
  let action: () -> Void
  @ViewBuilder let leadingIcon: () -> LeadingIcon

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: Popup.FilterPanel.chipIconSpacing) {
        leadingIcon()
        title
          .font(.system(size: Popup.FilterPanel.chipFontSize, weight: .regular))
          .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.9))
          .lineLimit(1)
          .allowsTightening(true)
          .minimumScaleFactor(minimumScaleFactor)
          .truncationMode(.tail)
      }
      .padding(.horizontal, Popup.FilterPanel.chipHorizontalPadding)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: Popup.FilterPanel.chipHeight)
      .background(
        Capsule()
          .fill(backgroundColor)
      )
      .overlay(
        Capsule()
          .strokeBorder(
            isSelected ? Popup.FilterPanel.chipSelectedBorder : Color.clear,
            lineWidth: 1
          )
      )
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovered = hovering
    }
  }

  private var backgroundColor: Color {
    if isSelected {
      return Popup.FilterPanel.chipSelectedBackground
    }
    return isHovered ? Popup.FilterPanel.chipHoverBackground : Popup.FilterPanel.chipBackground
  }
}

struct FilterPanel: View {
  @Environment(AppState.self) private var appState
  @State private var isCustomDateExpanded = false
  @State private var customStartDate: Date
  @State private var customEndDate: Date
  @State private var isCustomRowHovered = false

  init() {
    let today = Calendar.current.startOfDay(for: .now)
    let defaultStart = Calendar.current.date(byAdding: .day, value: -7, to: today) ?? today
    if case let .custom(start, end) = AppState.shared.history.filter.date {
      _isCustomDateExpanded = State(initialValue: true)
      _customStartDate = State(initialValue: start)
      _customEndDate = State(initialValue: end)
    } else {
      _isCustomDateExpanded = State(initialValue: false)
      _customStartDate = State(initialValue: defaultStart)
      _customEndDate = State(initialValue: today)
    }
  }

  private var fourColumns: [GridItem] {
    Array(
      repeating: GridItem(.flexible(), spacing: Popup.FilterPanel.gridSpacing),
      count: 4
    )
  }

  private var isCustomDateSelected: Bool {
    if case .custom = appState.history.filter.date {
      return true
    }
    return false
  }

  var body: some View {
    let sourceApps = appState.history.availableSourceApps

    VStack(alignment: .leading, spacing: Popup.FilterPanel.sectionSpacing) {
      typeSection

      if !sourceApps.isEmpty {
        sourceAppsSection(apps: sourceApps)
      }

      dateSection
    }
    .padding(.horizontal, Popup.FilterPanel.horizontalPadding)
    .padding(.top, Popup.FilterPanel.topPadding)
    .padding(.bottom, Popup.FilterPanel.bottomPadding)
    .frame(width: Popup.FilterPanel.width, alignment: .leading)
  }

  private func sectionTitle(_ key: LocalizedStringKey) -> some View {
    Text(key)
      .font(.system(size: Popup.FilterPanel.sectionTitleFontSize, weight: .medium))
      .foregroundStyle(.secondary)
  }

  private var typeSection: some View {
    VStack(alignment: .leading, spacing: Popup.FilterPanel.sectionTitleSpacing) {
      sectionTitle("filter_section_type")

      LazyVGrid(columns: fourColumns, spacing: Popup.FilterPanel.gridSpacing) {
        ForEach(HistoryFilterType.allCases) { type in
          let isSelected = appState.history.filter.type == type
          FilterChipButton(
            title: Text(type.titleKey),
            isSelected: isSelected,
            minimumScaleFactor: 0.6
          ) {
            appState.history.filter.type = isSelected ? nil : type
          } leadingIcon: {
            Image(systemName: type.symbolName)
              .font(.system(size: Popup.FilterPanel.chipIconSize, weight: .regular))
              .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.8))
              .frame(width: Popup.FilterPanel.chipAppIconSize)
          }
        }
      }
    }
  }

  private var maxSourceAppsGridHeight: CGFloat {
    let screenHeight = appState.coordinator.mainWindow?.screen?.visibleFrame.height
      ?? NSScreen.main?.visibleFrame.height
      ?? 800
    let availableForGrid = screenHeight - 480
    let fiveRowHeight = 5 * Popup.FilterPanel.chipHeight + 4 * Popup.FilterPanel.gridSpacing
    let twoRowHeight = 2 * Popup.FilterPanel.chipHeight + Popup.FilterPanel.gridSpacing
    return max(twoRowHeight, min(fiveRowHeight, floor(availableForGrid)))
  }

  private func sourceAppsGridHeight(count: Int) -> CGFloat {
    let rowCount = (count + 3) / 4
    guard rowCount > 0 else { return 0 }
    return CGFloat(rowCount) * Popup.FilterPanel.chipHeight
      + CGFloat(rowCount - 1) * Popup.FilterPanel.gridSpacing
  }

  private func sourceAppsGrid(apps: [HistorySourceApp]) -> some View {
    LazyVGrid(columns: fourColumns, spacing: Popup.FilterPanel.gridSpacing) {
      ForEach(apps) { app in
        let isSelected = appState.history.filter.sourceAppID == app.id
        FilterChipButton(
          title: Text(app.name),
          isSelected: isSelected
        ) {
          appState.history.filter.sourceAppID = isSelected ? nil : app.id
        } leadingIcon: {
          AppImageView(
            appImage: app.applicationImage,
            size: NSSize(
              width: Popup.FilterPanel.chipAppIconSize,
              height: Popup.FilterPanel.chipAppIconSize
            )
          )
          .clipShape(RoundedRectangle(cornerRadius: Popup.FilterPanel.chipAppIconCornerRadius))
        }
      }
    }
  }

  private func sourceAppsSection(apps: [HistorySourceApp]) -> some View {
    let naturalHeight = sourceAppsGridHeight(count: apps.count)
    let maxHeight = maxSourceAppsGridHeight

    return VStack(alignment: .leading, spacing: Popup.FilterPanel.sectionTitleSpacing) {
      sectionTitle("filter_section_source_app")

      if naturalHeight > maxHeight {
        ScrollView {
          sourceAppsGrid(apps: apps)
        }
        .frame(height: maxHeight)
      } else {
        sourceAppsGrid(apps: apps)
      }
    }
  }

  private var dateSection: some View {
    VStack(alignment: .leading, spacing: Popup.FilterPanel.sectionTitleSpacing) {
      sectionTitle("filter_section_date")

      VStack(alignment: .leading, spacing: Popup.FilterPanel.customDateTopSpacing) {
        LazyVGrid(columns: fourColumns, spacing: Popup.FilterPanel.gridSpacing) {
          ForEach(HistoryDatePreset.allCases) { preset in
            let isSelected = appState.history.filter.date == .preset(preset)
            FilterChipButton(
              title: Text(preset.titleKey),
              isSelected: isSelected,
              minimumScaleFactor: 0.6
            ) {
              if isSelected {
                appState.history.filter.date = nil
              } else {
                isCustomDateExpanded = false
                appState.history.filter.date = .preset(preset)
              }
            } leadingIcon: {
              Image(systemName: preset.symbolName)
                .font(.system(size: Popup.FilterPanel.chipIconSize, weight: .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.8))
                .frame(width: Popup.FilterPanel.chipAppIconSize)
            }
          }
        }

        Button {
          if isCustomDateSelected && isCustomDateExpanded {
            isCustomDateExpanded = false
            appState.history.filter.date = nil
          } else {
            isCustomDateExpanded = true
            appState.history.filter.date = .custom(start: customStartDate, end: customEndDate)
          }
        } label: {
          HStack(spacing: Popup.FilterPanel.chipIconSpacing) {
            Image(systemName: "calendar.badge.plus")
              .font(.system(size: Popup.FilterPanel.chipIconSize, weight: .regular))
              .foregroundStyle(isCustomDateSelected ? Color.primary : Color.primary.opacity(0.8))
              .frame(width: Popup.FilterPanel.chipAppIconSize)

            Text("filter_date_custom")
              .font(.system(size: Popup.FilterPanel.chipFontSize, weight: .regular))
              .foregroundStyle(isCustomDateSelected ? Color.primary : Color.primary.opacity(0.9))

            Spacer()

            Image(systemName: isCustomDateExpanded ? "chevron.up" : "chevron.down")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(.secondary)
          }
          .padding(.horizontal, Popup.FilterPanel.chipHorizontalPadding)
          .frame(maxWidth: .infinity)
          .frame(height: Popup.FilterPanel.customDateRowHeight)
          .background(
            RoundedRectangle(cornerRadius: Popup.FilterPanel.customDateCornerRadius)
              .fill(customDateRowBackground)
          )
          .overlay(
            RoundedRectangle(cornerRadius: Popup.FilterPanel.customDateCornerRadius)
              .strokeBorder(
                isCustomDateSelected ? Popup.FilterPanel.chipSelectedBorder : Color.clear,
                lineWidth: 1
              )
          )
          .contentShape(RoundedRectangle(cornerRadius: Popup.FilterPanel.customDateCornerRadius))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
          isCustomRowHovered = hovering
        }

        if isCustomDateExpanded {
          HStack(spacing: Popup.FilterPanel.gridSpacing) {
            HStack(spacing: 6) {
              Text("filter_date_start")
                .font(.system(size: Popup.FilterPanel.chipFontSize - 1))
                .foregroundStyle(.secondary)
              DatePicker(
                "",
                selection: Binding(
                  get: { customStartDate },
                  set: { newValue in
                    customStartDate = newValue
                    if customStartDate > customEndDate {
                      customEndDate = customStartDate
                    }
                    appState.history.filter.date = .custom(start: customStartDate, end: customEndDate)
                  }
                ),
                displayedComponents: .date
              )
              .labelsHidden()
              .datePickerStyle(.compact)
              .controlSize(.small)
            }

            Spacer()

            HStack(spacing: 6) {
              Text("filter_date_end")
                .font(.system(size: Popup.FilterPanel.chipFontSize - 1))
                .foregroundStyle(.secondary)
              DatePicker(
                "",
                selection: Binding(
                  get: { customEndDate },
                  set: { newValue in
                    customEndDate = newValue
                    if customEndDate < customStartDate {
                      customStartDate = customEndDate
                    }
                    appState.history.filter.date = .custom(start: customStartDate, end: customEndDate)
                  }
                ),
                displayedComponents: .date
              )
              .labelsHidden()
              .datePickerStyle(.compact)
              .controlSize(.small)
            }
          }
          .padding(.horizontal, Popup.FilterPanel.chipHorizontalPadding)
          .padding(.vertical, Popup.FilterPanel.customDateEditorSpacing)
          .background(
            RoundedRectangle(cornerRadius: Popup.FilterPanel.customDateCornerRadius)
              .fill(Popup.FilterPanel.customDateEditorBackground)
          )
        }
      }
    }
  }

  private var customDateRowBackground: Color {
    if isCustomDateSelected {
      return Popup.FilterPanel.chipSelectedBackground
    }
    return isCustomRowHovered ? Popup.FilterPanel.chipHoverBackground : Popup.FilterPanel.chipBackground
  }
}
