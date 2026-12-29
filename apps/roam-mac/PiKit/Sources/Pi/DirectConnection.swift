// A direct Pi uses the same sign-in document and WebKit session as any other Pi.
import Foundation

struct DirectConnection: PiConnection, Sendable {
	let address: URL
	let dialogs: PageDialogs?

	init(address: URL, dialogs: PageDialogs? = nil) {
		self.address = address
		self.dialogs = dialogs
	}

	var waiting: PiWait { .backingOff(first: .seconds(2), cap: .seconds(30)) }

	/// Foundation also reports an empty or overflowing explicit port as nil.
	private static func validPort(_ url: URL) -> Bool {
		if let port = url.port { return (1...65535).contains(port) }
		guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
			let text = parts.string, let host = parts.rangeOfHost
		else { return false }
		return !text[host.upperBound...].hasPrefix(":")
	}

	static func address(_ text: String) -> URL? {
		let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let url = URL(string: raw, encodingInvalidCharacters: false), url.scheme?.lowercased() == "https",
			url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
			url.path(percentEncoded: true) == "" || url.path(percentEncoded: true) == "/",
			validPort(url), let origin = Origin(url),
			let canonical = URL(string: origin.serialized, encodingInvalidCharacters: false)
		else { return nil }
		return canonical
	}

	func origin() async throws -> URL {
		guard Self.address(address.absoluteString) == address else { throw URLError(.badURL) }
		return address
	}

	func deviceLink(_ text: String) -> URL? {
		let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let link = URL(string: raw, encodingInvalidCharacters: false),
			link.path(percentEncoded: true) == "/_pi-roam/sign-in/link/", link.query == nil,
			link.user == nil, link.password == nil, Self.validPort(link), PageRoute.sameOrigin(link, address),
			let token = link.fragment(percentEncoded: true), !token.isEmpty
		else { return nil }
		return link
	}

	func signInLink(for origin: URL) async throws -> URL {
		guard origin == address else { throw URLError(.badURL) }
		guard let dialogs else { throw CancellationError() }
		return try await requestDeviceLink(in: dialogs)
	}

	func keepUp() async {}
	func loss(at url: URL, from origin: URL) -> PiLoss? { nil }
}
