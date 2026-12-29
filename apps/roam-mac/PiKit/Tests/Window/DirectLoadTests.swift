// drewpayment/pi#5: even a silent direct document offers recovery without an automatic reload.
import Foundation
import Testing

@testable import PiKit

@MainActor @Suite(.timeLimit(.minutes(1))) struct DirectLoadTests {
	@Test(arguments: [true, false]) func aSlowFirstDocumentOffersRecoveryWithoutRetrying(pageStarted: Bool) async throws
	{
		let origin = try #require(URL(string: "https://pi.example:8444"))
		let pi = StandInPi(origin: origin)
		pi.stored = "kept"
		pi.accepted.insert("kept")
		let view = StandInView(pi)
		let page = StandInPage()
		let outbox = BridgeOutbox()
		outbox.page = page
		outbox.update(SafeAreas())
		let model = PageModel(
			WindowMachine(route: "/w/example"), connection: DirectConnection(address: origin), storeID: pi.store,
			outbox: outbox)
		model.attach(view)
		let run = Task { await model.run() }
		defer { run.cancel() }
		func navigate(_ path: String) {
			model.navigationStarted()
			view.address = URL(string: origin.absoluteString + path)
			model.committed()
			model.finished()
		}
		try await until("sign-in") { view.loads.last == "open /_pi-roam/signed-in" }
		navigate(PageRoute.signedInPath)
		try await until("route") { view.loads.last == "load /w/example" }
		navigate("/w/example")
		try await until("hello") { model.state.awaitedNumber != nil }
		if pageStarted { model.take(.hello(.system)) }
		try await until("timeout cover or unexpected retry") {
			model.state.trouble != nil || view.loads.count > 2
		}
		#expect(model.state.offersShowAnyway)
		#expect(view.loads.count == 2)
		#expect(pi.posts == 0)
		model.take(.ready(sequence: try #require(model.state.awaitedNumber)))
		#expect(model.state.isShown)
	}
}
