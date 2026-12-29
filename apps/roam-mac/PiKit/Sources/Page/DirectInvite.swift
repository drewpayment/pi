import Foundation
import WebKit

/// A newcomer's invitation, never a window route or a saved connection.
@MainActor
struct DirectInvite {
	let origin: URL
	private let token: String

	init?(_ text: String) {
		let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "/_pi-roam/invite/#")
		guard parts.count == 2, !parts[0].hasSuffix("/"), let origin = DirectConnection.address(parts[0]),
			parts[1].wholeMatch(of: /[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+/) != nil
		else { return nil }
		self.origin = origin
		token = parts[1]
	}

	enum Result: Equatable {
		case joined(route: String, token: String)
		case signedIn, refused, failed, busy
	}

	/// Serialize with device sign-ins, but never treat their success as accepting this invitation.
	func join(name: String) async -> Result {
		let id = piDataStoreID(direct: origin)
		var result = Result.failed
		let flight = SignInGroup.flight(id, to: origin) {
			var configuration = WebPage.Configuration()
			configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
			let navigation = PageNavigation { _ in }
			navigation.allowed = .signInDocument(origin: origin)
			let page = WebPage(configuration: configuration, navigationDecider: navigation)
			let request = URLRequest(url: PageRoute.signInDocument(on: origin), timeoutInterval: 15)
			do {
				for try await _ in page.load(request) {}
			} catch { return .cancelled }
			result = await Self.redeem(token: token, name: name, on: origin, in: page)
			if case .joined(_, let kept) = result { return .kept(kept) }
			return .cancelled
		}
		guard case .started(let post) = flight else { return .busy }
		_ = await post.value
		return result
	}

	static func redeem(token: String, name: String, on origin: URL, in page: some PageSignIn.Evaluator) async -> Result
	{
		let previous: String?
		switch await PageSignIn.checkKept(on: origin, in: page) {
		case .valid: return .signedIn
		case .failed: return .failed
		case .none: previous = nil
		case .refused(let old): previous = old
		}
		guard let address = Origin(origin)?.serialized else { return .failed }
		let answer = try? await page.evaluate(
			"""
			if (location.origin !== origin || location.pathname !== path || localStorage.getItem(key) !== previous) return;
			const response = await fetch(origin + '/_pi-roam/invite/', {
			    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ token, name }),
			    credentials: 'omit', redirect: 'error', cache: 'no-store', signal: AbortSignal.timeout(15000)
			});
			if (response.status === 403) return 'refused';
			if (response.status !== 200) return;
			const data = await response.json();
			if (typeof data.token === 'string' && typeof data.open === 'string') return [data.token, data.open];
			""",
			arguments: [
				"origin": address, "path": PageRoute.signedInPath, "key": PageSignIn.storageKey,
				"previous": previous ?? NSNull(),
				"token": token, "name": name,
			])
		if answer as? String == "refused" { return .refused }
		guard let pair = answer as? [String], pair.count == 2, !pair[0].isEmpty,
			Self.workspaceRoute(pair[1]), await PageSignIn.keep(pair[0], over: previous, on: origin, in: page) == .kept
		else { return .failed }
		return .joined(route: pair[1], token: pair[0])
	}

	/// Only the workspace path and optional thing returned by the invite provider, never an arbitrary URL.
	static func workspaceRoute(_ route: String) -> Bool {
		guard route.hasPrefix("/w/") else { return false }
		var ids = route.dropFirst(3).components(separatedBy: "/")
		if ids.count >= 3, ids[ids.count - 2] == "t" { ids.remove(at: ids.count - 2) }
		return ids.allSatisfy { UUID(uuidString: $0) != nil }
	}
}
