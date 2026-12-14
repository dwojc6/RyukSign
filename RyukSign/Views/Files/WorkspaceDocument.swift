import Foundation

/// A plist is edited as XML even when its on-disk representation is binary.
struct WorkspaceDocument {
	let url: URL
	let original: String
	private var format = PropertyListSerialization.PropertyListFormat.xml
	private var encoding = String.Encoding.utf8

	init(url: URL) throws {
		self.url = url
		let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
		guard bytes <= 8 * 1024 * 1024 else { throw WorkspaceDisk.Failure("Use Quick Look for files larger than 8 MB.") }
		if url.pathExtension.lowercased() == "plist" {
			let object = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: &format)
			let xml = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
			original = String(decoding: xml, as: UTF8.self)
		} else {
			original = try String(contentsOf: url, usedEncoding: &encoding)
		}
	}

	func save(_ text: String) throws {
		let data: Data
		if url.pathExtension.lowercased() == "plist" {
			let object = try PropertyListSerialization.propertyList(from: Data(text.utf8), format: nil)
			data = try PropertyListSerialization.data(fromPropertyList: object, format: format == .binary ? .binary : .xml, options: 0)
		} else {
			guard let encoded = text.data(using: encoding) else { throw WorkspaceDisk.Failure("Some characters cannot be saved in the original encoding.") }
			data = encoded
		}
		try data.write(to: url, options: .atomic)
	}
}
