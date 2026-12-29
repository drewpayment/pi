// drewpayment/pi#4: a proxy's login page or generic JSON is not evidence a Pi is running.
import Dispatch
import Foundation
import Synchronization
import Testing

@testable import PiKit

// Keep the deliberately stalled server separate from the healthy probes and their resource deadlines.
@Suite(.serialized, .timeLimit(.minutes(1))) struct DirectProbeTests {
	private static func response(_ status: String, _ type: String, _ body: String) -> String {
		"HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
	}

	@Test(arguments: [
		("401 Unauthorized", "text/plain", "Unauthorized", true),
		("200 OK", "application/json", "null", true),
		("401 Unauthorized", "text/html", "Login", false),
		("200 OK", "application/json", "{\"error\":true}", false),
		("503 Unavailable", "text/plain", "Offline", false),
	])
	func checksTheSignInResponse(_ status: String, _ type: String, _ body: String, _ expected: Bool) async throws {
		let server = try RecordingServer { request in
			if request.hasPrefix("GET /manifest.webmanifest ") {
				return Self.response("200 OK", "application/manifest+json", #"{"name":"Pi Roam","id":"/"}"#)
			}
			return Self.response(status, type, body)
		}
		defer { server.close() }
		let url = try #require(URL(string: "http://127.0.0.1:\(server.port)"))
		// Under full-suite load the first loopback response can wait seconds for the client to read it.
		// Test the response contract here and the actual switcher deadline separately below.
		let answers = await DirectProbe.answers(url, resourceTimeout: 15)
		#expect(server.requests.first?.hasPrefix("GET /_pi-roam/signed-in ") == true)
		#expect(server.requests.count == (expected ? 2 : 1))
		#expect(answers == expected)
		for request in server.requests {
			#expect(!request.lowercased().contains("authorization:"))
			#expect(!request.lowercased().contains("cookie:"))
		}
	}

	@Test func aTimeoutDoesNotPoisonTheNextRefresh() async throws {
		let release = DispatchSemaphore(value: 0)
		let first = Mutex(true)
		let server = try RecordingServer { request in
			if first.withLock({ flag in
				let held = flag
				flag = false
				return held
			}) {
				_ = release.wait(timeout: .now() + 8)
			}
			if request.hasPrefix("GET /manifest.webmanifest ") {
				return Self.response("200 OK", "application/manifest+json", #"{"name":"Pi Roam","id":"/"}"#)
			}
			return Self.response("401 Unauthorized", "text/plain", "Unauthorized")
		}
		defer { server.close() }
		let url = try #require(URL(string: "http://127.0.0.1:\(server.port)"))
		#expect(await !DirectProbe.answers(url))
		#expect(server.requests.count == 1)
		release.signal()
		#expect(await DirectProbe.answers(url))
	}

	@Test func genericUnauthorizedAndRedirectsAreNotPis() async throws {
		let gateway = try RecordingServer { _ in Self.response("401 Unauthorized", "text/plain", "Unauthorized") }
		defer { gateway.close() }
		let url = try #require(URL(string: "http://127.0.0.1:\(gateway.port)"))
		#expect(await !DirectProbe.answers(url, resourceTimeout: 15))
		let requests = gateway.requests
		try #require(requests.count == 2)
		#expect(requests[0].hasPrefix("GET /_pi-roam/signed-in "))
		#expect(requests[1].hasPrefix("GET /manifest.webmanifest "))
		let redirect = try RecordingServer { _ in
			"HTTP/1.1 302 Found\r\nLocation: \(url.absoluteString)/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
		}
		defer { redirect.close() }
		let redirected = try #require(URL(string: "http://127.0.0.1:\(redirect.port)"))
		#expect(await !DirectProbe.answers(redirected, resourceTimeout: 15))
		#expect(redirect.requests.count == 1)
		#expect(redirect.requests.first?.hasPrefix("GET /_pi-roam/signed-in ") == true)
		#expect(gateway.requests == requests)
	}
}
