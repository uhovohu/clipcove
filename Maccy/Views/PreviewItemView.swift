import AppKit
import KeyboardShortcuts
import SwiftUI

struct PreviewItemView: View {
  private static let largeTextThreshold = 1_000

  var item: HistoryItemDecorator

  @ViewBuilder
  func previewImage(content: () -> some View) -> some View {
    content()
      .aspectRatio(contentMode: .fit)
      .clipShape(.rect(cornerRadius: 5))
      // Let tall images shrink to the space above the divider instead of overflowing it.
      .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if item.hasImage {
        AsyncView<NSImage?, _, _>(id: item.id) {
          return await item.asyncGetPreviewImage()
        } content: { image in
          if let image = image {
            previewImage {
              Image(nsImage: image)
                .resizable()
            }
          } else {
            previewImage {
              ZStack {
                Color.gray.opacity(0.3)
                  .frame(
                    idealWidth: HistoryItemDecorator.previewImageSize.width,
                    idealHeight: HistoryItemDecorator.previewImageSize.height
                  )
                Image(systemName: "photo.badge.exclamationmark")
                  .symbolRenderingMode(.multicolor)
                  .frame(alignment: .center)
              }
            }
          }
        } placeholder: {
          previewImage {
            ZStack {
              Color.gray.opacity(0.3)
                .frame(
                  idealWidth: HistoryItemDecorator.previewImageSize.width,
                  idealHeight: HistoryItemDecorator.previewImageSize.height
                )
              ProgressView()
                .frame(alignment: .center)
            }
          }
        }
      } else {
        if item.previewText.byteCount >= Self.largeTextThreshold {
          LargeTextView(text: item.previewText.string)
            .id("textpreview-\(item.id)")
        } else {
          ScrollView {
            Text(item.previewText.string)
              .font(.body)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(maxWidth: .infinity)
        }
      }

      Spacer(minLength: 0)

      // Full width of the pane, same margin above and below as around it.
      Divider()
        .padding(.horizontal, -Popup.previewPadding)
        .padding(.vertical, Popup.previewPadding)

      if let application = item.application {
        HStack(spacing: 3) {
          Text("Application", tableName: "PreviewItemView")
            .fixedSize(horizontal: true, vertical: false)
          AppImageView(
            appImage: item.applicationImage,
            size: NSSize(width: 11, height: 11)
          )
          Text(application)
            .truncationMode(.tail)
        }
        .lineLimit(1)
      }

      if item.hasImage, let image = item.item.image {
        HStack(spacing: 3) {
          Text("Dimensions", tableName: "PreviewItemView")
            .fixedSize(horizontal: true, vertical: false)
          Text("\(Int(image.pixelSize.width))×\(Int(image.pixelSize.height))")
        }
        .lineLimit(1)
      }

      if item.hasImage, let size = item.imageSize {
        HStack(spacing: 3) {
          Text("Size", tableName: "PreviewItemView")
            .fixedSize(horizontal: true, vertical: false)
          Text(size)
        }
        .lineLimit(1)
      }

      HStack(spacing: 3) {
        Text("FirstCopyTime", tableName: "PreviewItemView")
          .fixedSize(horizontal: true, vertical: false)
        Text(item.item.firstCopiedAt, style: .date)
          .fixedSize(horizontal: true, vertical: false)
        Text(item.item.firstCopiedAt, style: .time)
          .fixedSize(horizontal: true, vertical: false)
      }
      .lineLimit(1)

      HStack(spacing: 3) {
        Text("LastCopyTime", tableName: "PreviewItemView")
          .fixedSize(horizontal: true, vertical: false)
        Text(item.item.lastCopiedAt, style: .date)
          .fixedSize(horizontal: true, vertical: false)
        Text(item.item.lastCopiedAt, style: .time)
          .fixedSize(horizontal: true, vertical: false)
      }
      .lineLimit(1)

      HStack(spacing: 3) {
        Text("NumberOfCopies", tableName: "PreviewItemView")
          .fixedSize(horizontal: true, vertical: false)
        Text(String(item.item.numberOfCopies))
      }
      .lineLimit(1)
    }
    .controlSize(.small)
  }
}
