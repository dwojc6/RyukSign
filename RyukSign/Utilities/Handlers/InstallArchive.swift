import Foundation
import Minizip

/// Stream the signed bundle directly into a stored IPA. Never follow bundle symlinks.
enum InstallArchive {
	static func write(app: URL, to destination: URL, progress: (Double) -> Void) throws {
		let paths = [""] + (try FileManager.default.subpathsOfDirectory(atPath: app.path))
		guard let zip = destination.path.withCString({ zipOpen64($0, 0) }) else {
			throw CocoaError(.fileWriteUnknown)
		}
		var closed = false
		defer { if !closed { zipClose(zip, nil) } }
		let buffer = UnsafeMutableRawPointer.allocate(byteCount: 512 * 1024, alignment: 16)
		defer { buffer.deallocate() }

		func check(_ status: Int32) throws {
			guard status == 0 else { throw CocoaError(.fileWriteUnknown) }
		}

		for (index, path) in paths.enumerated() {
			try Task.checkCancellation()
			let source = path.isEmpty ? app.path : app.path + "/" + path
			var attributes = stat()
			guard lstat(source, &attributes) == 0 else { throw CocoaError(.fileReadUnknown) }
			let kind = attributes.st_mode & S_IFMT
			var name = "Payload/" + app.lastPathComponent
			if !path.isEmpty { name += "/" + path }
			if kind == S_IFDIR { name += "/" }
			var info = zip_fileinfo()
			info.external_fa = UInt(attributes.st_mode) << 16
			var date = tm()
			localtime_r(&attributes.st_mtimespec.tv_sec, &date)
			info.tmz_date = tm_zip(tm_sec: UInt32(date.tm_sec), tm_min: UInt32(date.tm_min),
				tm_hour: UInt32(date.tm_hour), tm_mday: UInt32(date.tm_mday),
				tm_mon: UInt32(date.tm_mon), tm_year: UInt32(max(1980, date.tm_year + 1900)))
			// Unix permissions, UTF-8 names, ZIP64 for large entries.
			try check(zipOpenNewFileInZip4_64(zip, name, &info, nil, 0, nil, 0, nil,
				0, 0, 0, -15, 8, 0, nil, 0, 0x031e, 0x800, attributes.st_size >= UInt32.max ? 1 : 0))
			switch kind {
			case S_IFDIR: break
			case S_IFLNK:
				let target = try FileManager.default.destinationOfSymbolicLink(atPath: source)
				try target.withCString { try check(zipWriteInFileInZip(zip, $0, UInt32(target.utf8.count))) }
			case S_IFREG:
				let fd = open(source, O_RDONLY | O_NOFOLLOW)
				guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
				defer { close(fd) }
				var total = 0
				while true {
					try Task.checkCancellation()
					let count = read(fd, buffer, 512 * 1024)
					if count < 0 && errno == EINTR { continue }
					guard count >= 0 else { throw CocoaError(.fileReadUnknown) }
					if count == 0 { break }
					try check(zipWriteInFileInZip(zip, buffer, UInt32(count)))
					total += count
				}
				guard total == attributes.st_size else { throw CocoaError(.fileReadCorruptFile) }
			default: throw CocoaError(.fileReadUnsupportedScheme)
			}
			try check(zipCloseFileInZip(zip))
			progress(Double(index + 1) / Double(paths.count))
		}
		closed = true
		try check(zipClose(zip, nil))
	}
}
