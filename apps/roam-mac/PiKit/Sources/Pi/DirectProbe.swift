// A direct Pi's reachability, not its identity: HTTPS authenticates the server the person chose.
import Foundation

final class DirectProbe: NSObject, URLSessionTaskDelegate {
	/// Two resources share a five-second budget.
	static func answers(_ origin: URL) async -> Bool {
		await answers(origin, resourceTimeout: 2.5)
	}

	/// Checks Roam's public manifest too, since a generic gateway can answer every URL with 401.
	static func answers(_ origin: URL, resourceTimeout: TimeInterval) async -> Bool {
		let config = URLSessionConfiguration.ephemeral
		config.httpCookieStorage = nil
		config.urlCredentialStorage = nil
		config.urlCache = nil
		config.timeoutIntervalForResource = resourceTimeout
		let session = URLSession(configuration: config, delegate: DirectProbe(), delegateQueue: nil)
		defer { session.invalidateAndCancel() }
		do {
			let (check, body) = try await read(PageRoute.signInDocument(on: origin), in: session, limit: 32)
			switch (check.statusCode, check.mimeType) {
			case (401, "text/plain"):
				guard check.value(forHTTPHeaderField: "WWW-Authenticate") == nil, body == Data("Unauthorized".utf8)
				else { return false }
			case (200, "application/json"):
				guard body == Data("null".utf8) else { return false }
			default: return false
			}
			let (response, data) = try await read(
				origin.appending(path: "manifest.webmanifest"), in: session, limit: 8192)
			guard response.statusCode == 200, response.mimeType == "application/manifest+json" else { return false }
			struct Manifest: Decodable {
				let name: String
				let id: String
			}
			let manifest = try JSONDecoder().decode(Manifest.self, from: data)
			return manifest.name == "Pi Roam" && manifest.id == "/"
		} catch {
			return false
		}
	}

	private static func read(_ url: URL, in session: URLSession, limit: Int) async throws -> (HTTPURLResponse, Data) {
		let (bytes, response) = try await session.bytes(for: URLRequest(url: url))
		guard let http = response as? HTTPURLResponse, http.url == url, http.expectedContentLength <= limit else {
			throw URLError(.badServerResponse)
		}
		var data = Data()
		for try await byte in bytes {
			guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
			data.append(byte)
		}
		return (http, data)
	}

	func urlSession(
		_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
		newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
	) {
		completionHandler(nil)
	}
}
