import Foundation
import Vapor

/// One temporary package, reachable only from this device.
final class TrollStorePackageServer: Sendable {
	enum Event: Sendable {
		case started, sent, failed
	}

	private let app: Application
	private let sender: AsyncStream<Event>.Continuation
	let events: AsyncStream<Event>
	let installURL: URL

	init(package: URL) async throws {
		let size = try package.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
		guard size > 0 else { throw CocoaError(.fileReadCorruptFile) }
		let name = UUID().uuidString + ".ipa"
		let (events, sender) = AsyncStream<Event>.makeStream()
		self.events = events
		self.sender = sender
		let app = try await Application.make(ServerInstaller.env)
		self.app = app
		app.http.server.configuration.address = .hostname("127.0.0.1", port: 0)
		app.get(.constant(name)) { request -> Response in
			if request.method == .HEAD {
				let metadata = Response(status: .ok, headers: ["Content-Type": "application/octet-stream"])
				// Vapor initializes Content-Length from the empty body.
				metadata.headers.replaceOrAdd(name: "Content-Length", value: String(size))
				return metadata
			}
			// Serve the complete file. A partial response cannot confirm delivery.
			request.headers.remove(name: "Range")
			sender.yield(.started)
			let response = request.fileio.streamFile(at: package.path, chunkSize: 1 << 20, mediaType: .binary) { result in
				switch result {
				case .success: sender.yield(.sent)
				case .failure: sender.yield(.failed)
				}
				sender.finish()
			}
			response.headers.replaceOrAdd(name: "Connection", value: "close")
			response.headers.replaceOrAdd(name: "Cache-Control", value: "no-store")
			if response.status != .ok {
				sender.yield(.failed)
				sender.finish()
			}
			return response
		}
		do {
			try await app.server.start(address: nil)
			guard let port = app.http.server.shared.localAddress?.port,
				  let url = TrollStoreHandoff.installURL(port: port, name: name) else {
				throw URLError(.badURL)
			}
			installURL = url
		} catch {
			await app.server.shutdown()
			try? await app.asyncShutdown()
			throw error
		}
	}

	func timeout(after seconds: UInt64) -> Task<Void, Never> {
		Task { [sender] in
			do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) }
			catch { return }
			sender.finish()
		}
	}

	func stop() async {
		sender.finish()
		await app.server.shutdown()
		try? await app.asyncShutdown()
	}
}
