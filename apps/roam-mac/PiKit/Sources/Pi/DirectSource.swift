// Direct Pis: remember only trusted HTTPS origins and labels. WebKit keeps each Pi's own session.
import Foundation
import Observation

@MainActor
@Observable
final class DirectSource: PiSource, Identifiable {
	let title = String(localized: "Direct connections", bundle: .module)
	private let defaults: UserDefaults
	private let probe: @Sendable (URL) async -> Bool
	private struct Entry {
		let origin: URL
		let name: String
		var state = Pi.State.unknown

		init?(_ address: String, name: String) {
			let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
			guard let origin = DirectConnection.address(address), label.count <= 60,
				!label.contains("://"), !label.contains("#"),
				label.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
			else { return nil }
			self.origin = origin
			self.name = label
		}
	}
	private var entries: [Entry]
	private static let key = "directPis"

	init(defaults: UserDefaults = .standard, probe: @escaping @Sendable (URL) async -> Bool = DirectProbe.answers) {
		self.defaults = defaults
		self.probe = probe
		let saved = defaults.array(forKey: Self.key) as? [[String: String]]
		entries = (saved ?? []).compactMap { row in
			Entry(row["origin"] ?? "", name: row["name"] ?? "")
		}
	}

	var listing: PiListing {
		.loaded(
			entries.map { entry in
				let id = Pi.ID.direct(origin: entry.origin)
				return Pi(
					id: id, name: entry.name.isEmpty ? id.name : entry.name, state: entry.state,
					routes: [id.presumedRoute()])
			})
	}

	func lists(_ id: Pi.ID) -> Bool {
		if case .direct = id { true } else { false }
	}

	func refresh() async {
		await withTaskGroup(of: (URL, Bool).self) { group in
			for origin in entries.map(\.origin) {
				group.addTask { [probe] in (origin, await probe(origin)) }
			}
			for await (origin, answers) in group {
				// An edit or removal may have replaced the destination during the request.
				guard let index = entries.firstIndex(where: { $0.origin == origin }) else { continue }
				let state: Pi.State = answers ? .running : .notAnswering
				if entries[index].state != state { entries[index].state = state }
			}
		}
	}

	/// Validate the local label before spending a one-use invitation.
	func canAdd(_ origin: URL, name: String) -> Bool {
		Entry(origin.absoluteString, name: name) != nil
	}

	func add(_ text: String, name: String = "", replacing id: Pi.ID? = nil) -> Pi.ID? {
		guard var entry = Entry(text, name: name) else { return nil }
		let existing = entries.firstIndex { $0.origin == entry.origin }
		if let id {
			guard case .direct(let old) = id, let index = entries.firstIndex(where: { $0.origin == old }),
				existing == nil || existing == index
			else { return nil }
			if old == entry.origin { entry.state = entries[index].state }
			entries[index] = entry
		} else if let index = existing {
			entry.state = entries[index].state
			entries[index] = entry
		} else {
			entries.append(entry)
		}
		save()
		return .direct(origin: entry.origin)
	}

	func registration(_ id: Pi.ID) -> (origin: URL, name: String)? {
		guard case .direct(let origin) = id, let entry = entries.first(where: { $0.origin == origin }) else {
			return nil
		}
		return (origin, entry.name)
	}

	func remove(_ id: Pi.ID) {
		guard case .direct(let origin) = id else { return }
		entries.removeAll { $0.origin == origin }
		save()
	}

	private func save() {
		defaults.set(entries.map { ["origin": $0.origin.absoluteString, "name": $0.name] }, forKey: Self.key)
	}
}
