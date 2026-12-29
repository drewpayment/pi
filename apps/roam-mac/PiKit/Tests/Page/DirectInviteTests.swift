// Direct invites run in a real WebKit document on a loopback Pi with a private, nonpersistent store.

import AppKit
import Foundation
import SwiftUI
import Testing
import WebKit

@testable import PiKit

extension OnScreen {
	@MainActor @Suite struct InviteSheetTests {
		@Test func returnPostsTheWholeNameNotTheFirstEnabledValue() async throws {
			let pi = try DirectInviteTests.server(
				answer: "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
			defer { pi.close() }
			let (origin, page) = try await DirectInviteTests.signInDocument(of: pi)
			let sheet = InviteSheet(
				source: DirectSource(),
				redeem: { _, name in
					await DirectInvite.redeem(token: "invite", name: name, on: origin, in: page)
				}, joined: { _, _ in Issue.record("Unexpected sign-in") })
			let host = NSHostingView(rootView: sheet)
			let window = NSWindow(
				contentRect: CGRect(x: 0, y: 0, width: 460, height: 400), styleMask: [.titled], backing: .buffered,
				defer: false)
			window.contentView = host
			window.orderBack(nil)
			defer { window.orderOut(nil) }
			@MainActor func fields(_ view: NSView) -> [NSTextField] {
				if let field = view as? NSTextField, field.isEditable { return [field] }
				return view.subviews.flatMap { fields($0) }
			}
			try await until("invite fields") { fields(host).count == 3 }
			for (index, parts) in [["https://pi.example/_pi-roam/invite/#abc.def"], ["A", "da Martin"], ["Work"]]
				.enumerated()
			{
				let field = fields(host)[index]
				window.makeFirstResponder(field)
				let editor = try #require(field.currentEditor() as? NSTextView)
				for part in parts {
					editor.insertText(part, replacementRange: editor.selectedRange())
					// Give SwiftUI a render pass to register Return when the first letter enables Join.
					try await Task.sleep(for: .milliseconds(85))
				}
			}
			let key = try #require(
				NSEvent.keyEvent(
					with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber,
					context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
			let handled = window.performKeyEquivalent(with: key)
			try #require(handled)
			try await until("invite request") { pi.requests.contains { $0.hasPrefix("POST ") } }
			let post = try #require(pi.requests.first { $0.hasPrefix("POST ") })
			let body = try #require(post.components(separatedBy: "\r\n\r\n").last)
			let payload = try JSONDecoder().decode([String: String].self, from: Data(body.utf8))
			#expect(payload["name"] == "Ada Martin")
		}
	}
}

@Suite(.serialized, .timeLimit(.minutes(1)), .app) @MainActor struct DirectInviteTests {
	private static let route = "/w/42a9f104-19b4-48e2-8fb0-1846655181b7"
	private static let name = #"Ada "Ace" Martin"#

	@Test func onlyAcceptsDirectHTTPSInvitations() {
		let path = "/_pi-roam/invite/#abc.a-B_0"
		let invite = DirectInvite(" https://PI.example:8444" + path + "\n")
		#expect(invite?.origin.absoluteString == "https://pi.example:8444")
		for address in [
			"http://pi.example", "https://a@pi.example", "https://pi.example:", "https://pi.example:65536",
			"https://pi.example/extra", "https://pi.example?",
		] {
			#expect(DirectInvite(address + path) == nil)
		}
		for suffix in [
			"/_pi-roam/sign-in/link/#abc.def", "/_pi-roam/invite/#", "/_pi-roam/invite/abc.def", path + "#more",
			path + "?query",
		] {
			#expect(DirectInvite("https://pi.example" + suffix) == nil)
		}
		let id = UUID().uuidString
		#expect(DirectInvite.workspaceRoute("/w/\(id)/\(id)/t/\(id)"))
		#expect(!DirectInvite.workspaceRoute("/w/\(id)/../_pi-roam/"))
	}

	@Test func aDeviceSignInInFlightCannotSpendAnInvitation() async throws {
		let invite = try #require(DirectInvite("https://pi.example:8444/_pi-roam/invite/#abc.def"))
		let id = piDataStoreID(direct: invite.origin)
		let flight = SignInGroup.flight(id, to: invite.origin) { .kept("existing") }
		guard case .started(let post) = flight else {
			Issue.record("Expected a fresh sign-in")
			return
		}
		let busy = await invite.join(name: Self.name) == .busy
		_ = await post.value
		#expect(busy)
	}

	@Test func postsOnlyTheInviteAndNameAndKeepsTheWorkspaceSignIn() async throws {
		let pi = try Self.server(answer: Self.json(#"{"token":"joined","open":"\#(Self.route)"}"#))
		defer { pi.close() }
		let (origin, page) = try await Self.signInDocument(of: pi)
		let result = await DirectInvite.redeem(token: "invite", name: Self.name, on: origin, in: page)
		// Keep credentials and whole requests out of assertion diagnostics.
		let joined = result == .joined(route: Self.route, token: "joined")
		#expect(joined)
		let posts = pi.requests.filter { $0.hasPrefix("POST ") }
		try #require(posts.count == 1)
		let exactPath = posts[0].hasPrefix("POST /_pi-roam/invite/ ")
		#expect(exactPath)
		let parts = posts[0].components(separatedBy: "\r\n\r\n")
		try #require(parts.count == 2)
		let head = parts[0].lowercased()
		let isJSON = head.contains("\r\ncontent-type: application/json")
		#expect(isJSON)
		let fromWebKit = head.contains("applewebkit")
		#expect(fromWebKit)
		let body = try? JSONSerialization.jsonObject(with: Data(parts[1].utf8)) as? [String: String]
		let exactBody = body == ["token": "invite", "name": Self.name]
		#expect(exactBody)
		let reusable = await PageSignIn.checkKept(on: origin, in: page) == .valid("joined")
		#expect(reusable)
	}

	@Test func aValidIdentityIsCheckedAndNeverPostsTheInvite() async throws {
		let pi = try Self.server(answer: Self.json("null"))
		defer { pi.close() }
		let (origin, page) = try await Self.signInDocument(of: pi)
		_ = try await page.callJavaScript("localStorage.setItem('pi.sign-in', 'joined')")
		let signedIn = await DirectInvite.redeem(token: "invite", name: Self.name, on: origin, in: page) == .signedIn
		#expect(signedIn)
		let checked = pi.requests.contains { Self.checksIdentity($0) }
		#expect(checked)
		let posted = pi.requests.contains { $0.hasPrefix("POST ") }
		#expect(!posted)
		let unchanged = try await page.callJavaScript("return localStorage.getItem('pi.sign-in') === 'joined'") as? Bool
		#expect(unchanged == true)
	}

	@Test func aForbiddenInviteIsRefused() async throws {
		try await Self.reject("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", as: .refused)
	}

	@Test func aMalformedAnswerNeverKeepsASignIn() async throws {
		for body in [
			"not JSON", #"{"token":"joined"}"#,
			#"{"token":"","open":"\#(Self.route)"}"#, #"{"token":1,"open":"\#(Self.route)"}"#,
			#"{"token":"joined","open":"/w/not-a-uuid"}"#, #"{"token":"joined","open":"//elsewhere.invalid/"}"#,
		] {
			try await Self.reject(Self.json(body), as: .failed)
		}
	}

	@Test func aRedirectNeverReceivesTheInvite() async throws {
		let elsewhere = try RecordingServer { _ in Self.json("null") }
		defer { elsewhere.close() }
		let redirect =
			"HTTP/1.1 307 Temporary Redirect\r\nLocation: http://127.0.0.1:\(elsewhere.port)/_pi-roam/invite/\r\n"
			+ "Content-Length: 0\r\nConnection: close\r\n\r\n"
		try await Self.reject(redirect, as: .failed)
		#expect(elsewhere.requests.count == 0)
	}

	private static func reject(_ answer: String, as expected: DirectInvite.Result) async throws {
		let pi = try server(answer: answer)
		defer { pi.close() }
		let (origin, page) = try await signInDocument(of: pi)
		let rejected = await DirectInvite.redeem(token: "invite", name: name, on: origin, in: page) == expected
		#expect(rejected)
		let posted = pi.requests.filter { $0.hasPrefix("POST /_pi-roam/invite/ ") }.count
		#expect(posted == 1)
		let empty = try await page.callJavaScript("return localStorage.getItem('pi.sign-in') === null") as? Bool
		#expect(empty == true)
	}

	fileprivate static func signInDocument(of pi: RecordingServer) async throws -> (URL, WebPage) {
		let origin = URL(string: "http://127.0.0.1:\(pi.port)")!
		var configuration = WebPage.Configuration()
		configuration.websiteDataStore = .nonPersistent()
		let page = WebPage(configuration: configuration)
		for try await _ in page.load(origin.appending(path: TestPi.signedIn)) {}
		return (origin, page)
	}

	fileprivate static func server(answer: String) throws -> RecordingServer {
		try RecordingServer { request in
			if request.hasPrefix("POST /_pi-roam/invite/ ") { return answer }
			if checksIdentity(request) { return json("null") }
			return
				"HTTP/1.1 401 Unauthorized\r\nContent-Type: text/plain\r\n"
				+ "Content-Length: 12\r\nConnection: close\r\n\r\nUnauthorized"
		}
	}

	private nonisolated static func checksIdentity(_ request: String) -> Bool {
		request.hasPrefix("GET /_pi-roam/signed-in ")
			&& request.lowercased().contains("\r\nauthorization: bearer joined\r\n")
	}

	private nonisolated static func json(_ body: String) -> String {
		"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
			+ "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
	}
}
