import SwiftUI

struct SlideoutView<Content: View, Slideout: View>: View {
  let controller: SlideoutController

  @ViewBuilder var content: () -> Content
  @ViewBuilder var slideout: () -> Slideout

  @ViewBuilder
  private var slideoutContainer: some View {
    VStack(spacing: 0) {
      slideout()
    }
    .frame(width: controller.slideoutWidth, alignment: .leading)
    .frame(maxHeight: .infinity, alignment: .top)
    .overlay(alignment: controller.placement == .left ? .trailing : .leading) {
      Divider()
        .padding(.vertical, Popup.verticalPadding)
    }
  }

  var body: some View {
    HStack(spacing: 0) {
      if controller.isOpen && controller.placement == .left {
        slideoutContainer
      }

      VStack(spacing: 0) {
        content()
      }
      .frame(width: Popup.width, alignment: .leading)

      if controller.isOpen && controller.placement == .right {
        slideoutContainer
      }
    }
  }
}
