// drewpayment/pi#3: a device link belongs to the window asking for it, not the app.
import AppKit
import Testing

@testable import PiKit

extension OnScreen {
	@MainActor @Suite struct DirectDialogTests {
		@Test func switchingAwayDismissesOnlyTheRequestingWindowsSheet() async throws {
			let origin = try #require(URL(string: "https://pi.example"))
			let model = PiWindowModel(route: .direct(origin: origin))
			let window = NSWindow(
				contentRect: CGRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered,
				defer: false)
			window.isReleasedWhenClosed = false
			window.orderBack(nil)
			model.attach(to: window)
			defer {
				model.detach()
				window.orderOut(nil)
			}
			let request = Task { try await model.pageModel.connection.signInLink(for: origin) }
			try await until("device-link sheet") { window.sheets.count == 1 }
			#expect(NSApp.modalWindow == nil)
			#expect(window.sheets.first?.initialFirstResponder is NSSecureTextField)
			model.detach()
			await #expect(throws: CancellationError.self) { try await request.value }
			#expect(window.sheets.isEmpty)
		}
	}
}
