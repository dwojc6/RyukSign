import SwiftUI

struct WorkspaceEditor: View {
	let item: WorkspaceItem
	let onSave: () -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var text = ""
	@State private var document: WorkspaceDocument?
	private var original: String { document?.original ?? "" }
	private var ready: Bool { document != nil }
	@State private var tree: Any?
	@State private var showingTree = false
	@State private var discard = false
	@State private var problem: String?

	var body: some View {
		NavigationStack {
			TextEditor(text: $text)
				.font(.system(.body, design: .monospaced))
				.autocorrectionDisabled()
				.textInputAutocapitalization(.never)
				.padding(.horizontal, 10)
				.disabled(!ready)
				.navigationTitle(item.name)
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button("Cancel") {
							if text == original { dismiss() } else { discard = true }
						}
					}
					if item.ext == "plist" {
						ToolbarItem(placement: .navigationBarTrailing) {
							Button("Edit Entries") {
								do {
									let value = try PropertyListSerialization.propertyList(from: Data(text.utf8), format: nil)
									guard value is [String: Any] || value is [Any] else {
										throw WorkspaceDisk.Failure("Edit this single value directly in XML.")
									}
									tree = value
									showingTree = true
								} catch { problem = error.localizedDescription }
							}
							.disabled(!ready)
						}
					}
					ToolbarItem(placement: .confirmationAction) {
						Button("Save", action: save).disabled(!ready || text == original)
					}
				}
				.navigationDestination(isPresented: $showingTree) {
					if let tree {
						PlistNodeView(title: item.name, value: tree) { updated in
							do {
								let xml = try PropertyListSerialization.data(fromPropertyList: updated, format: .xml, options: 0)
								text = String(decoding: xml, as: UTF8.self)
							} catch { problem = error.localizedDescription }
						}
					}
				}
				.confirmationDialog("Discard changes?", isPresented: $discard) {
					Button("Discard Changes", role: .destructive) { dismiss() }
				}
				.alert("Editor", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
					Button("OK") { if !ready { dismiss() } }
				} message: { Text(problem ?? "") }
		}
		.interactiveDismissDisabled(text != original)
		.task {
			guard !ready else { return }
			do {
				let url = item.url
				let loaded = try await Task.detached(priority: .userInitiated) { try WorkspaceDocument(url: url) }.value
				text = loaded.original
				document = loaded
			} catch { problem = error.localizedDescription }
		}
	}

	private func save() {
		guard let document else { return }
		do {
			try document.save(text)
			onSave()
			dismiss()
		} catch { problem = error.localizedDescription }
	}
}
