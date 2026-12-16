import SwiftUI

struct TrollStoreShareSheet: UIViewControllerRepresentable {
	let document: URL
	let completed: (Bool, Error?) -> Void

	func makeUIViewController(context: Context) -> UIActivityViewController {
		let controller = UIActivityViewController(activityItems: [document], applicationActivities: nil)
		controller.completionWithItemsHandler = { _, shared, _, error in
			DispatchQueue.main.async { completed(shared, error) }
		}
		return controller
	}

	func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
