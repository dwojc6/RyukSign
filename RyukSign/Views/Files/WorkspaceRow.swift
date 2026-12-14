import SwiftUI
import UniformTypeIdentifiers

extension WorkspaceItem {
	var isImage: Bool {
		!directory && !link && (ext == "webp" || UTType(filenameExtension: ext)?.conforms(to: .image) == true)
	}
}

private actor WorkspaceThumbnails {
	static let shared = WorkspaceThumbnails()
	private let cache = NSCache<NSString, CGImage>()

	private init() {
		cache.totalCostLimit = 12 * 1024 * 1024
	}

	func image(for item: WorkspaceItem, pixels: Int) -> CGImage? {
		guard !Task.isCancelled else { return nil }
		let key = "\(pixels):\(item.modified.timeIntervalSinceReferenceDate):\(item.size):\(item.url.path)" as NSString
		if let cached = cache.object(forKey: key) { return cached }
		guard let image = WorkspaceImage.decode(item.url, maxPixels: pixels) else { return nil }
		cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
		return image
	}
}

struct WorkspaceRow: View {
	let item: WorkspaceItem
	@Environment(\.displayScale) private var displayScale
	@State private var thumbnail: CGImage?

	private var style: (String, Color) {
		if item.link { return ("link", .secondary) }
		if item.ext == "app" || item.ext == "ipa" { return ("app.fill", .indigo) }
		if item.directory { return ("folder.fill", .blue) }
		if item.archive { return ("doc.zipper", .orange) }
		if item.ext == "plist" { return ("list.bullet.rectangle", .purple) }
		if let type = UTType(filenameExtension: item.ext) {
			if type.conforms(to: .image) { return ("photo", .green) }
			if type.conforms(to: .movie) { return ("film", .pink) }
			if type.conforms(to: .audio) { return ("music.note", .pink) }
			if type.conforms(to: .text) { return ("doc.text", .teal) }
		}
		return ("doc", .secondary)
	}

	var body: some View {
		HStack(spacing: 12) {
			Group {
				if let thumbnail {
					Image(decorative: thumbnail, scale: displayScale)
						.resizable()
						.scaledToFit()
						.frame(width: 34, height: 34)
						.clipShape(RoundedRectangle(cornerRadius: 5))
				} else {
					Image(systemName: style.0)
						.font(.title2)
						.foregroundStyle(style.1)
						.frame(width: 34)
				}
			}
			.accessibilityHidden(true)
			.task(id: item) {
				thumbnail = nil
				guard item.isImage else { return }
				let image = await WorkspaceThumbnails.shared.image(for: item, pixels: Int(34 * displayScale))
				if !Task.isCancelled { thumbnail = image }
			}
			VStack(alignment: .leading, spacing: 4) {
				Text(item.name).lineLimit(2).truncationMode(.middle)
				HStack {
					if item.link { Text("Symbolic link") }
					else if !item.directory { Text(item.formattedSize) }
					Text(item.modified, style: .date)
				}
				.font(.caption)
				.foregroundStyle(.secondary)
			}
			Spacer()
		}
		.padding(.vertical, 3)
		.contentShape(Rectangle())
	}
}
