// Direct connections save only origins and never send a device link to another Pi.
import AppKit
import Foundation
import Testing

@testable import PiKit

extension OnScreen {
	@MainActor @Suite struct DirectRegistrationDialogTests {
		@Test func addDialogFitsBothEmptyInputs() throws {
			let (alert, address, name) = DirectSource.dialog()
			alert.layout()
			alert.window.contentView?.layoutSubtreeIfNeeded()
			let fields = try #require(alert.accessoryView)
			for input in [address, name] {
				#expect(input.frame.width >= 350)
				#expect(fields.bounds.contains(input.frame))
			}
			#expect(!address.frame.intersects(name.frame))
		}

		@Test func editDialogHasBothValuesAndRemoval() throws {
			let url = try #require(URL(string: "https://pi.example:8444"))
			let (alert, address, name) = DirectSource.dialog(origin: url, label: "Factory")
			alert.layout()
			alert.window.contentView?.layoutSubtreeIfNeeded()
			#expect(address.isEditable && address.stringValue == url.absoluteString)
			#expect(name.isEditable && name.stringValue == "Factory")
			#expect(address.frame.width >= 350 && name.frame.width >= 350)
			#expect(alert.buttons.count == 3)
		}

	}
}

@Suite struct DirectSourceTests {
	// An invalid explicit port must never become the default HTTPS origin (drewpayment/pi#3).
	@Test(arguments: ["pi.example", "[::1]"]) func validatesExplicitPorts(_ host: String) throws {
		let base = "https://\(host)"
		let origin = try #require(DirectConnection.address(base))
		let channel = DirectConnection(address: origin)
		let path = "/_pi-roam/sign-in/link/#synthetic"
		#expect(channel.deviceLink(base + ":443" + path) != nil)
		#expect(DirectConnection.address(base + ":65535")?.port == 65535)
		for port in ["", "0", "65536", "999999999999999999999999999999"] {
			let invalid = base + ":" + port
			#expect(DirectConnection.address(invalid) == nil)
			#expect(channel.deviceLink(invalid + path) == nil)
		}
	}

	@MainActor @Test func editingKeepsOrderButNeverMovesASessionOrStatus() async throws {
		let suite = UUID().uuidString
		let defaults = try #require(UserDefaults(suiteName: suite))
		defer { defaults.removePersistentDomain(forName: suite) }
		let source = DirectSource(defaults: defaults) { $0.port == 8444 }
		let first = try #require(source.add("https://pi.example:8444", name: "Factory"))
		let second = try #require(source.add("https://pi.example"))
		let directory = PiDirectory(sources: [source])
		#expect(directory.pis.map(\.state) == [.unknown, .unknown])
		await source.refresh()
		#expect(directory.pis.map(\.state) == [.running, .notAnswering])
		#expect(source.add("https://pi.example:443/", replacing: first) == nil)
		#expect(source.add("http://pi.example", replacing: first) == nil)
		#expect(source.add("https://pi.example:8444", name: "Renamed", replacing: first) == first)
		#expect(directory.pi(first)?.state == .running)
		let changed = try #require(source.add("https://pi.example:8445", name: "Moved", replacing: first))
		#expect(directory.pi(first) == nil)
		#expect(directory.pi(changed)?.state == .unknown)
		#expect(first.presumedRoute().connection().dataStoreID != changed.presumedRoute().connection().dataStoreID)
		await source.refresh()
		#expect(directory.pi(changed)?.state == .notAnswering)
		let saved = DirectSource(defaults: defaults).listing.pis
		#expect(saved.map(\.id) == [changed, second])
		#expect(saved.first?.name == "Moved")
	}

	@MainActor @Test func remembersOriginsOnly() throws {
		let suite = UUID().uuidString
		let defaults = try #require(UserDefaults(suiteName: suite))
		defer { defaults.removePersistentDomain(forName: suite) }
		let source = DirectSource(defaults: defaults)
		let first = try #require(source.add("https://PI.example:443/"))
		#expect(source.add("https://pi.example") == first)
		#expect(source.add("https://pi.example/_pi-roam/sign-in/link/#synthetic") == nil)
		let other = try #require(source.add("https://pi.example:8444/"))
		#expect(DirectSource(defaults: defaults).listing.pis.map(\.id) == [first, other])
		#expect(first.presumedRoute().connection().dataStoreID != other.presumedRoute().connection().dataStoreID)
		#expect(first.command == nil)
		#expect(PiDirectory(sources: [source]).onHere.isEmpty)
	}

	@MainActor @Test func namesAndRemovalFollowTheOriginAcrossLaunches() throws {
		let suite = UUID().uuidString
		let defaults = try #require(UserDefaults(suiteName: suite))
		defer { defaults.removePersistentDomain(forName: suite) }
		let source = DirectSource(defaults: defaults)
		let first = try #require(source.add("https://pi.example:8444", name: " Factory "))
		let second = try #require(source.add("https://pi.example:8443"))
		#expect(source.listing.pis.first?.name == "Factory")
		#expect(source.add("https://PI.EXAMPLE:8444/", name: "Kiri") == first)
		#expect(source.add("https://pi.example:8444", name: "bad\nname") == nil)
		#expect(source.add("https://pi.example:8444", name: "https://pi.example/#secret") == nil)
		let restored = DirectSource(defaults: defaults)
		#expect(restored.listing.pis.map(\.name) == ["Kiri", "pi.example:8443"])
		restored.remove(first)
		#expect(DirectSource(defaults: defaults).listing.pis.map(\.id) == [second])
	}

	@Test func requiresTrustedOriginAndDevicePath() throws {
		for invalid in [
			"http://pi.example", "https://user@pi.example", "https://pi.example:0", "https://pi.example:99999",
			"https://pi.example/?secret", "https://pi.example/#secret",
		] {
			#expect(DirectConnection.address(invalid) == nil)
		}
		let origin = try #require(DirectConnection.address("https://pi.example:8444"))
		let channel = DirectConnection(address: origin)
		let link = "https://pi.example:8444/_pi-roam/sign-in/link/#synthetic.test"
		#expect(channel.deviceLink(link)?.absoluteString == link)
		for invalid in [
			"https://pi.example/_pi-roam/sign-in/link/#synthetic",
			"https://other.example:8444/_pi-roam/sign-in/link/#synthetic",
			"https://pi.example:8444/_pi-roam/invite/#synthetic",
			"https://pi.example:8444/_pi-roam/sign-in/owner/#synthetic",
			"https://pi.example:8444/_pi-roam/sign-in/link/#",
		] {
			#expect(channel.deviceLink(invalid) == nil)
		}
	}
}
