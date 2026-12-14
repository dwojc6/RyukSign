import SwiftUI
import ImageIO
import QuickLook

struct WorkspaceImage: View {
	let item: WorkspaceItem
	@Environment(\.dismiss) private var dismiss
	@State private var bitmap: CGImage?
	@State private var failed = false
	@State private var preview: URL?
	@State private var zoom: CGFloat = 1
	@GestureState private var magnification: CGFloat = 1

	var body: some View {
		NavigationStack {
			Group {
				if let bitmap {
					GeometryReader { bounds in
						let scale = min(8, max(1, zoom * magnification))
						ScrollView([.horizontal, .vertical], showsIndicators: false) {
							Image(decorative: bitmap, scale: 1)
								.resizable()
								.scaledToFit()
								.frame(width: bounds.size.width * scale, height: bounds.size.height * scale)
								.accessibilityLabel(item.name)
								.onTapGesture(count: 2) { zoom = zoom == 1 ? 2 : 1 }
						}
						.simultaneousGesture(MagnificationGesture()
							.updating($magnification) { value, state, _ in state = value }
							.onEnded { zoom = min(8, max(1, zoom * $0)) })
					}
				} else if failed {
					Button("Open in Quick Look") { preview = item.url }
				} else { ProgressView() }
			}
			.quickLookPreview($preview)
			.navigationTitle(item.name)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
				ToolbarItem(placement: .primaryAction) { ShareLink(item: item.url) }
			}
			.task {
				let url = item.url
				bitmap = await Task.detached(priority: .userInitiated) {
					WorkspaceImage.decode(url, maxPixels: 4096)
				}.value
				failed = bitmap == nil
			}
		}
	}

	nonisolated static func decode(_ url: URL, maxPixels: Int) -> CGImage? {
		guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
		return CGImageSourceCreateThumbnailAtIndex(source, 0, [
			kCGImageSourceCreateThumbnailFromImageAlways: true,
			kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceShouldCacheImmediately: true,
			kCGImageSourceThumbnailMaxPixelSize: maxPixels
		] as CFDictionary)
	}
}
