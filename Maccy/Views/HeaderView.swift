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
  private var activePopover: NSPopover?
  private var retiringPopovers: Set<NSPopover> = []
  weak var anchorView: NSView?

  var isShown: Bool {
    activePopover?.isShown == true
  }

  var window: NSWindow? {
    activePopover?.contentViewController?.view.window
  }

  func containsMouseLocation(_ point: NSPoint) -> Bool {
    guard let popoverWindow = window, popoverWindow.isVisible else {
      return false
    }
    if popoverWindow.frame.contains(point) {
      return true
    }
    if let sheet = popoverWindow.attachedSheet, sheet.isVisible, sheet.frame.contains(point) {
      return true
    }
    if let childWindows = popoverWindow.childWindows {
      return childWindows.contains { $0.isVisible && $0.frame.contains(point) }
    }
    return false
  }

  func openIfReady() {
    guard let anchorView, anchorView.window != nil, activePopover == nil else { return }

    let hostingController = NSHostingController(
      rootView: FilterPopoverView()
        .environment(AppState.shared)
    )
    hostingController.sizingOptions = .preferredContentSize

    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentViewController = hostingController
    popover.delegate = self
    activePopover = popover

    let edge: NSRectEdge = anchorView.isFlipped ? .maxY : .minY
    popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: edge)
  }

  func closeIfShown() {
    guard let popover = activePopover else { return }
    activePopover = nil

    if popover.isShown {
      retiringPopovers.insert(popover)
      popover.close()
    } else {
      popover.delegate = nil
    }
  }

  func popoverShouldClose(_ popover: NSPopover) -> Bool {
    guard popover === activePopover else { return true }
    return AppState.shared.coordinator.filterPopoverShouldClose(popover)
  }

  func popoverWillShow(_ notification: Notification) {
    guard let shown = notification.object as? NSPopover, shown === activePopover else { return }
    AppState.shared.coordinator.filterPopoverWillShow(shown)
  }

  func popoverWillClose(_ notification: Notification) {
    guard let closed = notification.object as? NSPopover else { return }
    guard closed === activePopover else { return }

    retiringPopovers.insert(closed)
    activePopover = nil
    AppState.shared.coordinator.filterPopoverDidCloseExternally()
  }

  func popoverDidClose(_ notification: Notification) {
    guard let closed = notification.object as? NSPopover else { return }
    closed.delegate = nil
    retiringPopovers.remove(closed)

    if closed === activePopover {
      activePopover = nil
      AppState.shared.coordinator.filterPopoverDidCloseExternally()
    }
  }

  func isClickOnAnchorView() -> Bool {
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
}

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
            if appState.isMultiSelecting {
              appState.commitMultiSelect()
            } else {
              appState.enterMultiSelect()
            }
          } label: {
            // Off: outline. On with nothing checked: grey filled. Something checked: blue with a white tick.
            Group {
              if appState.isMultiSelecting && !appState.checkedIDs.isEmpty {
                HeaderIcon(name: "checkmark.square.fill", color: .white, secondaryColor: .accentColor)
              } else {
                HeaderIcon(name: appState.isMultiSelecting ? "checkmark.square.fill" : "checkmark.square")
              }
            }
            .contentShape(RoundedRectangle(cornerRadius: Popup.headerButtonCornerRadius))
          }
          .help(Text(appState.isMultiSelecting ? "multi_select_copy_tooltip" : "multi_select_tooltip"))
          .accessibilityLabel(Text(appState.isMultiSelecting ? "multi_select_copy_tooltip" : "multi_select_tooltip"))

          ToolbarButton {
            controller.togglePreview()
          } label: {
            HeaderIcon(name: "rectangle.leadinghalf.inset.filled")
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

          ToolbarButton {
            appState.popup.toggleFilterPopover()
          } label: {
            HeaderIcon(
              name: "line.3.horizontal.decrease",
              color: appState.history.hasActiveFilters ? Color.accentColor : Popup.headerIconColor
            )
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
        }
      }
      .padding(.leading, Popup.headerHorizontalPadding)
      .padding(.trailing, Popup.headerTrailingPadding)
      .frame(height: Popup.headerHeight)

      Divider()
    }
    .animation(.default.speed(3), value: appState.navigator.leadSelection)
    .background(.clear)
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
      appState.popup.updateHeaderHeight(newHeight)
    }
  }
}

private struct CategoryWheelScrollMonitor: NSViewRepresentable {
  let onScroll: (CGFloat, Bool) -> Void

  func makeNSView(context: Context) -> MonitorView {
    let view = MonitorView()
    view.onScroll = onScroll
    return view
  }

  func updateNSView(_ nsView: MonitorView, context: Context) {
    nsView.onScroll = onScroll
  }

  final class MonitorView: NSView {
    var onScroll: ((CGFloat, Bool) -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window != nil {
        installMonitorIfNeeded()
      } else {
        removeMonitor()
      }
    }

    isolated deinit {
      removeMonitor()
    }

    private func installMonitorIfNeeded() {
      guard monitor == nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
        guard let self,
              let window = self.window,
              event.window === window else {
          return event
        }
        let location = self.convert(event.locationInWindow, from: nil)
        guard self.bounds.contains(location) else {
          return event
        }
        let delta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
          ? event.scrollingDeltaY
          : event.scrollingDeltaX
        if delta != 0 {
          self.onScroll?(delta, event.hasPreciseScrollingDeltas)
        }
        return nil
      }
    }

    private func removeMonitor() {
      guard let monitor else { return }
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
  }
}

struct CategoryTabsView: View {
  @Binding var selectedCategory: HistoryCategory
  @Default(.showCategories) private var showCategories
  @Default(.visibleCategories) private var visibleCategories
  @Environment(AppState.self) private var appState

  @State private var scrollOffset: CGFloat = 0
  @State private var containerWidth: CGFloat = 0
  @State private var contentWidth: CGFloat = 0

  private var displayedCategories: [HistoryCategory] {
    HistoryCategory.displayedCategories(
      showCategories: showCategories,
      visibleCategories: visibleCategories
    )
  }

  private var maxScrollOffset: CGFloat {
    max(0, contentWidth - containerWidth)
  }

  private func clampScrollOffset() {
    let clamped = min(max(scrollOffset, 0), maxScrollOffset)
    if clamped != scrollOffset {
      scrollOffset = clamped
    }
  }

  private func handleScroll(delta: CGFloat, isPrecise: Bool) {
    guard maxScrollOffset > 0 else { return }
    let step = isPrecise ? delta : delta * Popup.categoryScrollWheelStep
    let nextOffset = min(max(scrollOffset - step, 0), maxScrollOffset)
    guard nextOffset != scrollOffset else { return }
    if isPrecise {
      scrollOffset = nextOffset
    } else {
      withAnimation(.easeOut(duration: Popup.categoryScrollAnimationDuration)) {
        scrollOffset = nextOffset
      }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      if !displayedCategories.isEmpty {
        Color.clear
          .frame(height: Popup.categoryBarHeight)
          .overlay(alignment: .leading) {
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
            .fixedSize(horizontal: true, vertical: false)
            .offset(x: -scrollOffset)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width in
              contentWidth = width
              clampScrollOffset()
            }
          }
          .clipShape(Rectangle())
          .background(
            CategoryWheelScrollMonitor { delta, isPrecise in
              handleScroll(delta: delta, isPrecise: isPrecise)
            }
          )
          .onGeometryChange(for: CGFloat.self, of: \.size.width) { width in
            containerWidth = width
            clampScrollOffset()
          }

        Divider()
      }
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
      appState.popup.updateCategoryHeight(newHeight)
    }
  }
}
