import Foundation

enum TrollStoreHandoff {
	static let method = 2

	static func supports(_ version: OperatingSystemVersion) -> Bool {
		version.majorVersion == 16 && (version.minorVersion < 6 ||
			(version.minorVersion == 6 && version.patchVersion <= 1))
	}

	static var available: Bool {
		#if os(iOS) && !targetEnvironment(macCatalyst)
		return supports(ProcessInfo.processInfo.operatingSystemVersion)
		#else
		return false
		#endif
	}

	static var selected: Bool {
		available && UserDefaults.standard.integer(forKey: "Feather.installationMethod") == method
	}

	static func installURL(port: Int, name: String) -> URL? {
		var components = URLComponents()
		components.scheme = "apple-magnifier"
		components.host = "install"
		components.queryItems = [URLQueryItem(name: "url", value: "http://127.0.0.1:\(port)/\(name)")]
		return components.url
	}

	// TrollStore declares com.opa334.trollstore.tipa. Rename only the temporary
	// installation package, retaining it until the system share sheet closes.
	static func prepare(_ package: URL) throws -> URL {
		let document = package.deletingPathExtension().appendingPathExtension("tipa")
		try FileManager.default.moveItem(at: package, to: document)
		return document
	}
}
