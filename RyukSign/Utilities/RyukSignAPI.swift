//
//  RyukSignAPI.swift
//  RyukSign
//
//  RyukSign configuration and constants
//

import Foundation

enum RyukSignAPI {
	// MARK: - Repos

	static let reposListURL = URL(string: "https://raw.githubusercontent.com/faroukbmiled/RyukSign/refs/heads/main/repos.json")!

	// MARK: - Device Identity

	static var deviceUUID: String? {
		if let existing = IdentityVault.read(.deviceUUID) {
			return existing
		}

		let uuid = UUID().uuidString
		IdentityVault.write(.deviceUUID, uuid)
		return uuid
	}

	// MARK: - Premium Sources Storage (UserDefaults)

	private static let premiumSourcesKey = "RyukSign.premiumSourceHosts"

	static var premiumSourceHosts: Set<String> {
		get {
			let array = UserDefaults.standard.stringArray(forKey: premiumSourcesKey) ?? []
			return Set(array)
		}
		set {
			UserDefaults.standard.set(Array(newValue), forKey: premiumSourcesKey)
		}
	}

	static func isPremiumSource(_ url: URL) -> Bool {
		guard let host = url.host?.lowercased() else { return false }
		return premiumSourceHosts.contains(host)
	}

	/// Unregister a premium source host once no remaining source uses it.
	static func unregisterPremiumSourceIfNeeded(_ url: URL, remainingSourceURLs: [URL]) {
		guard let host = url.host?.lowercased() else { return }
		guard premiumSourceHosts.contains(host) else { return }

		let otherSourcesWithSameHost = remainingSourceURLs.filter { sourceURL in
			guard let sourceHost = sourceURL.host?.lowercased() else { return false }
			return sourceHost == host
		}

		if otherSourcesWithSameHost.isEmpty {
			var hosts = premiumSourceHosts
			hosts.remove(host)
			premiumSourceHosts = hosts
		}
	}

	static func authHeaders(for url: URL) -> [String: String] {
		guard isPremiumSource(url), let uuid = deviceUUID else {
			return [:]
		}
		return ["ryukSignUUID": uuid]
	}

	static func applyAuthHeaders(to request: inout URLRequest) {
		guard let url = request.url, isPremiumSource(url), let uuid = deviceUUID else {
			return
		}
		request.setValue(uuid, forHTTPHeaderField: "ryukSignUUID")
	}

	// MARK: - Excluded Sources

	private static let excludedSourcesKey = "RyukSign.excludedSourceIdentifiers"

	/// Set of source identifiers excluded from "All Repositories"
	static var excludedSourceIdentifiers: Set<String> {
		get {
			let array = UserDefaults.standard.stringArray(forKey: excludedSourcesKey) ?? []
			return Set(array)
		}
		set {
			UserDefaults.standard.set(Array(newValue), forKey: excludedSourcesKey)
		}
	}

	static func isSourceExcluded(_ identifier: String) -> Bool {
		excludedSourceIdentifiers.contains(identifier)
	}

	static func setSourceExcluded(_ identifier: String, excluded: Bool) {
		var ids = excludedSourceIdentifiers
		if excluded {
			ids.insert(identifier)
		} else {
			ids.remove(identifier)
		}
		excludedSourceIdentifiers = ids
	}
}
