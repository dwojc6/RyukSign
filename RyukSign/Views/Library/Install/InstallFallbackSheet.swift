//
//  InstallFallbackSheet.swift
//  RyukSign
//
//  Created by Ryuk
//

import SwiftUI
import NimbleViews

private struct InstallFallbackSheet: ViewModifier {
	@ObservedObject var installer: AppInstaller
	@State private var shared = false
	@State private var shareError: Error?

	func body(content: Content) -> some View {
		content.sheet(item: Binding(
			get: { installer.fallbackPage.map(Page.init) },
			set: { installer.fallbackPage = $0?.url }
		)) { page in
			SafariRepresentableView(url: page.url).ignoresSafeArea()
		}
		.sheet(item: Binding(
			get: { installer.shareDocument.map(Page.init) },
			set: { installer.shareDocument = $0?.url }
		), onDismiss: {
			installer.finishSharing(shared, error: shareError)
			shared = false
			shareError = nil
		}) { page in
			TrollStoreShareSheet(document: page.url) { completed, error in
				shared = completed
				shareError = error
				installer.shareDocument = nil
			}
		}
	}

	private struct Page: Identifiable {
		let url: URL
		var id: URL { url }
	}
}

extension View {
	func installFallbackSheet(_ installer: AppInstaller) -> some View {
		modifier(InstallFallbackSheet(installer: installer))
	}
}
