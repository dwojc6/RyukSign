import NimbleExtensions
import SwiftUI
import QuickLook
import UniformTypeIdentifiers

extension Notification.Name {
	static let workspaceIPAImported = Notification.Name("workspaceIPAImported")
}

struct WorkspaceView: View {
	@State private var path: [URL] = []
	@State private var clipboard: WorkspaceClipboard?

	var body: some View {
		NavigationStack(path: $path) {
			WorkspaceFolder(folder: WorkspaceDisk.root, path: $path, clipboard: $clipboard)
				.navigationDestination(for: URL.self) { url in
					WorkspaceFolder(folder: url, path: $path, clipboard: $clipboard)
				}
		}
	}
}

private struct WorkspaceClipboard {
	let sources: [URL]
	let move: Bool
}

private struct WorkspaceFolder: View {
	let folder: URL
	@Binding var path: [URL]
	@Binding var clipboard: WorkspaceClipboard?
	@State private var items: [WorkspaceItem] = []
	@State private var query = ""
	@State private var sort = "Name"
	@State private var loading = true
	@State private var operation: String?
	@State private var importing = false
	@State private var enteringURL = false
	@State private var address = ""
	@State private var download: Task<Void, Never>?
	@State private var selecting = false
	@State private var selection = Set<URL>()
	@State private var prompt: Prompt?
	@State private var name = ""
	@State private var editing: WorkspaceItem?
	@State private var preview: URL?
	@State private var image: WorkspaceItem?
	@State private var info: WorkspaceItem?
	@State private var problem: String?

	enum Prompt {
		case folder, text, rename(URL)
		var title: String {
			switch self {
			case .folder: "New Folder"
			case .text: "New Text File"
			case .rename: "Rename"
			}
		}
	}

	private var results: [WorkspaceItem] {
		items.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }.sorted {
			if $0.directory != $1.directory { return $0.directory }
			if sort == "Date", $0.modified != $1.modified { return $0.modified > $1.modified }
			if sort == "Size", $0.size != $1.size { return $0.size > $1.size }
			return $0.name.localizedStandardCompare($1.name) == .orderedAscending
		}
	}

	var body: some View {
		browser
			.navigationTitle(folder == WorkspaceDisk.root ? "Files" : folder.lastPathComponent)
			.navigationBarTitleDisplayMode(folder == WorkspaceDisk.root ? .large : .inline)
			.searchable(text: $query, placement: .platform(), prompt: "Search")
			.navigationBarBackButtonHidden(selecting)
			.toolbar { controls }
			.task { await reload() }
			.refreshable { await reload() }
			.onReceive(NotificationCenter.default.publisher(for: .workspaceIPAImported)) { _ in
				guard folder == WorkspaceDisk.root else { return }
				Task { await reload() }
			}
			.disabled(operation != nil)
			.overlay {
				if let operation {
					VStack(spacing: 16) {
						ProgressView(operation)
						if let download {
							Button("Cancel", role: .cancel) { download.cancel() }
						}
					}
					.padding(24)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
				}
			}
			.fileImporter(isPresented: $importing, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
				do {
					let urls = try result.get()
					run("Importing") { try WorkspaceDisk.transfer(urls, to: folder, importing: true) }
				} catch { problem = error.localizedDescription }
			}
			.quickLookPreview($preview)
			.sheet(item: $image) { WorkspaceImage(item: $0) }
			.sheet(item: $editing) { item in
				WorkspaceEditor(item: item) { Task { await reload() } }
			}
			.alert(.localized("Import from URL"), isPresented: $enteringURL) {
				TextField(.localized("URL"), text: $address)
					.textInputAutocapitalization(.never)
				Button(.localized("Cancel"), role: .cancel) { address = "" }
				Button(.localized("OK")) { importURL() }
			}
			.alert(prompt?.title ?? "", isPresented: presented($prompt)) {
				TextField("Name", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
				Button("Cancel", role: .cancel) {}
				Button("Save", action: saveName).disabled(name.isEmpty)
			}
			.alert("File Details", isPresented: presented($info), presenting: info) { _ in
				Button("OK") {}
			} message: { item in
				Text("\(item.name)\n\(item.directory ? "Folder" : item.formattedSize)\nModified \(item.modified.formatted())\n\(item.url.path.replacingOccurrences(of: WorkspaceDisk.root.path, with: "Files"))")
			}
			.alert("Files", isPresented: presented($problem)) { Button("OK") {} } message: { Text(problem ?? "") }
	}

	private func presented<T>(_ value: Binding<T?>) -> Binding<Bool> {
		Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
	}

	private var browser: some View {
		let filtered = results
		return List {
			Group {
				if let clipboard {
					HStack {
						Button {
							run(clipboard.move ? "Moving" : "Copying", success: { self.clipboard = nil }) {
								try WorkspaceDisk.transfer(clipboard.sources, to: folder, move: clipboard.move)
							}
						} label: {
							Label("\(clipboard.move ? "Move" : "Paste") Here (\(clipboard.sources.count))", systemImage: "doc.on.clipboard")
						}
						Spacer()
						Button("Cancel") { self.clipboard = nil }
					}
					.buttonStyle(.borderless)
				}
				if loading { ProgressView() }
				else if items.isEmpty {
					VStack(spacing: 12) {
						Image(systemName: "folder").font(.largeTitle).foregroundStyle(.secondary)
						Text("Empty Folder").font(.headline)
						Text("Import files, ZIPs or IPAs, or create a folder using the plus button.")
							.foregroundStyle(.secondary).multilineTextAlignment(.center)
						Button("Import Files") { importing = true }.buttonStyle(.borderedProminent)
					}
					.frame(maxWidth: .infinity).padding(.vertical, 30).listRowBackground(Color.clear)
				} else if filtered.isEmpty { Text("No matching files").foregroundStyle(.secondary) }
			}
			.listRowSeparator(.hidden)
			ForEach(filtered) { item in
				Group {
					if selecting {
						Button {
							if !selection.insert(item.url).inserted { selection.remove(item.url) }
						} label: {
							HStack {
								Image(systemName: selection.contains(item.url) ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.accentColor)
								WorkspaceRow(item: item)
							}
						}.buttonStyle(.plain)
					} else {
						HStack {
							Button { open(item) } label: { WorkspaceRow(item: item) }.buttonStyle(.plain)
							Menu { actions(item) } label: {
								Image(systemName: "ellipsis.circle").frame(width: 40, height: 44)
							}
							.buttonStyle(.borderless)
							.accessibilityLabel("Actions for \(item.name)")
						}
						.contextMenu { actions(item) }
						.swipeActions(allowsFullSwipe: false) {
							Button(role: .destructive) { delete([item.url]) } label: { Label("Delete", systemImage: "trash") }
							Button { rename(item) } label: { Label("Rename", systemImage: "pencil") }.tint(.blue)
						}
					}
				}
				.listRowSeparator(item.id == filtered.first?.id ? .hidden : .visible, edges: .top)
			}
		}
		.listStyle(.plain)
	}

	@ToolbarContentBuilder private var controls: some ToolbarContent {
		if selecting {
			ToolbarItemGroup(placement: .topBarLeading) {
				Button("Done") { withAnimation { endSelection() } }
				Button("Select All") { selection = Set(results.map(\.url)) }
			}
			ToolbarItemGroup(placement: .topBarTrailing) {
				Group {
					Button { stage(Array(selection), move: false) } label: { Label("Copy", systemImage: "doc.on.doc") }
					Button { stage(Array(selection), move: true) } label: { Label("Move", systemImage: "folder") }
					Button(role: .destructive) { delete(Array(selection)) } label: { Label("Delete", systemImage: "trash") }
				}
				.labelStyle(.iconOnly)
				.disabled(selection.isEmpty)
			}
		} else {
			ToolbarItem(placement: .topBarLeading) {
				Button("Edit") {
					withAnimation { selecting = true }
				}
			}
			ToolbarItem(placement: .topBarTrailing) {
				Menu {
					Button { importing = true } label: { Label("Import Files or Folders", systemImage: "square.and.arrow.down") }
					if folder == WorkspaceDisk.root {
						Button(.localized("Import from URL"), systemImage: "globe") {
							Presentation.afterDismiss { enteringURL = true }
						}
					}
					Button { name = ""; prompt = .folder } label: { Label("New Folder", systemImage: "folder.badge.plus") }
					Button { name = "Untitled.txt"; prompt = .text } label: { Label("New Text File", systemImage: "doc.badge.plus") }
				} label: {
					Image(systemName: "plus").accessibilityLabel("Add")
				}
			}
			ToolbarItem(placement: .topBarTrailing) {
				Menu {
					Picker("Sort by", selection: $sort) {
						Label("Name", systemImage: ItemSortOption.nameAZ.systemImage).tag("Name")
						Label("Date", systemImage: ItemSortOption.dateNewest.systemImage).tag("Date")
						Label("Size", systemImage: ItemSortOption.sizeLargest.systemImage).tag("Size")
					}
				} label: {
					Image(systemName: "line.3.horizontal.decrease").accessibilityLabel("Sort by")
				}
			}
		}
	}

	@ViewBuilder private func actions(_ item: WorkspaceItem) -> some View {
		if item.ext == "ipa" && !item.directory && !item.link {
			Button { info = item } label: { Label("Get Info", systemImage: "info.circle") }
			Button { unpack(item) } label: { Label("Extract", systemImage: "archivebox") }
			Button { pack(item, ipa: false) } label: { Label("Compress to ZIP", systemImage: "doc.zipper") }
			Button { addToLibrary(item) } label: { Label("Add to Library", systemImage: "square.grid.2x2") }
			ShareLink(item: item.url)
			Divider()
		} else {
			if !item.link {
				if item.archive {
					Button { unpack(item) } label: { Label("Extract", systemImage: "archivebox") }
				}
				if item.package {
					Button { pack(item, ipa: true) } label: { Label("Create IPA", systemImage: "app.badge") }
				}
				if !item.directory {
					Button { preview = item.url } label: { Label("Quick Look", systemImage: "eye") }
					Button { editing = item } label: { Label(item.ext == "plist" ? "Edit Property List" : "Edit as Text", systemImage: "square.and.pencil") }
					ShareLink(item: item.url)
				}
				Button { pack(item, ipa: false) } label: { Label("Compress to ZIP", systemImage: "doc.zipper") }
			}
			Divider()
			Button { info = item } label: { Label("Get Info", systemImage: "info.circle") }
		}
		fileActions(item)
		Divider()
		Button(.localized("Select"), systemImage: "checkmark.circle") {
			selection = [item.url]
			selecting = true
		}
		Button(role: .destructive) { delete([item.url]) } label: { Label("Delete", systemImage: "trash") }
	}

	@ViewBuilder private func fileActions(_ item: WorkspaceItem) -> some View {
		Button { rename(item) } label: { Label("Rename", systemImage: "pencil") }
		Button { stage([item.url], move: false) } label: { Label("Copy", systemImage: "doc.on.doc") }
		Button { stage([item.url], move: true) } label: { Label("Move", systemImage: "folder") }
		Button { run("Duplicating") { try WorkspaceDisk.transfer([item.url], to: folder) } } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
	}

	private func open(_ item: WorkspaceItem) {
		if item.link { info = item }
		else if item.directory { path.append(item.url) }
		else if item.archive { unpack(item) }
		else if item.isImage { image = item }
		else if item.ext == "plist" || UTType(filenameExtension: item.ext)?.conforms(to: .text) == true { editing = item }
		else { preview = item.url }
	}

	private func stage(_ urls: [URL], move: Bool) {
		clipboard = WorkspaceClipboard(sources: urls, move: move)
		endSelection()
	}

	private func endSelection() {
		selection.removeAll()
		selecting = false
	}

	private func rename(_ item: WorkspaceItem) {
		name = item.name
		prompt = .rename(item.url)
	}

	private func saveName() {
		guard let prompt else { return }
		let value = name
		run("Saving") {
			let target = try WorkspaceDisk.child(value, in: folder)
			switch prompt {
			case .folder: try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
			case .text: try Data().write(to: target, options: .withoutOverwriting)
			case .rename(let url):
				if url.lastPathComponent != value { try FileManager.default.moveItem(at: url, to: target) }
			}
		}
	}

	private func importURL() {
		let input = address
		address = ""
		operation = "Downloading IPA…"
		download = Task {
			defer {
				operation = nil
				download = nil
			}
			do {
				let file = try await WorkspaceDisk.downloadIPA(input)
				query = ""
				await reload()
				Toast.success(.localized("Imported %@ to Files", arguments: file.lastPathComponent), systemImage: "folder")
			} catch {
				if !Task.isCancelled { problem = error.localizedDescription }
			}
		}
	}

	private func addToLibrary(_ item: WorkspaceItem) {
		operation = "Adding to Library"
		FR.handlePackageFile(item.url) { result in
			operation = nil
			switch result {
			case .success: Toast.success("Added to Library")
			case .failure(let error): problem = error.localizedDescription
			}
		}
	}

	private func unpack(_ item: WorkspaceItem) {
		operation = "Extracting"
		Task {
			do {
				let url = try await Task.detached(priority: .userInitiated) { try WorkspaceDisk.unpack(item.url) }.value
				await reload()
				if item.ext == "zip", (path.last ?? WorkspaceDisk.root) == folder { path.append(url) }
			} catch { problem = error.localizedDescription }
			operation = nil
		}
	}

	private func pack(_ item: WorkspaceItem, ipa: Bool) {
		run(ipa ? "Creating IPA" : "Compressing", success: { Toast.success(ipa ? "IPA created. Sign it in Library before installing." : "ZIP created") }) {
			try WorkspaceDisk.pack(item, ipa: ipa)
		}
	}

	private func delete(_ targets: [URL]) {
		run("Deleting") {
			for url in targets { try FileManager.default.removeItem(at: url) }
		}
	}

	private func run(_ title: String, success: @escaping () -> Void = {}, work: @escaping @Sendable () throws -> Void) {
		operation = title
		query = ""
		endSelection()
		Task {
			do {
				try await Task.detached(priority: .userInitiated, operation: work).value
				success()
			} catch { problem = error.localizedDescription }
			await reload()
			operation = nil
		}
	}

	private func reload() async {
		let url = folder
		do { items = try await Task.detached(priority: .userInitiated) { try WorkspaceDisk.list(url) }.value }
		catch { problem = error.localizedDescription }
		loading = false
	}
}
