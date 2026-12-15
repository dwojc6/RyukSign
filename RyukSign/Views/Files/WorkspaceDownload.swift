import Foundation
import ZIPFoundation

extension WorkspaceDisk {
	/// Download to disk first. A redirect or a signed URL may not have an IPA extension.
	static func downloadIPA(_ input: String) async throws -> URL {
		let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let url = URL(string: address),
			  let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
			  let host = url.host, !host.isEmpty else {
			throw Failure("Enter an HTTP or HTTPS link to an IPA file.")
		}

		let (temp, response) = try await URLSession.shared.download(from: url)
		defer { try? FileManager.default.removeItem(at: temp) }
		try Task.checkCancellation()
		guard let http = response as? HTTPURLResponse else { throw Failure("Invalid server response.") }
		guard http.statusCode == 200 else {
			throw Failure("The download failed (HTTP \(http.statusCode)). Check the link and try again.")
		}

		let invalid = Failure("This link didn’t return an IPA. Use a direct download link, not a webpage.")
		let archive: Archive
		do { archive = try Archive(url: temp, accessMode: .read) }
		catch { throw invalid }
		var appName: String?
		for entry in archive {
			try Task.checkCancellation()
			let parts = entry.path.split(separator: "/")
			if entry.type == .file, parts.count == 3, parts[0] == "Payload",
			   parts[1].hasSuffix(".app"), parts[2] == "Info.plist", entry.uncompressedSize > 0 {
				appName = String(parts[1].dropLast(4))
				break
			}
		}
		guard let appName else { throw invalid }

		let candidates = [response.suggestedFilename, response.url?.lastPathComponent, url.lastPathComponent, appName + ".ipa"]
		let name = candidates.compactMap { $0 }.first {
			$0.lowercased().hasSuffix(".ipa") && !$0.hasPrefix(".") && $0.utf8.count <= 240 &&
			!$0.contains("/") && !$0.contains("\\") && $0.rangeOfCharacter(from: .controlCharacters) == nil
		} ?? "Download.ipa"
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let destination = try unique(name, in: root)
		try Task.checkCancellation()
		try FileManager.default.moveItem(at: temp, to: destination)
		return destination
	}
}
