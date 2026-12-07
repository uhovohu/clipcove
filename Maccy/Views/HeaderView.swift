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

@MainActor
final class FilterPopoverController: NSObject, NSPopoverDelegate {
  private var popover: NSPopover?
  weak var anchorView: NSView?

  var isShown: Bool {
    popover?.isShown == true
  }

  var window: NSWindow? {
    popover?.contentViewController?.view.window
  }

  func toggle() {
    if isShown {
      close()
    } else {
      open()
    }
  }

  func open() {
    guard let anchorView, anchorView.window != nil, !isShown else { return }

    let hostingController = NSHostingController(
      rootView: FilterPopoverView()
        .environment(AppState.shared)
    )
    hostingController.sizingOptions = .preferredContentSize

    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentViewController = hostingController
    popover.delegate = self
    self.popover = popover

    let edge: NSRectEdge = anchorView.isFlipped ? .maxY : .minY
    popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: edge)
  }

  func close(restoreMainKey: Bool = false) {
    guard let popover, popover.isShown else { return }
    popover.close()
    if restoreMainKey {
      AppState.shared.appDelegate?.popover.window?.makeKey()
    }
  }

  func popoverShouldClose(_ popover: NSPopover) -> Bool {
    if isClickOnAnchorView() {
      return false
    }
    if isClickInsideChildWindow(of: popover) {
      return false
    }
    return true
  }

  func popoverWillShow(_ notification: Notification) {
    AppState.shared.isFilterPopoverOpen = true
    AppState.shared.suppressMainPopoverCloseForFilter = false
  }

  func popoverWillClose(_ notification: Notification) {
    AppState.shared.isFilterPopoverOpen = false
    if let height = AppState.shared.popup.pendingListHeight {
      AppState.shared.popup.resize(height: height)
    }
    AppState.shared.suppressMainPopoverCloseForFilter = true
    DispatchQueue.main.async {
      AppState.shared.suppressMainPopoverCloseForFilter = false
    }
  }

  private func isClickOnAnchorView() -> Bool {
    let isLeftMouseDown = NSApp.currentEvent?.type == .leftMouseDown
      || (NSEvent.pressedMouseButtons & 1) != 0
    guard isLeftMouseDown,
          let anchorView,
          let window = anchorView.window else {
      return false
    }

    let rectInScreen = window.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
    return rectInScreen.contains(NSEvent.mouseLocation)
  }

  private func isClickInsideChildWindow(of popover: NSPopover) -> Bool {
    guard let popoverWindow = popover.contentViewController?.view.window,
          let childWindows = popoverWindow.childWindows,
          !childWindows.isEmpty else {
      return false
    }
    let mouse = NSEvent.mouseLocation
    return childWindows.contains { $0.isVisible && $0.frame.contains(mouse) }
  }
}

private struct FilterChipButton<LeadingIcon: View>: View {
  let title: Text
  let isSelected: Bool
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
          .truncationMode(.tail)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Popup.FilterPanel.chipHorizontalPadding)
      .frame(maxWidth: .infinity)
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

private struct FilterPopoverView: View {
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

  private var threeColumns: [GridItem] {
    Array(
      repeating: GridItem(.flexible(), spacing: Popup.FilterPanel.gridSpacing),
      count: 3
    )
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

      LazyVGrid(columns: threeColumns, spacing: Popup.FilterPanel.gridSpacing) {
        ForEach(HistoryFilterType.allCases) { type in
          let isSelected = appState.history.filter.type == type
          FilterChipButton(
            title: Text(type.titleKey),
            isSelected: isSelected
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

  private func sourceAppsSection(apps: [HistorySourceApp]) -> some View {
    VStack(alignment: .leading, spacing: Popup.FilterPanel.sectionTitleSpacing) {
      sectionTitle("filter_section_source_app")

      LazyVGrid(columns: threeColumns, spacing: Popup.FilterPanel.gridSpacing) {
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
              isSelected: isSelected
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

struct HeaderView: View {
  @State private var appState = AppState.shared

  let controller: SlideoutController

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .center, spacing: Popup.headerIconSpacing) {
        ListHeaderView(
          searchQuery: $appState.history.searchQuery
        )

        HStack(alignment: .center, spacing: Popup.headerActionButtonSpacing) {
          ToolbarButton {
            appState.popup.toggleFilterPopover()
          } label: {
            Image(
              systemName: appState.history.hasActiveFilters
                ? "line.3.horizontal.decrease.circle.fill"
                : "line.3.horizontal.decrease.circle"
            )
            .font(.system(size: Popup.filterButtonIconSize, weight: .regular))
            .foregroundStyle(appState.history.hasActiveFilters ? Color.accentColor : Popup.headerIconColor)
            .frame(width: Popup.headerFilterButtonWidth, height: Popup.headerButtonHeight)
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

          ToolbarButton {
            controller.togglePreview()
          } label: {
            Image(systemName: controller.placement == .right ? "sidebar.right" : "sidebar.left")
              .font(.system(size: Popup.previewButtonIconSize, weight: .regular))
              .foregroundStyle(Popup.headerIconColor)
              .frame(width: Popup.headerPreviewButtonWidth, height: Popup.headerButtonHeight)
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
        }
      }
      .padding(.leading, Popup.headerHorizontalPadding)
      .padding(.trailing, Popup.headerTrailingPadding)
      .frame(height: Popup.headerHeight)

      Divider()
    }
    .animation(.default.speed(3), value: appState.navigator.leadSelection)
    .background(.clear)
    .readHeight(appState, into: \.popup.headerHeight)
  }
}

struct CategoryTabsView: View {
  @Binding var selectedCategory: HistoryCategory
  @Default(.visibleCategories) private var visibleCategories
  @Environment(AppState.self) private var appState

  private var displayedCategories: [HistoryCategory] {
    HistoryCategory.allCases.filter { visibleCategories.contains($0) }
  }

  var body: some View {
    VStack(spacing: 0) {
      if !displayedCategories.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: Popup.categoryPillSpacing) {
            ForEach(displayedCategories) { category in
              let isSelected = selectedCategory == category
              Button {
                selectedCategory = category
              } label: {
                Text(category.titleKey)
                  .font(.system(size: Popup.categoryFontSize, weight: .regular))
                  .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                  .fixedSize()
                  .padding(.horizontal, Popup.categoryPillHorizontalPadding)
                  .frame(height: Popup.categoryPillHeight)
                  .background(
                    Capsule()
                      .fill(isSelected ? Color.primary.opacity(0.09) : Color.clear)
                  )
                  .overlay(
                    Capsule()
                      .strokeBorder(
                        Color.primary.opacity(isSelected ? 0.22 : 0.14),
                        lineWidth: 1
                      )
                  )
                  .contentShape(Capsule())
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, Popup.categoryHorizontalPadding)
        }
        .frame(height: Popup.categoryBarHeight)

        Divider()
      }
    }
    .readHeight(appState, into: \.popup.categoryHeight)
    .onChange(of: appState.popup.categoryHeight) {
      appState.popup.needsResize = true
    }
  }
}
