import Foundation
import ZIPFoundation

struct WorkspaceItem: Identifiable, Hashable {
	let url: URL
	let directory: Bool
	let link: Bool
	let size: Int64
	let modified: Date
	var id: URL { url }
	var name: String { url.lastPathComponent }
	var ext: String { url.pathExtension.lowercased() }
	var archive: Bool { !directory && ["ipa", "zip"].contains(ext) }
	var package: Bool { directory && (ext == "app" || name == "Payload") }
	var formattedSize: String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }
}

enum WorkspaceDisk {
	static let root = URL.applicationSupportDirectory.appendingPathComponent("FileWorkspace", isDirectory: true)
	private static let fm = FileManager.default
	struct Failure: LocalizedError {
		let errorDescription: String?
		init(_ message: String) { errorDescription = message }
	}

	static func list(_ folder: URL) throws -> [WorkspaceItem] {
		if folder == root { try fm.createDirectory(at: root, withIntermediateDirectories: true) }
		let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
		return try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)).map { url in
			let info = try url.resourceValues(forKeys: keys)
			let link = info.isSymbolicLink == true
			return WorkspaceItem(url: url, directory: !link && info.isDirectory == true, link: link,
				size: Int64(info.fileSize ?? 0), modified: info.contentModificationDate ?? .distantPast)
		}
	}

	static func child(_ name: String, in folder: URL) throws -> URL {
		guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
			  ![".", ".."].contains(name), !name.contains("/"), !name.contains("\0") else {
			throw Failure("Choose a valid name without slashes.")
		}
		return folder.appendingPathComponent(name, isDirectory: false)
	}

	static func unique(_ name: String, in folder: URL) throws -> URL {
		let url = try child(name, in: folder)
		var result = url
		var number = 2
		while (try? fm.attributesOfItem(atPath: result.path)) != nil {
			let ext = url.pathExtension
			let suffix = ext.isEmpty ? "" : "." + ext
			result = try child(url.deletingPathExtension().lastPathComponent + " \(number)" + suffix, in: folder)
			number += 1
		}
		return result
	}

	static func transfer(_ sources: [URL], to folder: URL, move: Bool = false, importing: Bool = false) throws {
		for source in sources {
			let scoped = importing && source.startAccessingSecurityScopedResource()
			defer { if scoped { source.stopAccessingSecurityScopedResource() } }
			let parent = folder.standardizedFileURL.path
			let path = source.standardizedFileURL.path
			guard parent != path, !parent.hasPrefix(path + "/") else {
				throw Failure("A folder cannot go inside itself.")
			}
			if move && source.deletingLastPathComponent().path == parent { continue }
			let destination = try unique(source.lastPathComponent, in: folder)
			if move {
				try fm.moveItem(at: source, to: destination)
			} else {
				do { try fm.copyItem(at: source, to: destination) }
				catch {
					try? fm.removeItem(at: destination)
					throw error
				}
			}
		}
	}

	/// Publish only complete IPAs so Files never displays a partially written archive.
	@discardableResult
	static func writeIPA(from app: URL, to folder: URL = root) throws -> URL {
		try fm.createDirectory(at: folder, withIntermediateDirectories: true)
		let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		defer { try? fm.removeItem(at: temp) }
		try InstallArchive.write(app: app, to: temp) { _ in }
		let name = app.deletingPathExtension().lastPathComponent + ".ipa"
		while true {
			let output = try unique(name, in: folder)
			do {
				try fm.moveItem(at: temp, to: output)
				return output
			} catch CocoaError.fileWriteFileExists {
				// Another import finished between name selection and the move.
				continue
			}
		}
	}

	static func pack(_ item: WorkspaceItem, ipa: Bool) throws {
		let folder = item.url.deletingLastPathComponent()
		var name = item.name + ".zip"
		if ipa {
			let app: URL
			if item.name == "Payload" {
				let apps = try list(item.url).filter { $0.directory && $0.ext == "app" }
				guard apps.count == 1 else { throw Failure("Payload must contain one .app folder.") }
				app = apps[0].url
			} else { app = item.url }
			guard fm.fileExists(atPath: app.appendingPathComponent("Info.plist").path) else {
				throw Failure("The app is missing Info.plist.")
			}
			if item.ext == "app" {
				try writeIPA(from: app, to: folder)
				return
			}
			name = app.deletingPathExtension().lastPathComponent + ".ipa"
		}
		let output = try unique(name, in: folder)
		let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		defer { try? fm.removeItem(at: temp) }
		try fm.zipItem(at: item.url, to: temp, compressionMethod: ipa ? .none : .deflate)
		try fm.moveItem(at: temp, to: output)
	}

	/// Stage extraction privately. Install relative links last so a later entry can never write through one.
	static func unpack(_ url: URL) throws -> URL {
		let base = url.deletingPathExtension()
		let folderName = base.pathExtension.lowercased() == "app" ? base.lastPathComponent + " Extracted" : base.lastPathComponent
		let output = try unique(folderName, in: url.deletingLastPathComponent())
		let stage = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try fm.createDirectory(at: stage, withIntermediateDirectories: false)
		defer { try? fm.removeItem(at: stage) }
		let archive = try Archive(url: url, accessMode: .read)
		var links: [(URL, String)] = []
		var count = 0
		let free = try stage.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
		var remaining = free.map { UInt64(max(0, $0 - 32 * 1024 * 1024)) } ?? UInt64.max
		let invalid = Failure("The archive contains an unsafe path or damaged entry.")
		for entry in archive {
			count += 1
			guard count <= 250_000 else { throw Failure("Too many archive entries.") }
			guard entry.uncompressedSize <= remaining else { throw Failure("There isn’t enough free space to unpack this archive.") }
			remaining -= entry.uncompressedSize
			let components = entry.path.split(separator: "/").filter { $0 != "." }
			if components.isEmpty && entry.type == .directory && entry.path.hasPrefix("./") { continue }
			guard !components.isEmpty, !entry.path.hasPrefix("/"), !entry.path.contains("\0"),
				  !entry.path.contains("\\"), !components.contains("..") else { throw invalid }
			let target = stage.appendingPathComponent(components.joined(separator: "/"), isDirectory: entry.type == .directory)
			if entry.type == .directory {
				try fm.createDirectory(at: target, withIntermediateDirectories: true)
				continue
			}
			try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
			if entry.type == .symlink {
				guard entry.uncompressedSize <= 4096 else { throw invalid }
				var bytes = Data()
				let crc = try archive.extract(entry) { chunk in
					guard bytes.count + chunk.count <= 4096 else { throw invalid }
					bytes.append(chunk)
				}
				guard crc == entry.checksum, let path = String(data: bytes, encoding: .utf8),
					  !path.isEmpty, !path.hasPrefix("/"), !path.contains("\0"),
					  !path.split(separator: "/").contains("..") else { throw invalid }
				links.append((target, path))
				continue
			}
			guard !fm.fileExists(atPath: target.path), fm.createFile(atPath: target.path, contents: nil) else { throw invalid }
			let file = try FileHandle(forWritingTo: target)
			var written: UInt64 = 0
			do {
				let crc = try archive.extract(entry, bufferSize: 256 * 1024) { data in
					written += UInt64(data.count)
					guard written <= entry.uncompressedSize else { throw invalid }
					try file.write(contentsOf: data)
				}
				try file.close()
				guard written == entry.uncompressedSize, crc == entry.checksum else { throw invalid }
			} catch {
				try? file.close()
				throw error
			}
			let mode = (entry.fileAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
			try fm.setAttributes([.posixPermissions: (mode & 0o777) | 0o600], ofItemAtPath: target.path)
		}
		guard count > 0 else { throw Failure("The archive is empty or unreadable.") }
		for (target, path) in links {
			try fm.createSymbolicLink(atPath: target.path, withDestinationPath: path)
		}
		try fm.moveItem(at: stage, to: output)
		return output
	}
}
