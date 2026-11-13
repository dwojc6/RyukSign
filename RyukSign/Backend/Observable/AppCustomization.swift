import Foundation

/// Identity overrides belong to the original app, independently of any library copy.
/// Each app has its own defaults entry, so signing another app cannot overwrite it.
struct AppCustomization: Codable {
	var name: String?
	var identifier: String?
	var iconData: Data?

	private static func key(for identifier: String) -> String {
		"RyukSign.appCustomization.\(identifier)"
	}

	static func load(for identifier: String, defaults: UserDefaults = .standard) -> Self? {
		guard let data = defaults.data(forKey: key(for: identifier)) else { return nil }
		return try? JSONDecoder().decode(Self.self, from: data)
	}

	func save(for identifier: String, defaults: UserDefaults = .standard) {
		guard !identifier.isEmpty, let data = try? JSONEncoder().encode(self) else { return }
		defaults.set(data, forKey: Self.key(for: identifier))
	}
}
