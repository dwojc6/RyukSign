//
//  UTType+ipa.swift
//  RyukSign
//
//  Created by samara on 11.04.2025.
//

import UniformTypeIdentifiers

extension UTType {
	static var dylib: UTType = .init(filenameExtension: "dylib")!
	static var deb: UTType = .init(filenameExtension: "deb")!
	/// Files.app tags `.bundle` directories as the system-declared `com.apple.bundle`
	/// UTI. The picker only matches against concrete types it sees on disk — it
	/// does NOT walk the conformsTo chain of an app-specific subtype. So we use the
	/// system type directly (with the custom `thewonderofyou.Feather.bundle` UTI as
	/// a fallback) to ensure `.bundle` directories show up as selectable.
	static var bundle: UTType = .init("com.apple.bundle") ?? .init("thewonderofyou.Feather.bundle") ?? .init(filenameExtension: "bundle")!
	static var ipa: UTType = .init(filenameExtension: "ipa")!
	static var tipa: UTType = .init(filenameExtension: "tipa")!
	static var entitlements: UTType = .init(filenameExtension: "entitlements", conformingTo: .data)!
	static var p12: UTType = .init(filenameExtension: "p12", conformingTo: .data)!
	static var mobileProvision: UTType = .init(filenameExtension: "mobileprovision", conformingTo: .data)!
	static var ryukBackup: UTType = .init(filenameExtension: "ryukbackup", conformingTo: .data)!
}
